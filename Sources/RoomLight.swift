import SwiftUI
import UIKit

/// The light a cover throws on a dark page (`Theme.litRoom`): the cover itself,
/// far out of focus, fading into the page on every side. Made once for each
/// cover, quite small, so the phone never blurs anything while the page moves.
enum RoomLight {
    /// Points across the picture, and how many of them the cover takes in its middle.
    static let side = 192, cover = 128
    /// White words on it always stay readable: no spot is lighter than this (0 to 1, as the eye takes it).
    static let most: Float = 0.115

    @MainActor private static let made: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 24
        return cache
    }()
    @MainActor static func known(_ url: String?) -> UIImage? { url.flatMap { made.object(forKey: $0 as NSString) } }

    @MainActor static func image(_ url: String) async -> UIImage? {
        if let hit = known(url) { return hit }
        guard let art = await CoverCache.image(url, pixels: 192)?.cgImage else { return nil }
        guard let light = await Task.detached(priority: .utility, operation: { make(art) }).value else { return nil }
        let image = UIImage(cgImage: light)
        made.setObject(image, forKey: url as NSString)
        return image
    }

    nonisolated static func make(_ art: CGImage) -> CGImage? {
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        let info = CGImageAlphaInfo.premultipliedLast.rawValue
        let drawn = bytes.withUnsafeMutableBytes { room -> Bool in
            guard let context = CGContext(data: room.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: info) else { return false }
            context.interpolationQuality = .high
            let edge = CGFloat(side - cover) / 2
            context.draw(art, in: CGRect(x: edge, y: edge, width: CGFloat(cover), height: CGFloat(cover)))
            return true
        }
        guard drawn else { return nil }
        var light = grained(glow(bytes.map { Float($0) / 255 }))
        return light.withUnsafeMutableBytes { room in
            CGContext(data: room.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: info)?.makeImage()
        }
    }

    /// Red, green, blue and how solid, for each point: out of focus, and no
    /// lighter than white words allow. Each family of colors is blurred by
    /// itself and the strongest one wins where they meet: mixed they made brown
    /// and grey. Yellow, which can only be brown when it's dark, gives way to
    /// the cover's other colors. Cream and white count where they are the cover's
    /// own background: a pale cover gives a pale, warm light.
    nonisolated static func glow(_ points: [Float]) -> [Float] {
        let families = 6, count = points.count / 4
        var hues = [[Float]](repeating: [], count: families + 1), plain = points
        let ground = paleGround(points)
        for at in 0..<count {
            let i = at * 4, r = points[i], g = points[i + 1], b = points[i + 2]
            let clear = max(r, g, b) - min(r, g, b)
            plain[i] = clear; plain[i + 1] = 0; plain[i + 2] = 0
            guard points[i + 3] > 0 else { continue }
            let hue = Self.hue(r, g, b)
            var family = Int(hue + 0.5) % families
            var weight = (0.04 + clear) * (hue > 0.55 && hue < 1.45 ? 0.03 : 1) * points[i + 3]
            let bright: Float = min(1, max(0, (min(r, g, b) - 0.62) / 0.14)), soft: Float = min(1, max(0, (0.3 - clear) / 0.1))
            if ground > 0, bright * soft > 0.5 { family = families; weight = 0.45 * bright * soft * ground * points[i + 3] }
            if hues[family].isEmpty { hues[family] = [Float](repeating: 0, count: points.count) }
            hues[family][i] = r * weight; hues[family][i + 1] = g * weight; hues[family][i + 2] = b * weight; hues[family][i + 3] = weight
        }
        func soft(_ from: [Float], _ times: Int = 3) -> [Float] {
            var all = from
            for _ in 0..<times { all = smear(smear(all, step: 1), step: side) }
            return all
        }
        let ids = (0...families).filter { !hues[$0].isEmpty }
        hues = ids.map { soft(hues[$0]) }
        plain = soft(plain)
        var out = [Float](repeating: 0, count: points.count), dips = [Float](repeating: 1, count: count)
        var clears = [Float](repeating: 1, count: count)
        for at in 0..<count {
            let i = at * 4, solid = plain[i + 3]
            guard solid > 0.002 else { continue }
            var top: Float = 0, first = 0
            for (at, family) in hues.enumerated() where family[i + 3] > top { top = family[i + 3]; first = ids[at] }
            guard top > 0 else { continue }
            // Opposite colors pass into each other through the dark; neighbors just blend.
            var far: Float = 0
            for (at, family) in hues.enumerated() where first < families && ids[at] < families {
                let away = abs(ids[at] - first)
                if min(away, families - away) > 1 { far += family[i + 3] }
            }
            dips[at] = 1 - 0.6 * min(1, max(0, far / (far + top) - 0.12) / 0.38)
            var r: Float = 0, g: Float = 0, b: Float = 0, sum: Float = 0
            for family in hues where family[i + 3] > 0.000001 {
                let weight = family[i + 3], share = (weight / top) * (weight / top)
                sum += share
                r += family[i] / weight * share; g += family[i + 1] / weight * share; b += family[i + 2] / weight * share
            }
            guard sum > 0 else { continue }
            r /= sum; g /= sum; b /= sum
            // As clear as the cover's own colors, and a pale cover's a little clearer.
            let left = max(r, g, b) - min(r, g, b)
            var lift: Float = left > 0.02 ? min(2.4, max(1, 1.15 * plain[i] / solid / left)) : 1
            if left > 0.05 { lift = min(3, max(lift, 0.5 * max(r, g, b) / left * min(1, (left - 0.05) / 0.1))) }
            // Cream in the dark looked grey: a little warmer.
            if left > 0.004, left < 0.3 * max(r, g, b), min(r, g, b) > 0.6 { lift = max(lift, min(2.6, 0.24 * max(r, g, b) / left)) }
            let grey = 0.3 * r + 0.59 * g + 0.11 * b
            r = min(1, max(0, grey + (r - grey) * lift)); g = min(1, max(0, grey + (g - grey) * lift)); b = min(1, max(0, grey + (b - grey) * lift))
            // Yellow made dark is olive: it glows as amber instead, as an ember does.
            if r > g, g > b { g -= 0.45 * (g - b) * min(1, (r - g) / (0.12 * r)) }
            out[i] = r; out[i + 1] = g; out[i + 2] = b; out[i + 3] = solid
            clears[at] = max(r, g, b) - min(r, g, b)
        }
        var peak: Float = 0
        for i in stride(from: 0, to: out.count, by: 4) { peak = max(peak, lightness(out[i], out[i + 1], out[i + 2])) }
        // A dark cover keeps its dark room.
        func down(_ light: Float) -> Float { min(0.78, pow(most / max(light, 0.0001), 1 / 2.4)) }
        let all = down(peak)
        for i in stride(from: 0, to: out.count, by: 4) where out[i + 3] > 0 {
            let own = down(lightness(out[i], out[i + 1], out[i + 2]))
            // A light without color is a fog when it's strong: it stays quiet.
            let quiet: Float = 0.55 + 0.45 * min(1, clears[i / 4] / 0.06)
            let dim = (all + (own - all) * 0.6) * quiet * out[i + 3] * dips[i / 4]
            out[i] *= dim; out[i + 1] *= dim; out[i + 2] *= dim
        }
        // Once more out of focus, so one color passes into the next without a line.
        return soft(out, 2)
    }

    /// How much of the cover's rim is cream or white, from 0 (not most of it) to 1.
    private nonisolated static func paleGround(_ points: [Float]) -> Float {
        let edge = (side - cover) / 2, last = side - 1 - edge, rim = cover / 10
        var all: Float = 0, pale: Float = 0
        for y in edge...last {
            for x in edge...last where min(x - edge, last - x, y - edge, last - y) < rim {
                let i = (y * side + x) * 4, low = min(points[i], points[i + 1], points[i + 2]), high = max(points[i], points[i + 1], points[i + 2])
                all += 1
                if low > 0.68, high - low < 0.25 { pale += 1 }
            }
        }
        return max(0, (pale / all - 0.4) / 0.6)
    }

    /// Where a color stands on the wheel, 0 to 6: red, yellow, green, cyan, blue, magenta.
    nonisolated static func hue(_ r: Float, _ g: Float, _ b: Float) -> Float {
        let high = max(r, g, b), wide = high - min(r, g, b)
        guard wide > 0.00001 else { return 0 }
        if high == r { let at = (g - b) / wide; return at < 0 ? at + 6 : at }
        return high == g ? (b - r) / wide + 2 : (r - g) / wide + 4
    }

    /// In whole steps of 255, each point a hair up or down: on a page this dark
    /// even steps showed as rings.
    nonisolated static func grained(_ points: [Float]) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: points.count), seed: UInt32 = 2_463_534_242
        for at in stride(from: 0, to: points.count, by: 4) {
            seed ^= seed << 13; seed ^= seed >> 17; seed ^= seed << 5
            let hair = Float(seed & 1023) / 1024
            let solid = min(255, points[at + 3] * 255 + hair)
            for c in 0..<3 { out[at + c] = UInt8(max(0, min(solid, points[at + c] * 255 + hair))) }
            out[at + 3] = UInt8(max(0, solid))
        }
        return out
    }

    nonisolated static func lightness(_ r: Float, _ g: Float, _ b: Float) -> Float {
        func line(_ v: Float) -> Float { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * line(r) + 0.7152 * line(g) + 0.0722 * line(b)
    }

    /// Each point the mean of those round it, along a row or down a column. One
    /// comes in and one leaves at every step, so its reach costs nothing.
    private nonisolated static func smear(_ points: [Float], step: Int) -> [Float] {
        let reach = side / 16, full = Float(reach * 2 + 1)
        var out = points
        points.withUnsafeBufferPointer { from in
            for line in 0..<side {
                let first = step == 1 ? line * side : line
                for c in 0..<4 {
                    var sum: Float = 0
                    for at in 0...reach { sum += from[(first + at * step) * 4 + c] }
                    for at in 0..<side {
                        out[(first + at * step) * 4 + c] = max(0, sum / full)
                        if at + reach + 1 < side { sum += from[(first + (at + reach + 1) * step) * 4 + c] }
                        if at - reach >= 0 { sum -= from[(first + (at - reach) * step) * 4 + c] }
                    }
                }
            }
        }
        return out
    }
}

/// What stands behind a lit page's top bar: the page's own light, so rows go
/// out softly under the bar and the light never stops at a line.
struct LitBar: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    /// An album's or playlist's own cover; without one, the song's on now.
    var page: String?
    var shown = true

    var body: some View {
        if theme.litRoom {
            GeometryReader { geo in
                let high = geo.safeAreaInsets.top
                theme.background
                    .overlay { CoverLight(url: page ?? (model.hasTrack ? model.coverUrl : nil), place: .top, cut: true) }
                    // Only as far down as the bar: never over the page's own buttons.
                    .frame(width: geo.size.width, height: high + 3)
                    .mask {
                        VStack(spacing: 0) {
                            Color.black
                            LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 12)
                        }
                    }
                    .offset(y: -high)
            }
            .frame(height: 0)
            .opacity(shown ? 1 : 0)
            .animation(.easeInOut(duration: 0.2), value: shown)
            .allowsHitTesting(false).accessibilityHidden(true)
        }
    }
}

extension View {
    /// The bar over a lit page is clear: `LitBar` stands behind it.
    @ViewBuilder func litBar(_ theme: Theme, shown: Bool = true) -> some View {
        if theme.litRoom {
            toolbarBackground(.hidden, for: .navigationBar).overlay(alignment: .top) { LitBar(shown: shown) }
        } else { self }
    }
}

/// That light, placed for the page it falls on.
struct CoverLight: View {
    enum Place { case player, top, bar }
    /// How far down a page its light reaches.
    static let high: CGFloat = 620
    let url: String?
    var place = Place.player
    /// Just the top of a page's light, drawn in a strip: a whole picture that is
    /// only clipped still lay over the page for VoiceOver.
    var cut = false
    @State private var made: (url: String, image: UIImage)?

    /// The cover's own part is about one and a half times as wide as the page.
    private static func wide(_ room: CGSize) -> CGFloat { min(room.width, room.height * 1.1) * 1.5 * CGFloat(RoomLight.side) / CGFloat(RoomLight.cover) }
    private func middle(_ room: CGSize) -> CGFloat {
        switch place { case .player: room.height * 0.46; case .top: room.height * 0.3; case .bar: room.height / 2 }
    }

    var body: some View {
        // The last one stays until the next is ready.
        let known = RoomLight.known(url).flatMap { image in url.map { (url: $0, image: image) } } ?? made
        GeometryReader { geo in
            let side = place == .bar ? geo.size.width * 1.7 : Self.wide(geo.size)
            // On the player it starts over the cover, and goes on under it.
            let tall = place == .player ? max(side, geo.size.height * 1.35) : side
            ZStack {
                if let known, cut {
                    let wide = Self.wide(CGSize(width: geo.size.width, height: Self.high))
                    Canvas { context, size in
                        context.draw(Image(uiImage: known.image).interpolation(.high),
                                     in: CGRect(x: (size.width - wide) / 2, y: middle(CGSize(width: size.width, height: Self.high)) - wide / 2, width: wide, height: wide))
                    }
                    .id(known.url)
                    .transition(.opacity)
                } else if let known {
                    Image(uiImage: known.image).resizable().interpolation(.high)
                        .frame(width: side, height: tall)
                        .position(x: geo.size.width / 2, y: middle(geo.size))
                        .id(known.url)
                        .transition(.opacity)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .animation(.easeInOut(duration: 0.5), value: known?.url)
        }
        .clipped()
        .allowsHitTesting(false).accessibilityHidden(true)
        .task(id: url) {
            guard let url, let image = await RoomLight.image(url), !Task.isCancelled else { return }
            made = (url, image)
        }
    }
}

/// Now Playing's page in a theme lit by its cover.
struct LitRoom: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    var body: some View {
        theme.background
            .overlay { CoverLight(url: model.coverUrl) }
            // Darker where the small buttons are.
            .overlay { LinearGradient(stops: [.init(color: theme.background.opacity(0), location: 0.5), .init(color: theme.background.opacity(0.75), location: 1)], startPoint: .top, endPoint: .bottom) }
    }
}

/// Where each speed stands on the ruler: your presets side by side, each right
/// over its own button, and the speeds between them in between.
struct SpeedScale: Equatable {
    /// The presets from left to right; none is a plain ruler from end to end.
    var presets: [Double] = []

    func column(_ at: Int) -> CGFloat { (CGFloat(at) + 0.5) / CGFloat(max(1, presets.count)) }

    private var knots: [(speed: Double, at: CGFloat)] {
        var all: [(speed: Double, at: CGFloat)] = presets.enumerated().map { (speed: $0.element, at: column($0.offset)) }
        if (all.first?.speed ?? 9) > SpeedChoice.least + 0.001 { all.insert((speed: SpeedChoice.least, at: 0), at: 0) }
        if (all.last?.speed ?? 0) < SpeedChoice.most - 0.001 { all.append((speed: SpeedChoice.most, at: 1)) }
        return all
    }
    /// 0 to 1, from the left.
    func place(_ speed: Double) -> CGFloat {
        let all = knots
        guard let first = all.first, let last = all.last else { return 0 }
        if speed <= first.speed { return first.at }
        for (a, b) in zip(all, all.dropFirst()) where speed <= b.speed {
            guard b.speed > a.speed else { return a.at }
            return a.at + (b.at - a.at) * CGFloat((speed - a.speed) / (b.speed - a.speed))
        }
        return last.at
    }
    func speed(at place: CGFloat) -> Double {
        let all = knots
        guard let first = all.first, let last = all.last else { return 1 }
        if place <= first.at { return first.speed }
        for (a, b) in zip(all, all.dropFirst()) where place <= b.at {
            return a.speed + (b.speed - a.speed) * Double((place - a.at) / max(0.0001, b.at - a.at))
        }
        return last.speed
    }
    /// The speed after a drag `along` a ruler this wide: on a step, and never past its ends.
    func dragged(from speed: Double, along: CGFloat, width: CGFloat) -> Double {
        SpeedChoice.nearest(self.speed(at: place(speed) + along / max(1, width)))
    }

    /// Every line, and whether it's a long one: one stands over each preset.
    var lines: [(at: CGFloat, long: Bool)] {
        guard !presets.isEmpty else { return (0...70).map { (at: CGFloat($0) / 70, long: $0 % 10 == 0) } }
        let each = 2 * max(2, Int((24 / Double(presets.count)).rounded())), all = each * presets.count
        // From edge to edge, past the slowest and the fastest too: as wide as all that stands over it.
        return (0...all).map { (at: CGFloat($0) / CGFloat(all), long: $0 % each == each / 2) }
    }
}

/// The ruler's lines: as high as the music is now, from the speed outwards.
struct SpeedTicks {
    /// Where the speed stands, 0 to 1.
    let at: CGFloat
    let ink: Color
    var scale = SpeedScale()
    /// Where the number stands, under its mark and whole at both ends.
    static func number(_ at: CGFloat, width: CGFloat) -> CGFloat { min(width - 28, max(28, at * width)) }

    func draw(_ levels: [Float], in context: inout GraphicsContext, size: CGSize) {
        for line in scale.lines {
            let off = abs(line.at - at) * 70
            let heard = CGFloat(levels[min(levels.count - 1, Int(off * 0.68))])
            // The presets stand out, as the numbers on any ruler, and the music
            // only lifts the lines: it must never look like a song's wave.
            let rest: CGFloat = line.long ? 0.56 : 0.24
            let high = size.height * min(1, rest + heard * 0.4 * (1 - off / 110))
            let box = CGRect(x: line.at * (size.width - 2), y: size.height - high, width: 2, height: high)
            context.fill(Path(roundedRect: box, cornerRadius: 1), with: .color(ink.opacity(line.long ? 0.85 : 0.42)))
        }
    }
}

/// The speed, always there under the buttons (`Theme.speedLine`): drag along the
/// lines to change it, or tap one of your presets under them.
struct SpeedLine: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.theme) private var theme
    @Environment(\.playerInk) private var ink
    @Environment(\.previewing) private var previewing
    @AppStorage(VisualizerStyle.key) private var choice: String?
    @Binding var open: Bool
    var low = false
    /// On its side: the number before the ruler, all in one low row.
    var beside = false
    let more: () -> Void
    @State private var from: Double?
    @State private var aim = TouchAim.asking
    @State private var since = Date()
    @GestureState private var touching = false

    private var moves: Bool { previewing || choice != VisualizerStyle.none.rawValue }

    var body: some View {
        let row = SpeedChoice.row(model.presets), now = SpeedChoice.picked(row, speed: model.speed, reverb: model.reverb)
        let scale = SpeedScale(presets: row.map(\.speed))
        // Of two presets with one speed, over the one that plays.
        let mine = now.flatMap { spot in row.firstIndex { $0.id == spot.id } }
        let ticks = SpeedTicks(at: mine.map { scale.column($0) } ?? scale.place(model.speed), ink: ink, scale: scale)
        Group {
            if beside {
                HStack(spacing: 12) {
                    SpeedOpener(open: $open, more: more) {
                        HStack(spacing: 6) { number; Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.semibold)).foregroundStyle(ink.opacity(0.8)) }
                            .padding(.horizontal, 12).frame(height: 30).background(ink.opacity(0.14), in: Capsule())
                            .frame(minHeight: 40).contentShape(Rectangle())
                    }
                    .fixedSize()
                    ruler(ticks).frame(height: 30)
                }
            } else {
                // One piece, as wide as the cover: the lines, and your presets under theirs.
                VStack(spacing: 0) {
                    ruler(ticks).frame(height: top)
                    spots(row, mine, scale).frame(height: foot)
                }
                // The speed itself: in its preset's own place, or else on the mark.
                .overlay {
                    GeometryReader { geo in
                        let wide = geo.size.width / CGFloat(max(1, row.count)) - 4
                        SpeedOpener(open: $open, dials: true, more: more) { thumb(full: row.count > 6, wide: mine == nil ? nil : wide) }
                            .fixedSize()
                            // It can be taken by the finger too; a tap stays a tap.
                            .highPriorityGesture(drag(geo.size.width, scale, least: 8))
                            .position(x: mine == nil ? SpeedTicks.number(ticks.at, width: geo.size.width) : ticks.at * geo.size.width, y: mine == nil ? top / 2 + 2 : top + foot / 2)
                            .animation(.snappy(duration: 0.2), value: ticks.at)
                    }
                }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        // iOS took the touch over.
        .onChange(of: touching) { _, on in if !on { letGo() } }
    }

    private var top: CGFloat { low ? 34 : 40 }
    private var foot: CGFloat { low ? 36 : 40 }

    private var number: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(SpeedChoice.text(model.speed) + "×").font(.headline).monospacedDigit().foregroundStyle(ink)
            Text("speed").font(.caption.weight(.medium)).foregroundStyle(ink.opacity(0.8))
        }
        .lineLimit(1).fixedSize()
    }

    /// Your presets, there to tap, each under its line and all of one size.
    private func spots(_ row: [Spot], _ mine: Int?, _ scale: SpeedScale) -> some View {
        GeometryReader { geo in
            HStack(spacing: 0) {
                ForEach(Array(row.enumerated()), id: \.element.id) { at, spot in label(spot, full: row.count > 6, on: at == mine) }
            }
            .buttonStyle(CleanTapStyle(pressedOpacity: 0.6))
            .contentShape(Rectangle())
            .highPriorityGesture(drag(geo.size.width, scale, least: 8))
        }
    }

    private func thumb(full: Bool, wide: CGFloat?) -> some View {
        HStack(spacing: 3) {
            Text(SpeedChoice.text(model.speed) + (full ? "" : "×")).monospacedDigit()
            if model.reverb { Image(systemName: "wand.and.stars").font(.system(size: 9, weight: .semibold)) }
            Image(systemName: "chevron.up.chevron.down").font(.system(size: 8, weight: .bold)).opacity(0.7)
        }
        .font(.footnote.weight(.bold)).lineLimit(1).minimumScaleFactor(0.7)
        .foregroundStyle(theme.switchOn.ink(preferring: .black))
        .padding(.horizontal, wide == nil ? 9 : 3).frame(width: wide, height: 28).background(theme.switchOn, in: Capsule())
        .frame(minHeight: 44).contentShape(Rectangle())
    }

    private func label(_ spot: Spot, full: Bool, on: Bool) -> some View {
        let sound = SpeedChoice.name(spot.speed, reverb: spot.reverb)
        return Button {
            Haptics.tick()
            let now = SpeedChoice.picked(SpeedChoice.row(model.presets), speed: model.speed, reverb: model.reverb)
            // Off a preset with reverb its reverb goes too; one you turned on yourself stays.
            model.setSpeed(spot.speed, reverb: spot.reverb || (model.reverb && now?.reverb != true))
        } label: {
            HStack(spacing: 2) {
                Text(SpeedChoice.text(spot.speed) + (full ? "" : "×")).monospacedDigit()
                if spot.reverb { Image(systemName: "wand.and.stars").font(.system(size: 9, weight: .semibold)) }
            }
            .font(.footnote.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(ink)
            .modifier(SpotFace(fill: ink.opacity(0.07)))
            // The speed itself stands there.
            .opacity(on ? 0 : 1)
        }
        .allowsHitTesting(!on).accessibilityHidden(on)
        .accessibilityLabel(spot.preset.name == sound ? sound : "\(sound), \(spot.preset.name)")
        .accessibilityIdentifier("line-speed-\(spot.id)")
    }

    private func ruler(_ ticks: SpeedTicks) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                Group {
                    if moves { VisualizerView(style: .ring, strength: 1, ticks: ticks) } else {
                        Canvas { context, size in ticks.draw([0], in: &context, size: size) }
                    }
                }
                .padding(.top, 8).padding(.bottom, beside ? 0 : 4)
                // Down to the speed under it, where there is one.
                Capsule().fill(theme.switchOn).frame(width: 4).padding(.top, 2).padding(.bottom, beside ? 2 : -6)
                    .offset(x: ticks.at * (geo.size.width - 2) - 1)
                    .animation(.snappy(duration: 0.2), value: ticks.at)
            }
            .contentShape(Rectangle())
            .gesture(drag(geo.size.width, ticks.scale))
        }
        .accessibilityElement()
        .accessibilityLabel("Playback speed").accessibilityValue(SpeedChoice.text(model.speed) + "×")
        .accessibilityAdjustableAction { way in model.setSpeed(SpeedChoice.nearest(model.speed + (way == .increment ? SpeedChoice.step : -SpeedChoice.step))) }
        .accessibilityIdentifier("speedLine")
    }

    /// Measured on the screen: what is dragged goes along itself, and lagged behind the finger.
    private func drag(_ width: CGFloat, _ scale: SpeedScale, least: CGFloat = 0) -> some Gesture {
        DragGesture(minimumDistance: least, coordinateSpace: .global)
            .updating($touching) { _, on, _ in on = true }
            .onChanged { touch in
                if from == nil { from = model.speed; since = touch.time; aim = .asking; ControlDrag.asking = true }
                if aim == .asking {
                    // Along it is the speed; down is the page's, to close it.
                    aim = TouchAim.of(along: touch.translation.width, across: touch.translation.height, held: touch.time.timeIntervalSince(since))
                    if aim != .asking { ControlDrag.asking = false }
                    if aim == .ours { ControlDrag.active = true }
                }
                guard aim == .ours, let from else { return }
                let now = scale.dragged(from: from, along: touch.translation.width, width: width)
                if !SpeedChoice.same(now, model.speed) { Haptics.tick(); model.setSpeed(now) }
            }
            .onEnded { _ in letGo() }
    }

    private func letGo() {
        guard from != nil else { return }
        from = nil
        ControlDrag.asking = false
        ControlDrag.active = false
    }
}

/// One button of the row under the ruler.
private struct SpotFace: ViewModifier {
    let fill: Color
    func body(content: Content) -> some View {
        content.frame(maxWidth: .infinity).frame(height: 28).background(fill, in: Capsule()).padding(.horizontal, 2)
            .frame(maxHeight: .infinity).contentShape(Rectangle())
    }
}

private struct OpenPlayerKey: EnvironmentKey { static let defaultValue: () -> Void = {} }
extension EnvironmentValues {
    /// Opens Now Playing from a page under it.
    var openPlayer: () -> Void {
        get { self[OpenPlayerKey.self] }
        set { self[OpenPlayerKey.self] = newValue }
    }
}

/// A square cover, and the words beside its foot. The cover's side is always a
/// whole number of points: measured as a share of the page it never came to
/// rest on some phones, and the app stood still.
struct CoverBeside: Layout {
    var gap: CGFloat = 16
    static func side(_ width: CGFloat) -> CGFloat { min(280, (width * 0.58).rounded(.down)) }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? 360
        return CGSize(width: width, height: Self.side(width))
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let side = Self.side(bounds.width)
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(width: side, height: side))
        guard subviews.count > 1 else { return }
        subviews[1].place(at: CGPoint(x: bounds.minX + side + gap, y: bounds.maxY), anchor: .bottomLeading,
                          proposal: ProposedViewSize(width: max(0, bounds.width - side - gap), height: side))
    }
}

/// Whether Home shows the song on now big: the small player says nothing twice
/// and comes when that is scrolled away.
final class HomeSong: ObservableObject {
    static let shared = HomeSong()
    @Published private(set) var big = false
    private var seen = false, here = false
    func moved(foot: CGFloat) { seen = foot > 70; say() }
    func page(_ on: Bool) { here = on; say() }
    private func say() { if big != (seen && here) { big = seen && here } }
}

/// The foot of the big song, in Home's own room.
struct HomeSongFoot: PreferenceKey {
    static let defaultValue: CGFloat = -1
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// The song on now, big, at the top of Home (`HomeStyle.now`).
struct HomeNow: View {
    @Environment(\.theme) private var theme
    @Environment(\.openPlayer) private var open
    @EnvironmentObject private var model: AppModel
    private var onPlay: Color { theme.switchOn.ink(preferring: .black) }

    var body: some View {
        Button(action: open) {
            CoverBeside {
                Cover(url: model.coverUrl, radius: theme.coverRadius)
                    .overlay { RoundedRectangle(cornerRadius: theme.coverRadius, style: .continuous).strokeBorder(.white.opacity(0.12), lineWidth: 0.7) }
                    .shadow(color: .black.opacity(0.4), radius: 16, y: 10)
                    .editorPart(.cover, "screen-tile")
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.title).font(theme.title(.title3, .title3)).foregroundStyle(theme.text).lineLimit(3).minimumScaleFactor(0.85)
                    Text(model.artist).font(.subheadline).foregroundStyle(theme.text.opacity(0.8)).lineLimit(2)
                }
                .multilineTextAlignment(.leading)
                .padding(.bottom, 58)
            }
            .padding(.horizontal, 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(CleanTapStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("\(model.title), \(model.artist)").accessibilityHint("Opens Now Playing")
        .accessibilityIdentifier("homeNow")
        // Pause and play right here, under the words.
        .overlay {
            CoverBeside {
                Color.clear.allowsHitTesting(false)
                Button { Haptics.tick(); model.togglePause() } label: {
                    Group { if model.loading { ProgressView().tint(onPlay) } else { Image(systemName: model.audible ? "pause.fill" : "play.fill").font(.title3) } }
                        .foregroundStyle(onPlay).frame(width: 46, height: 46).background(theme.switchOn, in: Circle()).contentShape(Circle())
                }
                .buttonStyle(CleanTapStyle())
                .accessibilityLabel(model.audible ? "Pause" : "Play").accessibilityIdentifier("homeNowPlay")
            }
            .padding(.horizontal, 16)
        }
    }
}
