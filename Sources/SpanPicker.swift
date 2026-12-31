import SwiftUI

enum SpanEnd { case from, to }

/// Picks a stretch of the song: two handles on its waveform with the song
/// playing across it, a second at a time, or by tapping the words. For
/// "Repeat a part" and "Start and end".
struct SpanPicker<Foot: View>: View {
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var type
    /// A phone on its side: the parts stand beside each other, and scroll away.
    @Environment(\.verticalSizeClass) private var tall
    private var low: Bool { tall == .compact }
    @EnvironmentObject private var model: AppModel
    @ObservedObject var clock: PlaybackClock
    @ObservedObject private var lyrics = LyricsStore.shared
    let from: Double
    let to: Double
    /// Starts the identifiers: "part" or "trim".
    let id: String
    /// What moves: shown close up when it is a small piece of the song.
    var close = false
    /// Both ends as they are kept after a change: the other may have moved too.
    let ends: () -> (from: Double, to: Double)
    let set: (SpanEnd, Double) -> Void
    @ViewBuilder let foot: () -> Foot

    /// The end that the words and "now" set.
    @State private var active = SpanEnd.from
    /// While a handle is under the finger; the song only hears of the end of it.
    @State private var held: (end: SpanEnd, ms: Double)?
    @State private var listen: Task<Void, Never>?

    private var total: Double { max(1, model.durationMs) }
    private var start: Double { held?.end == .from ? min(held!.ms, to - 1000) : from }
    private var stop: Double { held?.end == .to ? max(held!.ms, from + 1000) : to }

    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                // Large words need the whole screen: nothing stays put then.
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: type.isAccessibilitySize || low ? [] : [.sectionHeaders]) {
                    Section { words; foot().padding(20) } header: { controls }
                }
            }
            .task(id: model.uri) {
                await lyrics.load(model: model)
                guard !low, let line = LyricPick.line(at: from, in: lyrics.lines) else { return }
                reader.scrollTo("line-\(line)", anchor: UnitPoint(x: 0.5, y: 0.8))
            }
        }
        .background(Color.sheetDark)
        .onDisappear { listen?.cancel() }
    }

    private var controls: some View {
        let layout = low ? AnyLayout(HStackLayout(alignment: .center, spacing: 20)) : AnyLayout(VStackLayout(spacing: 14))
        return layout {
            SpanWave(clock: clock, bars: model.waveform, total: total, from: start, to: stop, close: close, settled: held == nil, id: id) { end, ms, done in
                active = end
                if done { held = nil; move(end, ms) } else { held = (end, ms) }
            } seek: { model.seek(toMs: $0) }
            VStack(spacing: 14) {
                HStack(spacing: 10) {
                    card("Starts at", .from, start, id: id + "From")
                    card("Ends at", .to, stop, id: id + "To")
                }
                HStack(spacing: 10) {
                    Button { model.togglePause() } label: {
                        Image(systemName: model.audible ? "pause.fill" : "play.fill").font(.title3).frame(width: 52, height: 44)
                            .background(theme.text.opacity(0.14), in: Capsule())
                    }
                    .accessibilityLabel(model.audible ? "Pause" : "Play").accessibilityIdentifier("spanPlay")
                    Button { move(active, clock.ms, listening: false) } label: {
                        Text("\(active == .from ? "Start" : "End") here, at \(Int(clock.ms).clock)").font(.subheadline.weight(.semibold)).monospacedDigit()
                            .lineLimit(1).minimumScaleFactor(0.7)
                            .frame(maxWidth: .infinity, minHeight: 44).background(theme.text.opacity(0.14), in: Capsule())
                    }
                    .accessibilityIdentifier("spanNow")
                }
                .buttonStyle(CleanTapStyle(pressedOpacity: 1))
            }
        }
        .foregroundStyle(theme.text)
        .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 14)
        .background(Color.sheetDark)
    }

    /// One end: a tap picks it for the words below, − and + move it a second.
    private func card(_ title: String, _ end: SpanEnd, _ ms: Double, id: String) -> some View {
        let on = active == end
        return VStack(spacing: 6) {
            VStack(spacing: 0) {
                Button { Haptics.tick(); active = end } label: {
                    Text(title).font(.footnote.weight(.semibold)).foregroundStyle(on ? theme.text : theme.dim).frame(maxWidth: .infinity)
                }
                .accessibilityAddTraits(on ? .isSelected : [])
                Text(Int(ms).clock).font(.title2.weight(.bold)).monospacedDigit().accessibilityIdentifier(id)
            }
            .frame(maxWidth: .infinity).contentShape(Rectangle())
            .onTapGesture { Haptics.tick(); active = end }
            HStack(spacing: 8) {
                nudge("minus", "\(title), one second earlier") { move(end, ms - 1000) }
                nudge("plus", "\(title), one second later") { move(end, ms + 1000) }
            }
        }
        .buttonStyle(CleanTapStyle(pressedOpacity: 1))
        .padding(10)
        .background(theme.text.opacity(on ? 0.14 : 0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(on ? theme.switchOn : .clear, lineWidth: 2) }
    }

    private func nudge(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.body.weight(.bold)).frame(maxWidth: .infinity, minHeight: 44)
                .background(theme.text.opacity(0.12), in: Capsule())
        }
        .accessibilityLabel(label)
    }

    @ViewBuilder private var words: some View {
        if lyrics.loading {
            note("Looking for lyrics…")
        } else if lyrics.isFor(model.uri), lyrics.synced, !lyrics.lines.isEmpty {
            note(active == .from ? "Tap the line it starts with." : "Tap the line it ends with.")
            let now = lyrics.current(at: clock.ms)
            ForEach(lyrics.lines.filter { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }) { line in
                let ms = line.ms ?? 0, inside = ms >= start - 1 && ms < stop - 1
                Button { pick(line) } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(Int(ms).clock).font(.footnote).monospacedDigit().foregroundStyle(theme.dim).frame(minWidth: 38, alignment: .leading)
                        Text(line.text).font(.body.weight(line.id == now ? .bold : .medium)).multilineTextAlignment(.leading)
                            .foregroundStyle(theme.text.opacity(inside ? 1 : 0.5))
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 20).padding(.vertical, 6).frame(maxWidth: .infinity, minHeight: 44)
                    .background(inside ? theme.switchOn.opacity(0.2) : .clear)
                    .contentShape(Rectangle())
                }
                .buttonStyle(CleanTapStyle(pressedOpacity: 1))
                .accessibilityAddTraits(inside ? .isSelected : [])
                .accessibilityIdentifier("spanLine-\(line.id)")
                .id("line-\(line.id)")
            }
        } else if lyrics.isFor(model.uri) {
            note(lyrics.lines.isEmpty ? "No lyrics for this song. Drag the ends on the waveform." : "These lyrics have no times to pick by. Drag the ends on the waveform.")
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.subheadline).foregroundStyle(theme.dim).padding(.horizontal, 20).padding(.vertical, 8)
            .accessibilityIdentifier("spanNote")
    }

    /// The first tap is where it starts, the next where it ends.
    private func pick(_ line: LyricLine) {
        guard let ms = line.ms else { return }
        if active == .from { move(.from, ms); active = .to }
        else { move(.to, LyricPick.end(of: line.id, in: lyrics.lines, total: total)) }
    }

    /// Then plays that spot, so you hear what you picked. Not a song's own
    /// new end: there the next song would take over.
    private func move(_ end: SpanEnd, _ ms: Double, listening: Bool = true) {
        set(end, ms)
        listen?.cancel()
        guard listening, model.playing, close || end == .from else { return }
        listen = Task {
            try? await Task.sleep(for: .seconds(0.5))
            guard !Task.isCancelled else { return }
            let now = ends()
            model.seek(toMs: end == .from ? now.from : max(now.from, now.to - 3000))
        }
    }
}

/// Where a line of the lyrics starts and ends.
enum LyricPick {
    /// The line being sung then.
    static func line(at ms: Double, in lines: [LyricLine]) -> Int? {
        lines.last { ($0.ms ?? .infinity) <= ms + 1 }?.id ?? lines.first { $0.ms != nil }?.id
    }
    /// The next line's start, an empty one (nobody sings) too; the song's end for the last.
    static func end(of id: Int, in lines: [LyricLine], total: Double) -> Double {
        guard let at = lines.firstIndex(where: { $0.id == id }) else { return total }
        return lines[(at + 1)...].lazy.compactMap(\.ms).first ?? total
    }
}

/// The waveform with a handle at each end. A tap plays from there.
struct SpanWave: View {
    @Environment(\.theme) private var theme
    @ObservedObject var clock: PlaybackClock
    let bars: [UInt8]?
    let total: Double
    let from: Double
    let to: Double
    let close: Bool
    /// No finger on a handle: the close-up may move along.
    let settled: Bool
    let id: String
    let moved: (_ end: SpanEnd, _ ms: Double, _ done: Bool) -> Void
    let seek: (Double) -> Void
    @State private var window: ClosedRange<Double>?
    @State private var grabbed: Double?
    @GestureState private var touching = false

    /// What of the song is shown: all of it, or for a small part a minute or
    /// more round it, never past the song.
    static func window(from: Double, to: Double, total: Double, close: Bool) -> ClosedRange<Double> {
        let long = max(60_000, (to - from) * 2.5)
        guard close, long < total else { return 0...max(1, total) }
        let low = min(max(0, (from + to) / 2 - long / 2), total - long)
        return low...(low + long)
    }

    private static let count = 60
    var body: some View {
        let shown = window ?? Self.window(from: from, to: to, total: total, close: close)
        let long = shown.upperBound - shown.lowerBound
        VStack(spacing: 6) {
            GeometryReader { geo in
                let width = geo.size.width
                let x = { (ms: Double) in width * CGFloat(min(1, max(0, (ms - shown.lowerBound) / long))) }
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 8).fill(theme.switchOn.opacity(0.16))
                        .frame(width: max(0, x(to) - x(from))).offset(x: x(from))
                    Canvas { context, size in
                        let step = size.width / CGFloat(Self.count)
                        for i in 0..<Self.count {
                            let ms = shown.lowerBound + (Double(i) + 0.5) / Double(Self.count) * long
                            let high = max(3, (size.height - 16) * Self.height(at: ms / total, bars: bars))
                            let bar = CGRect(x: CGFloat(i) * step + 1, y: (size.height - high) / 2, width: max(1, step - 2), height: high)
                            context.fill(Path(roundedRect: bar, cornerRadius: 1.5), with: .color(ms >= from && ms <= to ? theme.switchOn : theme.text.opacity(0.3)))
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { point in seek(shown.lowerBound + Double(point.x / max(1, width)) * long) }
                    .accessibilityHidden(true)
                    if shown.contains(clock.ms) {
                        Capsule().fill(theme.text).frame(width: 2).offset(x: x(clock.ms) - 1).allowsHitTesting(false).accessibilityHidden(true)
                    }
                    handle(.from, at: from, x: x(from), width: width, long: long)
                    handle(.to, at: to, x: x(to), width: width, long: long)
                }
            }
            .frame(height: 84)
            // Handles stand outside what they hold.
            .padding(.horizontal, 14)
            if close, long < total {
                // Where in the whole song this is.
                GeometryReader { geo in
                    Capsule().fill(theme.text.opacity(0.15))
                    Capsule().fill(theme.text.opacity(0.35)).frame(width: geo.size.width * long / total).offset(x: geo.size.width * shown.lowerBound / total)
                    Capsule().fill(theme.switchOn).frame(width: max(4, geo.size.width * (to - from) / total)).offset(x: geo.size.width * from / total)
                }
                .frame(height: 4).padding(.horizontal, 14).accessibilityHidden(true)
            }
        }
        .onChange(of: [from, to, total, settled ? 1 : 0], initial: true) { _, _ in
            guard settled else { return }
            withAnimation(.easeInOut(duration: 0.3)) { window = Self.window(from: from, to: to, total: total, close: close) }
        }
    }

    /// 0 to 1, between the measured bars so a close-up has no steps.
    static func height(at place: Double, bars: [UInt8]?) -> CGFloat {
        guard let bars, bars.count > 1 else { return 0.25 }
        let at = min(max(0, place), 1) * Double(bars.count - 1), low = min(bars.count - 2, Int(at))
        let share = at - Double(low)
        return CGFloat(Double(bars[low]) * (1 - share) + Double(bars[low + 1]) * share) / 255
    }

    /// A bar with a grip. Its room for a finger lies outside the part, so the
    /// two never cover each other.
    private func handle(_ end: SpanEnd, at ms: Double, x: CGFloat, width: CGFloat, long: Double) -> some View {
        let first = end == .from
        return UnevenRoundedRectangle(topLeadingRadius: first ? 8 : 0, bottomLeadingRadius: first ? 8 : 0, bottomTrailingRadius: first ? 0 : 8, topTrailingRadius: first ? 0 : 8)
            .fill(theme.switchOn)
            .frame(width: 14, height: 84)
            .overlay { Capsule().fill(theme.switchOn.ink(preferring: .black)).frame(width: 3, height: 24) }
            .frame(width: 44, height: 84, alignment: first ? .trailing : .leading)
            .contentShape(Rectangle())
            .offset(x: first ? x - 44 : x)
            // Also when iOS took the touch over: the next drag began from the old place.
            .onChange(of: touching) { _, on in if !on { grabbed = nil } }
            .highPriorityGesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .updating($touching) { _, on, _ in on = true }
                .onChanged { value in
                    let was = grabbed ?? ms
                    if grabbed == nil { grabbed = ms; Haptics.tick() }
                    moved(end, place(was, value, width, long), false)
                }
                .onEnded { value in
                    moved(end, place(grabbed ?? ms, value, width, long), true)
                    grabbed = nil
                })
            .accessibilityElement()
            .accessibilityLabel(first ? "Start" : "End").accessibilityValue(Int(ms).clock)
            .accessibilityAdjustableAction { moved(end, ms + ($0 == .increment ? 1000 : -1000), true) }
            .accessibilityIdentifier(id + (first ? "HandleFrom" : "HandleTo"))
    }

    private func place(_ was: Double, _ value: DragGesture.Value, _ width: CGFloat, _ long: Double) -> Double {
        min(total, max(0, was + Double(value.translation.width / max(1, width)) * long))
    }
}
