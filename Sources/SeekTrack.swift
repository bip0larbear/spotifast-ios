import SwiftUI

/// The drawn part of the seek bar, in the theme's style. Touch handling stays
/// in `ScrubBar`; this only draws.
struct SeekTrack: View {
    @Environment(\.playerInk) private var ink
    let style: SeekBarStyle
    let fraction: Double
    let width: CGFloat
    let dragging: Bool
    let loading: Bool
    /// The song's real waveform (100 bars, 0–255), or nil until measured.
    let bars: [UInt8]?
    let accent: Color
    /// "1:24 / 3:43", shown at the playhead by the mirrored waveform.
    var label: String = ""
    /// SoundCloud: the playhead stays mid-screen and the waveform slides
    /// under it (mirrored waveform only).
    var scroll = false
    /// The line without its dot, thicker under the finger (a phone's own player).
    var plain = false
    /// The played part in the main colour, not in the words'.
    var tinted = false
    /// Lyric lines for the lane over the sliding waveform: where each starts
    /// and ends (song fractions) and its words.
    var bubbles: [LyricSpan] = []

    /// The sliding waveform's height, without the lyric lane.
    static let slidingHeight: CGFloat = 88

    var body: some View {
        let x = width * fraction
        ZStack(alignment: .leading) {
            switch style {
            case .line:
                let thick: CGFloat = plain ? (dragging ? 13 : 7) : (dragging ? 6 : 4)
                // The played part is cut to the same rounded ends.
                Capsule().fill(ink.opacity(0.25))
                    .overlay(alignment: .leading) { (tinted ? accent : ink.opacity(plain && !dragging ? 0.8 : 1)).frame(width: x) }
                    .overlay { LoadingSweep(active: loading) }
                    .clipShape(Capsule())
                    .frame(height: thick)
                if !plain {
                    Circle().fill(ink)
                        .frame(width: dragging ? 18 : 12, height: dragging ? 18 : 12)
                        .offset(x: x - (dragging ? 9 : 6))
                }
            case .wave:
                WaveBars(bars: bars, fraction: fraction, accent: accent, loading: loading)
                    .frame(height: dragging ? 40 : 34)
                if dragging {
                    Capsule().fill(ink).frame(width: 2, height: 42).offset(x: x - 1)
                }
            case .mirror where scroll:
                // The waveform is three screens long; its played point sits
                // under the fixed playhead in the middle.
                let long = width * 3
                let shift = width / 2 - long * fraction
                VStack(spacing: 0) {
                if !bubbles.isEmpty {
                    LyricLane(spans: bubbles, fraction: fraction, accent: accent, width: width, long: long, shift: shift)
                        .frame(width: width, height: 38)
                }
                ZStack(alignment: .leading) {
                    VStack(spacing: 2) {
                        WaveBars(bars: bars, fraction: fraction, accent: accent, loading: loading, anchor: .bottom, count: 160, rest: ink)
                        // Its reflection, fading out.
                        WaveBars(bars: bars, fraction: fraction, accent: accent, loading: loading, anchor: .top, count: 160, rest: ink)
                            .frame(height: 24).opacity(0.45)
                    }
                    .frame(width: long)
                    .offset(x: shift)
                    Text(label)
                        .font(.caption2.weight(.semibold)).monospacedDigit()
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(.black.opacity(0.88))
                        .fixedSize()
                        .position(x: width / 2, y: Self.slidingHeight - 35)
                }
                .frame(width: width, height: Self.slidingHeight, alignment: .leading)
                .clipped()
                }
            case .mirror:
                ZStack(alignment: .leading) {
                    VStack(spacing: 2) {
                        WaveBars(bars: bars, fraction: fraction, accent: accent, loading: loading, anchor: .bottom)
                        WaveBars(bars: bars, fraction: fraction, accent: accent, loading: loading, anchor: .top)
                            .frame(height: 20).opacity(0.55)
                    }
                    Text(label)
                        .font(.caption2.weight(.semibold)).monospacedDigit()
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(.black.opacity(0.75), in: Capsule())
                        .fixedSize()
                        .position(x: min(max(x, 44), width - 44), y: 34)
                }
                .frame(height: 64)
            case .arc:
                EmptyView()
            case .blocks:
                Segments(count: 28, fraction: fraction, accent: accent, round: false, loading: loading)
                    .frame(height: dragging ? 14 : 10)
            case .dots:
                Segments(count: 22, fraction: fraction, accent: accent, round: true, loading: loading)
                    .frame(height: dragging ? 14 : 11)
            }
        }
        .animation(.easeOut(duration: 0.12), value: dragging)
    }
}

/// The waveform: real loudness bars once measured, low flat bars until then.
struct WaveBars: View {
    let bars: [UInt8]?
    let fraction: Double
    let accent: Color
    let loading: Bool
    /// Where the bars stand: the middle, or the bottom/top edge (mirrored waveform).
    var anchor: VerticalAlignment = .center
    var count = 64
    /// What is still to play.
    var rest: Color?
    @Environment(\.playerInk) private var ink

    var body: some View {
        GeometryReader { geo in
            let gap: CGFloat = 1.5
            let barWidth = max(1, (geo.size.width - gap * CGFloat(count - 1)) / CGFloat(count))
            let shape = HStack(alignment: anchor, spacing: gap) {
                ForEach(0..<count, id: \.self) { i in
                    RoundedRectangle(cornerRadius: barWidth / 2)
                        .frame(width: barWidth, height: max(3, geo.size.height * height(i, of: count)))
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            ZStack(alignment: .leading) {
                (rest ?? ink.opacity(0.32))
                accent.frame(width: geo.size.width * fraction)
                // The glow only lights the bars, not the gaps between them.
                LoadingSweep(active: loading)
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .leading)
            .mask(shape)
        }
    }

    /// Bar `i` of `count`, from the 100 measured bars (the loudest of the ones it covers).
    private func height(_ i: Int, of count: Int) -> CGFloat {
        guard let bars, bars.count > 0 else { return 0.18 }
        let from = i * bars.count / count
        let to = max(from + 1, (i + 1) * bars.count / count)
        let peak = bars[from..<min(to, bars.count)].max() ?? 0
        return CGFloat(peak) / 255
    }
}

/// A row of squares or beads that light up as the song plays.
struct Segments: View {
    let count: Int
    let fraction: Double
    let accent: Color
    let round: Bool
    let loading: Bool
    @Environment(\.playerInk) private var ink

    var body: some View {
        GeometryReader { geo in
            let gap: CGFloat = round ? 4 : 3
            let size = (geo.size.width - gap * CGFloat(count - 1)) / CGFloat(count)
            HStack(spacing: gap) {
                ForEach(0..<count, id: \.self) { i in
                    let on = (Double(i) + 0.5) / Double(count) <= fraction
                    let fill = on ? accent : ink.opacity(0.22)
                    if round {
                        Circle().fill(fill).frame(width: min(size, geo.size.height), height: min(size, geo.size.height))
                            .frame(width: size)
                    } else {
                        Rectangle().fill(fill).frame(width: size, height: geo.size.height)
                    }
                }
            }
            .frame(height: geo.size.height)
            .overlay { LoadingSweep(active: loading).mask(Rectangle()) }
        }
    }
}

/// Spotify-style "it's loading" feedback: a soft white glow sweeping across,
/// over and over, for as long as the song loads. A slow pulse with Reduce Motion.
struct LoadingSweep: View {
    let active: Bool
    @Environment(\.playerInk) private var ink
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if active {
            TimelineView(.animation) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                GeometryReader { geo in
                    if reduceMotion {
                        ink.opacity(0.15 + 0.15 * sin(t * 3))
                    } else {
                        let phase = (t.truncatingRemainder(dividingBy: 1.1)) / 1.1
                        let band = max(60, geo.size.width * 0.35)
                        LinearGradient(colors: [ink.opacity(0), ink.opacity(0.85), ink.opacity(0)],
                                       startPoint: .leading, endPoint: .trailing)
                            .frame(width: band)
                            .offset(x: -band + (geo.size.width + band) * phase)
                    }
                }
            }
            .blendMode(ink == .white ? .plusLighter : .normal)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .transition(.opacity)
        }
    }
}

/// The Disc layout: a round cover that turns while it plays, with the arc
/// seek bar around it when the theme uses one. Drag along the ring to seek.
struct DiscCover: View {
    @Environment(\.playerInk) private var ink
    @EnvironmentObject private var model: AppModel
    @Environment(\.theme) private var theme
    let url: String?
    let spinning: Bool
    let arc: Bool
    @ObservedObject var clock: PlaybackClock
    @State private var dragFraction: Double?
    @State private var aim = TouchAim.asking
    @State private var since = Date()
    @GestureState private var touching = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var spin = DiscSpin()
    /// Stopped for good (paused a while): nothing to draw each frame.
    @State private var atRest = true

    /// The ring leaves a gap at the bottom: it runs from 150° round to 390°.
    /// Half off the screen, on a phone on its side, only the right of it shows.
    var side = false
    private var start: Double { side ? 316 : 150 }
    private var sweep: Double { side ? 84 : 240 }

    private func letGo() {
        dragFraction = nil
        ControlDrag.asking = false
        ControlDrag.active = false
    }

    private static func degrees(_ spot: CGPoint, side: CGFloat) -> Double {
        Double(atan2(spot.y - side / 2, spot.x - side / 2)) * 180 / .pi
    }

    private func place(_ spot: CGPoint, side: CGFloat) -> Double {
        var deg = Self.degrees(spot, side: side)
        if deg < start - 60 { deg += 360 }
        return min(1, max(0, (deg - start) / sweep))
    }

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let ring: CGFloat = arc ? 22 : 0
            let total = max(1, model.durationMs)
            let fraction = dragFraction ?? min(1, max(0, clock.ms / total))
            ZStack {
                TimelineView(.animation(paused: atRest || reduceMotion)) { context in
                    // Turns while the song really moves on, faster or slower with
                    // its speed; eases to a stop on pause, stands while loading,
                    // and goes along with you while you scrub.
                    let angle = spin.turn(to: context.date, moving: spinning && !model.loading && clock.moving(context.date),
                                          speed: model.mirroring ? 1 : model.speed, draggedMs: dragFraction.map { $0 * total })
                    DiscFace(style: theme.discStyle, angle: reduceMotion ? 0 : angle) { Cover(url: url, radius: 0) }
                }
                .task(id: spinning) {
                    if spinning { atRest = false; return }
                    // Time to slow down first.
                    try? await Task.sleep(for: .seconds(2))
                    if !Task.isCancelled { atRest = true }
                }
                .padding(ring + 8)
                .shadow(color: .black.opacity(0.4), radius: 16, y: 8)
                if arc {
                    let r = side / 2 - ring / 2
                    ArcShape(start: start, sweep: sweep).stroke(ink.opacity(0.22), style: .init(lineWidth: 5, lineCap: .round))
                        .padding(ring / 2)
                    ArcShape(start: start, sweep: sweep * fraction).stroke(theme.switchOn, style: .init(lineWidth: 5, lineCap: .round))
                        .padding(ring / 2)
                    let a = (start + sweep * fraction) * .pi / 180
                    Circle().fill(ink).frame(width: dragFraction == nil ? 14 : 20)
                        .position(x: side / 2 + r * cos(a), y: side / 2 + r * sin(a))
                    if self.side {
                        // How far it is goes along with the dot; how long it is stands at the end.
                        ForEach([false, true], id: \.self) { far in
                            let spot = far ? 1 : fraction, turn = (start + sweep * spot) * .pi / 180
                            let x: CGFloat = side / 2 + r * CGFloat(cos(turn)) + 34, y: CGFloat = side / 2 + r * CGFloat(sin(turn)) + (far ? 6 : 0)
                            Text(Int(spot * total).clock).font(far ? .footnote.weight(.medium) : .subheadline.weight(.semibold)).monospacedDigit()
                                .foregroundStyle(ink.opacity(far ? 0.7 : 1)).fixedSize()
                                .opacity(far && fraction > 0.86 ? 0 : 1)
                                .position(x: x, y: y)
                        }
                    }
                    if model.loading {
                        LoadingSweep(active: true)
                            .mask(ArcShape(start: start, sweep: sweep).stroke(style: .init(lineWidth: 5, lineCap: .round)).padding(ring / 2))
                    }
                }
            }
            .frame(width: side, height: side)
            .contentShape(Circle())
            .overlay {
                // Seeking along the ring only; the middle of the disc still taps and swipes.
                if arc {
                    Color.clear
                        .contentShape(Ring(width: ring * 2.2), eoFill: true)
                        .gesture(DragGesture(minimumDistance: 0)
                            .updating($touching) { _, on, _ in on = true }
                            .onChanged { g in
                                if aim == .asking {
                                    if dragFraction == nil { dragFraction = fraction; since = g.time; ControlDrag.asking = true }
                                    aim = TouchAim.of(g.translation, at: Self.degrees(g.startLocation, side: side), held: g.time.timeIntervalSince(since))
                                    if aim == .passing { letGo() }
                                    if aim == .ours { ControlDrag.asking = false; ControlDrag.active = true }
                                }
                                if aim == .ours { dragFraction = place(g.location, side: side) }
                            }
                            .onEnded { g in
                                if aim != .passing { model.seek(toMs: place(g.location, side: side) * total) }
                                letGo()
                                aim = .asking
                            })
                        .onChange(of: touching) { _, on in if !on { letGo(); aim = .asking } }
                        .accessibilityElement()
                        .accessibilityLabel("Song position")
                        .accessibilityValue(Int(fraction * total).clock)
                        .accessibilityAdjustableAction { direction in
                            model.seek(toMs: min(total, max(0, clock.ms + (direction == .increment ? 10_000 : -10_000))))
                        }
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

/// A ring at the edge of its frame, `width` thick (filled even-odd).
struct Ring: Shape {
    let width: CGFloat
    func path(in rect: CGRect) -> Path {
        var p = Path(ellipseIn: rect)
        p.addEllipse(in: rect.insetBy(dx: width, dy: width))
        return p
    }
}

/// Part of a circle, angles in degrees clockwise from 3 o'clock.
struct ArcShape: Shape {
    let start: Double
    let sweep: Double
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.addArc(center: CGPoint(x: rect.midX, y: rect.midY), radius: min(rect.width, rect.height) / 2,
                 startAngle: .degrees(start), endAngle: .degrees(start + max(0.01, sweep)), clockwise: false)
        return p
    }
}

/// The Full-screen art layout's background: the cover filling the screen,
/// darkening towards the controls so the text stays readable.
/// The cover blown up, blurred and dimmed behind Now Playing, so the
/// screen takes the song's own colours.
struct BlurredArtBackground: View {
    let url: String?
    let floor: Color
    var body: some View {
        ZStack {
            floor
            Cover(url: url, radius: 0)
                .scaleEffect(1.6)
                .blur(radius: 60, opaque: true)
                .saturation(1.4)
            Color.black.opacity(0.28)
        }
        .clipped()
    }
}

struct FullArtBackground: View {
    let url: String?
    let floor: Color
    /// 0…1 through the song when the art drifts (SoundCloud), else nil.
    var drift: Double? = nil
    /// The cover fills the whole space, cropped at the sides, and stays
    /// bright down to the waveform.
    var fills = false
    var body: some View {
        if fills { filled } else { faded }
    }

    private var filled: some View {
        GeometryReader { geo in
            ZStack {
                floor
                Cover(url: url, radius: 0)
                    .modifier(ArtDrift(progress: drift))
                    .frame(width: max(geo.size.width, geo.size.height), height: max(geo.size.width, geo.size.height))
                LinearGradient(stops: [.init(color: .black.opacity(0.25), location: 0), .init(color: .clear, location: 0.2),
                                       .init(color: .clear, location: 0.55), .init(color: .black.opacity(0.6), location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
    }

    private var faded: some View {
        GeometryReader { geo in
            // The whole cover, full width at the top, over a blurred copy that
            // fills the rest: filling a tall screen with a square cover would
            // cut off over half of it.
            ZStack(alignment: .top) {
                floor
                Cover(url: url, radius: 0)
                    .frame(width: geo.size.width, height: geo.size.height)
                    .scaleEffect(1.3)
                    .blur(radius: 40)
                    .overlay(Color.black.opacity(0.3))
                    .clipped()
                Cover(url: url, radius: 0)
                    .modifier(ArtDrift(progress: drift))
                    .frame(width: geo.size.width, height: geo.size.width)
                    .mask(LinearGradient(stops: [.init(color: .black, location: 0.75), .init(color: .clear, location: 1)],
                                         startPoint: .top, endPoint: .bottom))
                LinearGradient(stops: [.init(color: .black.opacity(0.25), location: 0),
                                       .init(color: .clear, location: 0.2),
                                       .init(color: floor.opacity(0.6), location: 0.55),
                                       .init(color: floor, location: 0.85)],
                               startPoint: .top, endPoint: .bottom)
            }
        }
    }
}

/// SoundCloud's slow pan: over the song the art zooms gently from whole to
/// at most `ArtDrift.maxZoom` and slides a little to one side, so the cover
/// stays recognisable the whole time (Canvas videos use the same limits). Driven by the song position, so it follows
/// the speed, stops on pause and jumps on a seek.
struct ArtDrift: ViewModifier {
    static let maxZoom = 1.12
    /// A share of the width; never more than the zoom leaves room for.
    static let maxShift: CGFloat = 0.05
    let progress: Double?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if let progress, !reduceMotion {
            let p = min(1, max(0, progress))
            GeometryReader { geo in
                content
                    .frame(width: geo.size.width, height: geo.size.height)
                    .scaleEffect(1 + (ArtDrift.maxZoom - 1) * p)
                    .offset(x: -geo.size.width * ArtDrift.maxShift * p)
            }
            .clipped()
        } else {
            content
        }
    }
}


/// One lyric line on the lane: where it starts and ends (song fractions).
struct LyricSpan: Equatable {
    let start: Double
    let end: Double
    let text: String

    /// Lines into spans: each lasts until the next starts, at most 8 s, and
    /// an empty line (an instrumental gap) leaves a gap.
    static func from(_ lines: [LyricLine], totalMs: Double) -> [LyricSpan] {
        guard totalMs > 0 else { return [] }
        let timed = lines.compactMap { line in line.ms.map { ($0, line.text.trimmingCharacters(in: .whitespaces)) } }
        return timed.enumerated().compactMap { i, line in
            guard !line.1.isEmpty else { return nil }
            let next = i + 1 < timed.count ? timed[i + 1].0 : totalMs
            let end = min(next, line.0 + 8000, totalMs)
            guard end > line.0 else { return nil }
            return LyricSpan(start: line.0 / totalMs, end: end / totalMs, text: line.1)
        }
    }
}

/// Lyrics as a lane just above the sliding waveform, in place of
/// SoundCloud's comments: one segment per line, as long as the line lasts,
/// gaps where nobody sings. The segment under the playhead lights up with
/// the waveform and its words show once above it.
struct LyricLane: View {
    let spans: [LyricSpan]
    let fraction: Double
    let accent: Color
    let width: CGFloat
    let long: CGFloat
    let shift: CGFloat
    @Environment(\.playerInk) private var ink

    var body: some View {
        let current = spans.last { $0.start <= fraction && fraction < $0.end }
        ZStack(alignment: .topLeading) {
            ForEach(Array(spans.enumerated()), id: \.offset) { _, span in
                let x0 = shift + long * span.start
                let x1 = shift + long * span.end - 2
                if x1 > 0 && x0 < width && x1 > x0 {
                    // Played part lit, the rest pale, split at the playhead.
                    let head = min(max(width / 2, x0), x1)
                    ZStack(alignment: .leading) {
                        Capsule().fill(ink.opacity(0.3))
                        Capsule().fill(accent).frame(width: head - x0)
                    }
                    .frame(width: x1 - x0, height: span == current ? 5 : 3)
                    .clipShape(Capsule())
                    .offset(x: x0, y: span == current ? 30 : 31)
                }
            }
            if let current {
                Text(current.text)
                    .font(.caption.weight(.bold)).lineLimit(1).minimumScaleFactor(0.8)
                    .foregroundStyle(ink)
                    .shadow(color: .black.opacity(ink == .white ? 0.6 : 0), radius: 3)
                    .frame(width: width - 32)
                    .offset(x: 16, y: 6)
                    .id(current.text + "\(current.start)")
                    .transition(.opacity)
                    .accessibilityIdentifier("lyricLaneLine")
            }
        }
        .frame(width: width, height: 38, alignment: .topLeading)
        .clipped()
        .animation(.easeOut(duration: 0.2), value: current)
    }
}
