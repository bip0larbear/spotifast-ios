import SwiftUI

/// The usual speeds, one tap each, over the slider. Reverb stays as it is.
struct SpeedPicks: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    static let speeds: [Double] = [0.75, 0.85, 1, 1.15, 1.25, 1.5]

    static func name(_ speed: Double) -> String {
        String(format: "%.2f", speed).replacingOccurrences(of: #"\.?0+$"#, with: "", options: .regularExpression)
    }

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Self.speeds, id: \.self) { speed in
                let on = abs(model.speed - speed) < 0.001
                Button { Haptics.tick(); model.setSpeed(speed) } label: {
                    Text(Self.name(speed) + (speed == 1 ? "×" : "")).font(.subheadline.weight(.semibold)).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .foregroundStyle(on ? Color.black : .white)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(on ? Color.white : Color.white.opacity(0.12), in: Capsule())
                        .contentShape(Capsule())
                }
                // Of its own, or a list row fires all of them.
                .buttonStyle(CleanTapStyle())
                .accessibilityLabel("\(Self.name(speed)) times speed")
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier("pick-\(Self.name(speed))")
            }
        }
    }
}

/// How long the song still takes at this speed, and the time it ends.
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
