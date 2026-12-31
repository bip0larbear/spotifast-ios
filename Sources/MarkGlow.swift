import SwiftUI

/// Light around the app's mark while it plays (`PlayButtonStyle.mark`): it
/// swells with the bass of what is really heard, and dims when it's paused.
struct MarkGlow: View {
    let colour: Color
    static let size: CGFloat = 300
    @EnvironmentObject private var model: AppModel
    @Environment(\.scenePhase) private var phase
    @AppStorage(VisualizerStyle.key) private var choice: String?
    @State private var pulse = Pulse()
    @State private var asleep = true

    /// How bright it is, quick up and slow down.
    final class Pulse {
        private(set) var level = 0.0
        private let meter = VisualizerMeter()
        func step(to now: Date, heard: ((_ levels: inout [Float], _ wave: inout [Float]) -> Void)?) -> Double {
            meter.step(to: now, heard: heard)
            level = Self.next(level, towards: Double(meter.levels.prefix(8).reduce(0, +)) / 8)
            return level
        }
        static func next(_ level: Double, towards target: Double) -> Double {
            level + (min(1, max(0, target)) - level) * (target > level ? 0.45 : 0.1)
        }
    }

    private var lit: Bool { model.playing && !model.loading }
    /// Another device's sound isn't here to follow: a steady light. So it is
    /// for who wants no visualizer.
    private var moves: Bool { lit && !model.mirroring && phase == .active && choice != VisualizerStyle.none.rawValue }

    private func level(at now: Date) -> Double {
        guard moves else { return pulse.step(to: now, heard: nil) }
        let speed: Double = model.speed
        if Demo.on || model.uri == AppModel.sampleUri {
            let at: Double = now.timeIntervalSince1970.truncatingRemainder(dividingBy: 1000) * speed
            return pulse.step(to: now) { VisualizerMeter.madeUp(at, &$0, &$1) }
        }
        return pulse.step(to: now) { HeardSound.read(speed: speed, now: now, &$0, &$1) }
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !moves && asleep)) { time in
            let now = level(at: time.date)
            RadialGradient(stops: [.init(color: colour.opacity(0.42), location: 0.25), .init(color: colour.opacity(0.14), location: 0.6), .init(color: colour.opacity(0), location: 1)],
                           center: .center, startRadius: 0, endRadius: Self.size / 2)
                .opacity(0.55 + 0.45 * now).scaleEffect(0.82 + 0.18 * now)
        }
        .frame(width: Self.size, height: Self.size)
        .opacity(lit ? 1 : 0.25)
        .animation(.easeInOut(duration: 0.6), value: lit)
        .allowsHitTesting(false).accessibilityHidden(true)
        .task(id: moves) {
            guard moves else {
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
