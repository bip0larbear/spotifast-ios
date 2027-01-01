import SwiftUI

/// Karaoke ("sing" in the code): the voice in the song turned down, as far as you like, so you can
/// sing it yourself. It's done as the song plays, on the phone
/// (`SongCut`, or `VoiceCut` until that is ready; `AudioOut.cutVoice`); nothing about the song is kept.
@MainActor final class Sing: ObservableObject {
    static let shared = Sing()
    /// Not on a phone whose iOS can't turn a voice down. The demo shows it anyway.
    static let possible = Demo.on || VoiceCut.ready || SongCut.file != nil

    @Published private(set) var on = false
    /// How much of the voice is left: 1 is the song as it is, 0 as little as can be.
    @Published private(set) var level = min(1, max(0, UserDefaults.standard.double(forKey: "singLevel")))
    weak var audio: AudioOut?
    /// The last start or stop, until it's done.
    private(set) var started: Task<Void, Never>?

    func turn(_ on: Bool) {
        guard on != self.on, Self.possible else { return }
        self.on = on
        // Slid all the way up last time, turning it on would do nothing: as low as you last had it.
        if on, level >= Self.full { level = lowered }
        Haptics.tick()
        apply()
    }

    func set(_ level: Double) {
        let next = min(1, max(0, level))
        guard next != self.level else { return }
        if next == 0 || next == 1 { Haptics.tick() }
        self.level = next
        audio?.voiceLevel = next
    }

    /// So near the top that the singer is simply back.
    static let full = 0.95
    /// Where the slider last stood with the singer turned down.
    private lazy var lowered = level >= Self.full ? 0 : level

    /// The finger let go. All the way up there's nothing left to turn down, so
    /// Karaoke is off; the next time it starts where you had it before.
    func keep() {
        guard on else { return }
        if level >= Self.full { set(1); turn(false) } else { lowered = level; UserDefaults.standard.set(level, forKey: "singLevel") }
    }

    private func apply() {
        guard let audio else {
            on = false
            DayLog.note("Karaoke", "didn't start: no sound to change")
            return
        }
        audio.voiceLevel = level
        let since = Date(), on = on
        started = Task {
            let done = await audio.cutVoice(on)
            guard on == self.on else { return }
            // The demo only makes believe where iOS has no such thing at all:
            // anywhere else its tests must see that it didn't start.
            if !done, on, !Demo.on || VoiceCut.ready {
                self.on = false
                AppModel.current?.say("Karaoke couldn’t start", icon: "exclamationmark.circle")
            }
            DayLog.note("Karaoke", on ? (done ? String(format: "on after %.0f ms, sound %.0f ms later", Date().timeIntervalSince(since) * 1000, audio.voiceDelay * 1000) : "didn't start: \(audio.voiceWhy)") : "off")
        }
    }
}

/// The word between the song's times while a voice is turned down, so it's
/// never a mystery where the singer went. A tap opens the bubble it is turned
/// off in: as a bare word it let the tap through to the timeline under it.
struct SingWord: View {
    @ObservedObject private var sing = Sing.shared
    /// A small tag of this color, beside the speed's; else only the word.
    var tag: Color?
    @State private var open = false
    @State private var page = false
    var body: some View {
        // Turned off in its bubble, it stays until that closes.
        if sing.on || open {
            SpeedOpener(open: $open, id: "singWord", label: "Karaoke", more: { page = true }) {
                Text("Karaoke").fixedSize()
                    .padding(.horizontal, tag == nil ? 0 : 9).padding(.vertical, tag == nil ? 0 : 2)
                    .background((tag ?? .clear).opacity(0.16), in: Capsule())
                    // A finger's worth, in the room the word has.
                    .padding(.horizontal, 8).padding(.vertical, 10).contentShape(Rectangle())
            }
            .padding(.horizontal, -8).padding(.vertical, -10)
            .sheet(isPresented: $page) { SpeedSheet().cleanTaps().sheetOnItsSide() }
        }
    }
}

/// The microphone in the corner of the lyrics. A tap turns Sing on and off;
/// on, it's a small upright slider for the voice that grows under the finger.
struct SingButton: View {
    /// The words' colour: dark on a light page, where white couldn't be seen.
    var ink: Color = .white
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var sing = Sing.shared
    @State private var held = false
    @State private var from: Double?
    @State private var moved = false
    @GestureState private var touching = false

    var body: some View {
        // Another device plays the song: its sound isn't here to change.
        if Sing.possible, !model.mirroring { button }
    }

    private var button: some View {
        let big = held && sing.on
        let width: CGFloat = big ? 72 : 38, height: CGFloat = sing.on ? (big ? 152 : 78) : 38
        return ZStack(alignment: .bottom) {
            Rectangle().fill(ink.opacity(big ? 0.34 : ink == .white ? 0.2 : 0.12))
            // Never lower than the microphone, which stands on it.
            Rectangle().fill(ink.opacity(big ? 1 : 0.78)).frame(height: sing.on ? width + (height - width) * sing.level : 0)
            SingMic(twinkles: sing.on && model.audible)
                .foregroundStyle(sing.on ? (ink == .white ? Color.black.opacity(0.75) : .white) : ink.opacity(0.9))
                .frame(width: width, height: width)
        }
        .frame(width: width, height: height)
        .clipShape(Capsule())
        .shadow(color: .black.opacity(big ? 0.25 : 0), radius: 12, y: 4)
        .padding(6)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .updating($touching) { _, on, _ in on = true }
            .onChanged { touch in
                // Off, it's only a button: a swipe that starts on it is the page's.
                if from == nil { from = sing.level; moved = false; ControlDrag.active = sing.on; withAnimation(.spring(duration: 0.3, bounce: 0.25)) { held = true } }
                if abs(touch.translation.height) > (sing.on ? 6 : 10) || !sing.on && abs(touch.translation.width) > 10 { moved = true }
                guard sing.on, let from else { return }
                if moved { sing.set(from - touch.translation.height / 90) }
            }
            .onEnded { _ in
                if !moved { withAnimation(.spring(duration: 0.3, bounce: 0.2)) { sing.turn(!sing.on) } }
                from = nil
                ControlDrag.active = false
                withAnimation(.spring(duration: 0.35, bounce: 0.15)) { sing.keep(); held = false }
            })
        // Also when iOS took the touch over: it stayed big, and the page held.
        .onChange(of: touching) { _, on in
            guard !on, from != nil else { return }
            from = nil
            ControlDrag.active = false
            withAnimation(.spring(duration: 0.35, bounce: 0.15)) { sing.keep(); held = false }
        }
        .accessibilityElement()
        .accessibilityLabel("Karaoke")
        .accessibilityValue(sing.on ? "On, voice at \(Int((sing.level * 100).rounded()))%" : "Off")
        .accessibilityHint("Turns the singer down")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { sing.turn(!sing.on) }
        .accessibilityAdjustableAction { way in
            guard sing.on else { return }
            sing.set(sing.level + (way == .increment ? 0.1 : -0.1)); sing.keep()
        }
        .accessibilityIdentifier("singButton")
    }
}

/// A microphone with three small stars that come and go.
private struct SingMic: View {
    let twinkles: Bool
    private static let stars: [(x: CGFloat, y: CGFloat, size: CGFloat)] = [(0.27, 0.36, 0.17), (0.72, 0.6, 0.15), (0.55, 0.77, 0.11)]

    var body: some View {
        GeometryReader { geo in
            let side = geo.size.width
            Image(systemName: "music.mic").resizable().scaledToFit().frame(width: side * 0.44, height: side * 0.44)
                .position(x: side * 0.52, y: side * 0.48)
            TimelineView(.animation(minimumInterval: 1 / 15, paused: !twinkles)) { time in
                let t = time.date.timeIntervalSinceReferenceDate
                ForEach(0..<Self.stars.count, id: \.self) { i in
                    let star = Self.stars[i], glow = twinkles ? 0.55 + 0.45 * sin(t * 2.6 + Double(i) * 2.1) : 1
                    FourPoints().frame(width: side * star.size, height: side * star.size)
                        .scaleEffect(0.6 + 0.4 * glow).opacity(0.25 + 0.75 * glow)
                        .position(x: side * star.x, y: side * star.y)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

private struct FourPoints: Shape {
    func path(in rect: CGRect) -> Path {
        let middle = CGPoint(x: rect.midX, y: rect.midY)
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        for point in [CGPoint(x: rect.maxX, y: rect.midY), CGPoint(x: rect.midX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.midY), CGPoint(x: rect.midX, y: rect.minY)] {
            path.addQuadCurve(to: point, control: middle)
        }
        return path
    }
}
