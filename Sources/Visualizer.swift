import AVFoundation
import spotifast_coreFFI
import SwiftUI

/// Moves with the sound being heard, behind the buttons on Now Playing and, if
/// wanted, the mini player. The first two are the PC app's.
enum VisualizerStyle: String, CaseIterable, Identifiable {
    case none
    /// Bass to treble, each bar with a cap that hangs a moment and drops.
    case bars
    /// The sound's own wave, as a glowing line.
    case wave
    /// Bars up and down from the middle, the bass in the centre.
    case twin
    /// Lit blocks, as on an old hi-fi.
    case blocks
    /// Soft filled curves.
    case hills
    /// Bars all around the play button.
    case ring

    var id: String { rawValue }
    var name: String {
        switch self {
        case .none: "None"
        case .bars: "Spectrum"
        case .wave: "Neon wave"
        case .twin: "Twin bars"
        case .blocks: "Lit blocks"
        case .hills: "Hills"
        case .ring: "Around the play button"
        }
    }

    // MARK: What's chosen

    /// One for every theme, chosen in Settings; without it the theme decides.
    static let key = "visualizer", miniKey = "visualizerMini"

    static func chosen(_ choice: String?, theme: Theme) -> VisualizerStyle { choice.flatMap(VisualizerStyle.init) ?? theme.visualizer }
    static func onMini(_ choice: String?, mini: Bool, theme: Theme) -> VisualizerStyle {
        let own = choice.flatMap(VisualizerStyle.init)
        let style = own.map { mini ? $0 : .none } ?? (theme.miniVisualizer ? theme.visualizer : .none)
        // Its play button has no room around it.
        return style == .ring ? .none : style
    }

    /// Behind the buttons, or around the play button: one of the two. Where
    /// there is no round button to go around, bars stand behind them instead.
    static func drawn(_ style: VisualizerStyle, around: Bool, theme: Theme) -> VisualizerStyle {
        guard style == .ring else { return around ? .none : style }
        if around { return theme.takesRing ? .ring : .none }
        return theme.takesRing ? .none : .twin
    }

    /// A play button as wide as 1 has a ring as wide as this.
    static let ringRoom: CGFloat = 1.45
    /// Closer in where the speed ruler stands right under it.
    static func ringRoom(_ theme: Theme) -> CGFloat { theme.ruled ? 1.32 : ringRoom }
}

/// How high everything stands now: up at once with the sound, down at a steady
/// pace by the clock, however often it's drawn.
final class VisualizerMeter {
    static let bands = 48, points = 160
    private(set) var levels = [Float](repeating: 0, count: bands)
    private(set) var caps = [Float](repeating: 0, count: bands)
    private(set) var wave = [Float](repeating: 0, count: points)
    private var hangs = [Double](repeating: 0, count: bands)
    private var drops = [Double](repeating: 0, count: bands)
    private var last: Date?

    /// Heights a second; seconds a cap hangs; how fast it gathers speed.
    static let fall = 2.4, hang = 0.35, gravity = 2.4

    var settled: Bool { caps.allSatisfy { $0 < 0.004 } && wave.allSatisfy { abs($0) < 0.004 } }

    /// `heard` fills in the levels and the wave; nil when there is no sound.
    func step(to now: Date, heard: ((_ levels: inout [Float], _ wave: inout [Float]) -> Void)?) {
        let since = last.map { min(0.25, max(0, now.timeIntervalSince($0))) } ?? 0
        last = now
        var target = [Float](repeating: 0, count: Self.bands), line = [Float](repeating: 0, count: Self.points)
        heard?(&target, &line)
        for i in 0..<Self.bands {
            levels[i] = max(target[i], levels[i] - Float(Self.fall * since))
            if levels[i] < 0.004 { levels[i] = 0 }
            if levels[i] >= caps[i] {
                caps[i] = levels[i]; hangs[i] = Self.hang; drops[i] = 0
            } else if hangs[i] > 0 {
                hangs[i] -= since
            } else {
                drops[i] += Self.gravity * since
                caps[i] = max(levels[i], caps[i] - Float(drops[i] * since))
            }
        }
        // Without sound the line sinks to rest instead of vanishing.
        let left = Float(pow(0.004, since))
        for i in 0..<Self.points { wave[i] = heard == nil ? wave[i] * left : line[i] }
    }

    /// A song's worth of movement made up from the clock, for pictures and tests.
    static func madeUp(_ at: Double, _ levels: inout [Float], _ wave: inout [Float]) {
        for i in levels.indices {
            let x = Double(i) / Double(levels.count)
            let pulse: Double = max(0, sin(at * 6.3))
            let beat: Double = pulse * pulse * pulse * exp(-x * 5) * 0.35
            let slow: Double = 0.16 * sin(x * 21 + at * 2.1)
            let quick: Double = 0.12 * sin(x * 47 - at * 3.7)
            let body: Double = 0.62 - x * 0.34 + slow + quick
            levels[i] = Float(min(1, max(0.03, body + beat)))
        }
        for i in wave.indices {
            let x = Double(i) / Double(wave.count)
            let low: Double = 0.55 * sin(x * 19 + at * 3)
            let high: Double = 0.28 * sin(x * 43 - at * 5)
            let swell: Double = 0.75 + 0.25 * sin(at * 2)
            wave[i] = Float((low + high) * swell)
        }
    }

    /// One moment of it, for a chip in the editor.
    static let still: VisualizerMeter = {
        let meter = VisualizerMeter()
        meter.step(to: Date(timeIntervalSince1970: 0)) { madeUp(1.3, &$0, &$1) }
        return meter
    }()
}

/// Asks the engine what the speaker plays now.
@MainActor
enum HeardSound {
    /// How many are on screen: the engine keeps the sound only for them.
    private static var watching = 0 { didSet { spotifast_watch(watching > 0) } }
    static func watch() { watching += 1 }
    static func unwatch() { watching = max(0, watching - 1) }

    /// How late the sound is behind what the engine gave: Bluetooth's own delay.
    private static var late: (seconds: Double, at: Date) = (0, .distantPast)
    private static func lateness(_ now: Date) -> Double {
        if abs(now.timeIntervalSince(late.at)) > 2 {
            let session = AVAudioSession.sharedInstance()
            late = (session.outputLatency + session.ioBufferDuration, now)
        }
        return late.seconds
    }

    /// What Sing adds to that, in seconds of the song.
    static var singing = 0.0

    static func read(speed: Double, now: Date, _ levels: inout [Float], _ wave: inout [Float]) {
        let lag = UInt32(max(0, (lateness(now) * speed + singing) * AudioOut.rate))
        spotifast_spectrum(&levels, UInt32(levels.count), lag, Float(speed))
        spotifast_wave(&wave, UInt32(wave.count), lag, Float(speed))
    }
}

/// The drawing itself, from a meter; the editor's chips use it too.
enum VisualizerInk {
    /// From the bass to the treble: the cover's colour on themes that take
    /// theirs from it, else the accent, then a sixth of the way round the wheel.
    static func colours(accent: Color, cover: Color?, dark: Bool) -> [Color] {
        func parts(_ colour: Color) -> (h: CGFloat, s: CGFloat) {
            var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            UIColor(colour).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
            return (h, b < 0.02 ? 0 : s)
        }
        // A grey cover has no hue to give.
        var from = parts(accent)
        if let cover { let own = parts(cover); if own.s > 0.15 { from = own } }
        guard from.s > 0.08 else { return [accent, accent] }
        let s = max(0.6, from.s), b: CGFloat = dark ? 0.95 : 0.7
        let turns: [CGFloat] = [0, 1.0 / 12, 1.0 / 6]
        return turns.map { (turn: CGFloat) -> Color in
            let hue: CGFloat = (from.h + turn).truncatingRemainder(dividingBy: 1)
            return Color(hue: Double(hue), saturation: Double(s), brightness: Double(b))
        }
    }

    static func draw(_ style: VisualizerStyle, _ meter: VisualizerMeter, in c: inout GraphicsContext, size: CGSize, colours: [Color]) {
        let w = size.width, h = size.height
        guard w > 8, h > 4 else { return }
        let across = GraphicsContext.Shading.linearGradient(Gradient(colors: colours), startPoint: .zero, endPoint: CGPoint(x: w, y: 0))
        switch style {
        case .none: break
        case .bars:
            let levels = fitted(meter.levels, to: w), caps = fitted(meter.caps, to: w)
            let gap: CGFloat = w < 90 ? 1 : 2, reach: CGFloat = h - 5
            let count = CGFloat(levels.count), each: CGFloat = (w - gap * (count - 1)) / count
            var bars = Path(), tops = Path()
            for (i, level) in levels.enumerated() {
                let x = CGFloat(i) * (each + gap), tall = CGFloat(level) * reach
                if tall > 0.5 { bars.addRoundedRect(in: CGRect(x: x, y: h - tall, width: each, height: tall), cornerSize: CGSize(width: min(2, each / 2), height: min(2, each / 2))) }
                if caps[i] > 0.01 { tops.addRect(CGRect(x: x, y: h - CGFloat(caps[i]) * reach - 4, width: each, height: 2)) }
            }
            // The foot glows with the bass.
            let bass = Double(meter.levels.prefix(6).reduce(0, +) / 6)
            c.fill(Path(CGRect(x: 0, y: h / 2, width: w, height: h / 2)),
                   with: .linearGradient(Gradient(colors: [colours[0].opacity(0), colours[0].opacity(0.35 * bass * bass)]), startPoint: CGPoint(x: 0, y: h / 2), endPoint: CGPoint(x: 0, y: h)))
            c.fill(bars, with: across)
            c.fill(tops, with: across)
        case .wave:
            func line(_ scale: CGFloat) -> Path {
                Path { p in
                    for (i, y) in meter.wave.enumerated() {
                        let x: CGFloat = w * CGFloat(i) / CGFloat(meter.wave.count - 1)
                        let up: CGFloat = CGFloat(y) * h * 0.46 * scale
                        let point = CGPoint(x: x, y: h / 2 - up)
                        if i == 0 { p.move(to: point) } else { p.addLine(to: point) }
                    }
                }
            }
            let thick = min(1, max(0.5, h / 90)), main = line(1)
            func stroke(_ path: Path, _ width: CGFloat, _ strength: Double) {
                var layer = c
                layer.opacity *= strength
                layer.stroke(path, with: across, style: StrokeStyle(lineWidth: width * thick, lineCap: .round, lineJoin: .round))
            }
            stroke(line(-0.6), 1, 0.35)
            stroke(main, 14, 0.12); stroke(main, 7, 0.25); stroke(main, 2.5, 1)
        case .twin:
            let half = fitted(meter.levels, to: w / 2), gap: CGFloat = w < 90 ? 1 : 3
            let each: CGFloat = (w / 2 - gap * CGFloat(half.count)) / CGFloat(half.count)
            var bars = Path()
            for (i, level) in half.enumerated() {
                let tall = max(each, CGFloat(level) * h), away = gap / 2 + CGFloat(i) * (each + gap)
                for x in [w / 2 + away, w / 2 - away - each] {
                    bars.addRoundedRect(in: CGRect(x: x, y: (h - tall) / 2, width: each, height: tall), cornerSize: CGSize(width: each / 2, height: each / 2))
                }
            }
            c.fill(bars, with: .linearGradient(Gradient(colors: colours.reversed() + colours.dropFirst()), startPoint: .zero, endPoint: CGPoint(x: w, y: 0)))
        case .blocks:
            let count = max(8, min(24, Int(w / 14))), rows = max(4, min(16, Int(h / 9))), gap: CGFloat = 2
            let levels = resampled(meter.levels, count), caps = resampled(meter.caps, count)
            let each: CGFloat = (w - gap * CGFloat(count - 1)) / CGFloat(count)
            let tall: CGFloat = (h - gap * CGFloat(rows - 1)) / CGFloat(rows)
            var lit = Path()
            for i in 0..<count {
                let on = Int((levels[i] * Float(rows)).rounded()), cap = Int((caps[i] * Float(rows)).rounded())
                for row in 0..<rows where row < on || (cap > 0 && row == cap - 1) {
                    let x: CGFloat = CGFloat(i) * (each + gap)
                    let up: CGFloat = CGFloat(row + 1) * tall + CGFloat(row) * gap
                    lit.addRect(CGRect(x: x, y: h - up, width: each, height: tall))
                }
            }
            c.fill(lit, with: .linearGradient(Gradient(colors: colours), startPoint: CGPoint(x: 0, y: h), endPoint: .zero))
        case .hills:
            func hill(_ levels: [Float], _ scale: CGFloat) -> Path {
                Path { p in
                    let step = w / CGFloat(levels.count - 1)
                    func at(_ i: Int) -> CGPoint { CGPoint(x: CGFloat(i) * step, y: h - CGFloat(levels[i]) * h * scale) }
                    p.move(to: CGPoint(x: 0, y: h))
                    p.addLine(to: at(0))
                    for i in 1..<levels.count {
                        let a = at(i - 1), b = at(i), middle = (a.x + b.x) / 2
                        p.addCurve(to: b, control1: CGPoint(x: middle, y: a.y), control2: CGPoint(x: middle, y: b.y))
                    }
                    p.addLine(to: CGPoint(x: w, y: h))
                    p.closeSubpath()
                }
            }
            var back = c
            back.opacity *= 0.4
            back.fill(hill(resampled(meter.caps, 9), 1), with: across)
            c.fill(hill(resampled(meter.levels, 13), 0.8), with: across)
        case .ring:
            // The bass at the foot, up both sides to the treble at the top.
            let outer = min(w, h) / 2, inner = outer * 0.73, thick = max(1.5, inner * 0.055)
            let half = resampled(meter.levels, w < 60 ? 9 : 24)
            var rays = Path()
            for (i, heard) in half.enumerated() {
                // Short when it is silent, never gone: it is part of the button.
                let level = max(heard, 0.12)
                let turn = (CGFloat(i) + 0.5) / CGFloat(half.count) * .pi
                // Shorter at the sides, where the other buttons are.
                let long = CGFloat(level) * (outer - inner - thick / 2) * (0.6 + 0.4 * abs(cos(turn)))
                for side in [CGFloat(1), -1] {
                    let x = side * sin(turn), y = cos(turn)
                    rays.move(to: CGPoint(x: w / 2 + x * inner, y: h / 2 + y * inner))
                    rays.addLine(to: CGPoint(x: w / 2 + x * (inner + long), y: h / 2 + y * (inner + long)))
                }
            }
            c.stroke(rays, with: across, style: StrokeStyle(lineWidth: thick, lineCap: .round))
        }
    }

    /// As many bars as there's room for, five points each.
    private static func fitted(_ levels: [Float], to width: CGFloat) -> [Float] {
        let room = Int(width / 5)
        return resampled(levels, max(6, min(levels.count, room)))
    }

    /// The loudest of the bands each new one covers.
    static func resampled(_ levels: [Float], _ count: Int) -> [Float] {
        guard count < levels.count, count > 0 else { return levels }
        var out: [Float] = []
        out.reserveCapacity(count)
        for i in 0..<count {
            let from: Int = i * levels.count / count
            let next: Int = (i + 1) * levels.count / count
            out.append(levels[from..<max(from + 1, next)].max() ?? 0)
        }
        return out
    }
}

private struct PlayerOpenKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// Now Playing covers the page: what lies under it needn't move.
    var playerOpen: Bool {
        get { self[PlayerOpenKey.self] }
        set { self[PlayerOpenKey.self] = newValue }
    }
}

/// The moving picture. Stands still, costing nothing, whenever nothing is heard here.
struct VisualizerView: View {
    let style: VisualizerStyle
    /// Behind words, so held back.
    var strength = 0.42
    /// Dimmer towards its foot, where small words stand on it.
    var footed = true
    /// The speed's ruler in its place, moved by the same sound.
    var ticks: SpeedTicks?
    @EnvironmentObject private var model: AppModel
    @Environment(\.theme) private var theme
    @Environment(\.scenePhase) private var phase
    @Environment(\.previewing) private var previewing
    @Environment(\.playerOpen) private var covered
    @State private var meter = VisualizerMeter()
    @State private var asleep = true

    /// Another device's sound isn't here to be seen.
    private var sounding: Bool { model.playing && !model.loading && !model.mirroring }
    private var moves: Bool { sounding && (phase == .active || previewing) && !covered }

    private var colours: [Color] {
        // As the button it goes around.
        if style == .ring { return [theme.switchOn, theme.switchOn] }
        let cover: Color? = theme.tintsFromCover ? model.tint : nil
        return VisualizerInk.colours(accent: theme.switchOn, cover: cover, dark: theme.scheme == .dark)
    }

    private var resting: Bool { !moves && asleep && !previewing }

    /// Moves everything on to where it is at `now`.
    private func step(to now: Date) {
        guard moves else { meter.step(to: now, heard: nil); return }
        let speed: Double = model.speed
        if Demo.on || model.uri == AppModel.sampleUri {
            let at: Double = now.timeIntervalSince1970.truncatingRemainder(dividingBy: 1000) * speed
            meter.step(to: now) { VisualizerMeter.madeUp(at, &$0, &$1) }
        } else {
            meter.step(to: now) { HeardSound.read(speed: speed, now: now, &$0, &$1) }
        }
    }

    private func picture(at now: Date, _ colours: [Color]) -> some View {
        Canvas { context, size in
            // The editor shows it even with nothing playing.
            if let ticks {
                if !previewing || moves { step(to: now) }
                ticks.draw(previewing && !moves ? VisualizerMeter.still.levels : meter.levels, in: &context, size: size)
            } else if previewing, !moves {
                VisualizerInk.draw(style, .still, in: &context, size: size, colours: colours)
            } else {
                step(to: now)
                VisualizerInk.draw(style, meter, in: &context, size: size, colours: colours)
            }
        }
    }

    private var foot: LinearGradient {
        let low = Color.black.opacity(footed && style != .ring ? 0.4 : 1)
        let stops: [Gradient.Stop] = [.init(color: .black, location: 0.45), .init(color: low, location: 0.85)]
        return LinearGradient(stops: stops, startPoint: .top, endPoint: .bottom)
    }

    var body: some View {
        let colours = colours
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !moves && asleep)) { time in
            picture(at: time.date, colours)
        }
        .mask { foot }
        // Gone once the music has stopped: at rest it's a line across the buttons.
        .opacity(resting && style != .ring ? 0 : strength)
        .animation(.easeOut(duration: 0.5), value: resting)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task(id: moves) {
            guard moves else {
                // Long enough for it all to sink to rest.
                try? await Task.sleep(for: .seconds(2))
                if !Task.isCancelled { asleep = true }
                return
            }
            asleep = false
            HeardSound.watch()
            defer { HeardSound.unwatch() }
            while !Task.isCancelled { try? await Task.sleep(for: .seconds(3600)) }
        }
    }
}

/// Behind the buttons on Now Playing, or on the mini player: as Settings or the theme says.
struct PlayerVisualizer: View {
    @Environment(\.theme) private var theme
    @Environment(\.previewing) private var previewing
    @AppStorage(VisualizerStyle.key) private var choice: String?
    @AppStorage(VisualizerStyle.miniKey) private var mini = false
    var onMini = false
    /// The one that stands behind the play button alone.
    var around = false

    var body: some View {
        // The theme editor shows the theme's own.
        let own = previewing ? nil : choice
        let style = onMini ? VisualizerStyle.onMini(own, mini: mini, theme: theme) : VisualizerStyle.drawn(VisualizerStyle.chosen(own, theme: theme), around: around, theme: theme)
        if style != .none { VisualizerView(style: style, strength: onMini ? 0.26 : around ? 0.95 : 0.42, footed: !onMini) }
    }
}

/// Settings > Visualizer.
struct VisualizerSection: View {
    @AppStorage(VisualizerStyle.key) private var choice: String?
    @AppStorage(VisualizerStyle.miniKey) private var mini = false

    var body: some View {
        Section {
            Picker("Visualizer", selection: Binding(get: { choice ?? "" }, set: { choice = $0.isEmpty ? nil : $0 })) {
                Text("The theme’s own").tag("")
                ForEach(VisualizerStyle.allCases) { Text($0.name).tag($0.rawValue) }
            }
            .accessibilityIdentifier("visualizer")
            if let choice, ![VisualizerStyle.none, .ring].map(\.rawValue).contains(choice) {
                Toggle("On the mini player too", isOn: $mini).accessibilityIdentifier("visualizerMini")
            }
        } footer: {
            Text("Moves with the music on Now Playing. A Canvas video takes its place. It uses some battery while it’s on screen.")
        }
    }
}

/// What the editors show on a choice.
struct VisualizerPicture: View {
    let style: VisualizerStyle
    let look: Theme
    var side: CGFloat?
    var body: some View {
        if style == .none { Image(systemName: "nosign").font(.title3) } else {
            Canvas { context, size in
                VisualizerInk.draw(style, .still, in: &context, size: size, colours: style == .ring ? [look.switchOn, look.switchOn] : VisualizerInk.colours(accent: look.switchOn, cover: nil, dark: look.scheme == .dark))
            }
            .frame(width: side ?? 52, height: side ?? 32)
        }
    }
}
