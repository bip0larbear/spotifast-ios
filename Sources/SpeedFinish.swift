import SwiftUI

/// How long a podcast still takes at this speed, and the time it ends.
struct SpeedFinish: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    /// Where the song stops, if not at its own end.
    let clock: PlaybackClock

    /// Real milliseconds from here to the end.
    static func left(from ms: Double, to end: Double, speed: Double) -> Double { max(0, end - ms) / max(0.25, speed) }

    var body: some View {
        // A part that goes round has no end.
        if !model.title.isEmpty, model.durationMs > 0, model.part?.uri != model.uri {
            TimelineView(.periodic(from: .now, by: 1)) { now in
                let left = Self.left(from: clock.ms, to: model.trim?.to ?? model.durationMs, speed: model.speed)
                let ends = now.date.addingTimeInterval(left / 1000).formatted(date: .omitted, time: .shortened)
                Text("\(Int(left).clock) left · ends at \(ends)")
                    .font(.footnote).foregroundStyle(theme.dim).monospacedDigit()
                    .accessibilityIdentifier("speedFinish")
            }
        }
    }
}
