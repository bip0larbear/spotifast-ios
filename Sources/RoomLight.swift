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
    /// lighter than white words allow. Colors that meet made brown and grey, so
    /// the clear ones count for more and stay as clear as they were.
    nonisolated static func glow(_ points: [Float]) -> [Float] {
        var hues = points, plain = points
        for at in stride(from: 0, to: points.count, by: 4) {
            let clear = max(points[at], points[at + 1], points[at + 2]) - min(points[at], points[at + 1], points[at + 2])
            let weight = points[at + 3] * (0.15 + clear)
            for c in 0..<3 { hues[at + c] *= weight }
            hues[at + 3] = weight
            plain[at] = clear; plain[at + 1] = 0; plain[at + 2] = 0
        }
        for _ in 0..<3 { hues = smear(smear(hues, step: 1), step: side); plain = smear(smear(plain, step: 1), step: side) }
        var peak: Float = 0
        for at in stride(from: 0, to: hues.count, by: 4) {
            let solid = plain[at + 3], weight = max(hues[at + 3], 0.00001)
            guard solid > 0.002 else { for c in 0..<4 { hues[at + c] = 0 }; continue }
            var r = hues[at] / weight, g = hues[at + 1] / weight, b = hues[at + 2] / weight
            let left = max(r, g, b) - min(r, g, b)
            let lift = left > 0.02 ? min(2.4, max(1, 1.15 * plain[at] / solid / left)) : 1
            let grey = 0.3 * r + 0.59 * g + 0.11 * b
            r = min(1, max(0, grey + (r - grey) * lift)); g = min(1, max(0, grey + (g - grey) * lift)); b = min(1, max(0, grey + (b - grey) * lift))
            // Yellow made dark is olive: it glows as amber instead, as an ember does.
            if r > g, g > b { g -= 0.4 * (g - b) * min(1, (r - g) / (0.12 * r)) }
            hues[at] = r; hues[at + 1] = g; hues[at + 2] = b; hues[at + 3] = solid
            peak = max(peak, lightness(r, g, b))
        }
        // A dark cover keeps its dark room.
        let down = min(0.78, pow(most / max(peak, 0.0001), 1 / 2.4))
        for at in stride(from: 0, to: hues.count, by: 4) { for c in 0..<3 { hues[at + c] *= down * hues[at + 3] } }
        return hues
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
                    .frame(width: geo.size.width, height: high + 8)
                    .mask {
                        VStack(spacing: 0) {
                            Color.black
                            LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 20)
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

/// The ruler's lines: as high as the music is now, from the speed outwards.
struct SpeedTicks {
    /// Where the speed stands, 0 to 1.
    let at: CGFloat
    let ink: Color
    /// Where the number stands, over its mark and whole at both ends.
    static func number(_ at: CGFloat, width: CGFloat) -> CGFloat { min(width - 50, max(50, at * width)) }
    /// Two for every step of the speed.
    static let count = 71

    static func place(_ speed: Double) -> CGFloat {
        CGFloat((min(SpeedChoice.most, max(SpeedChoice.least, speed)) - SpeedChoice.least) / (SpeedChoice.most - SpeedChoice.least))
    }
    /// The speed after a drag `along` a ruler this wide: on a line, and never past its ends.
    static func dragged(from speed: Double, along: CGFloat, width: CGFloat) -> Double {
        SpeedChoice.nearest(speed + Double(along / max(1, width)) * (SpeedChoice.most - SpeedChoice.least))
    }

    func draw(_ levels: [Float], in context: inout GraphicsContext, size: CGSize) {
        let gap = (size.width - 2) / CGFloat(Self.count - 1), middle = at * CGFloat(Self.count - 1)
        for line in 0..<Self.count {
            let off = abs(CGFloat(line) - middle)
            let heard = CGFloat(levels[min(levels.count - 1, Int(off * 0.68))])
            // 0.25, 0.5, 0.75 and so on stand out, as on any ruler, and the
            // music only lifts the lines: it must never look like a song's wave.
            let whole = line % 10 == 0, rest: CGFloat = whole ? 0.56 : 0.24
            let high = size.height * min(1, rest + heard * 0.4 * (1 - off / 110))
            let clear = whole ? 0.85 : 0.42
            let box = CGRect(x: CGFloat(line) * gap, y: size.height - high, width: 2, height: high)
            context.fill(Path(roundedRect: box, cornerRadius: 1), with: .color(ink.opacity(clear)))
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
        let ticks = SpeedTicks(at: SpeedTicks.place(model.speed), ink: ink)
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
                VStack(spacing: 0) {
                    ruler(ticks, flag: 20).frame(height: low ? 46 : 52)
                    spots.frame(height: low ? 34 : 38)
                }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    private var number: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(SpeedChoice.text(model.speed) + "×").font(.headline).monospacedDigit().foregroundStyle(ink)
            Text("speed").font(.caption.weight(.medium)).foregroundStyle(ink.opacity(0.8))
        }
        .lineLimit(1).fixedSize()
    }

    /// Your presets, there to tap, and what opens the rest: reverb, Karaoke, adding one.
    private var spots: some View {
        let row = SpeedChoice.row(model.presets), now = SpeedChoice.picked(row, speed: model.speed, reverb: model.reverb)
        return HStack(spacing: row.count > 6 ? 4 : 6) {
            ForEach(row) { spot in
                let on = spot.id == now?.id, sound = SpeedChoice.name(spot.speed, reverb: spot.reverb)
                Button {
                    Haptics.tick()
                    // Off a preset with reverb its reverb goes too; one you turned on yourself stays.
                    model.setSpeed(spot.speed, reverb: spot.reverb || (model.reverb && now?.reverb != true))
                } label: {
                    HStack(spacing: 2) {
                        Text(SpeedChoice.text(spot.speed) + (row.count > 6 ? "" : "×")).monospacedDigit()
                        if spot.reverb { Image(systemName: "wand.and.stars").font(.system(size: 9, weight: .semibold)) }
                    }
                    .font(.footnote.weight(on ? .bold : .medium)).lineLimit(1).minimumScaleFactor(0.7)
                    .foregroundStyle(on ? theme.switchOn.ink(preferring: .black) : ink)
                    .modifier(SpotFace(fill: on ? theme.switchOn : ink.opacity(0.14)))
                }
                .accessibilityLabel(spot.preset.name == sound ? sound : "\(sound), \(spot.preset.name)")
                .accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("line-speed-\(spot.id)")
            }
            SpeedOpener(open: $open, more: more) {
                HStack(spacing: 6) {
                    Image(systemName: "slider.horizontal.3")
                    if row.isEmpty { Text("Add a preset") }
                }
                .font(.footnote.weight(.semibold)).foregroundStyle(ink)
                .modifier(SpotFace(fill: ink.opacity(0.14)))
            }
        }
        .buttonStyle(CleanTapStyle(pressedOpacity: 0.6))
    }

    /// `flag`: the room over it for the number, which goes along with the mark.
    private func ruler(_ ticks: SpeedTicks, flag: CGFloat = 0) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                if flag > 0 {
                    number.position(x: SpeedTicks.number(ticks.at, width: geo.size.width), y: flag / 2)
                        .animation(.snappy(duration: 0.2), value: ticks.at)
                }
                Group {
                    if moves { VisualizerView(style: .ring, strength: 1, ticks: ticks) } else {
                        Canvas { context, size in ticks.draw([0], in: &context, size: size) }
                    }
                }
                .padding(.top, flag + (flag > 0 ? 4 : 8))
                Capsule().fill(theme.switchOn).frame(width: 4).padding(.top, flag > 0 ? flag + 1 : 2).padding(.bottom, flag > 0 ? 0 : 2)
                    .offset(x: ticks.at * (geo.size.width - 2) - 1)
                    .animation(.snappy(duration: 0.2), value: ticks.at)
            }
            .contentShape(Rectangle())
            .gesture(drag(geo.size.width))
        }
        // iOS took the touch over.
        .onChange(of: touching) { _, on in if !on { letGo() } }
        .accessibilityElement()
        .accessibilityLabel("Playback speed").accessibilityValue(SpeedChoice.text(model.speed) + "×")
        .accessibilityAdjustableAction { way in model.setSpeed(SpeedChoice.nearest(model.speed + (way == .increment ? SpeedChoice.step : -SpeedChoice.step))) }
        .accessibilityIdentifier("speedLine")
    }

    private func drag(_ width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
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
                let now = SpeedTicks.dragged(from: from, along: touch.translation.width, width: width)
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
        content.frame(maxWidth: .infinity).frame(height: 28).background(fill, in: Capsule())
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
                    Text(model.artist).font(.subheadline).foregroundStyle(theme.dim).lineLimit(2)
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
