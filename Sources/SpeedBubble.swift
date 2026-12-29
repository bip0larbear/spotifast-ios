import SwiftUI

/// The speed's number, wherever it stands: a tap opens a small bubble on it,
/// not a page. Everything else about the sound is behind its "More".
struct SpeedOpener<Face: View>: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @Binding var open: Bool
    /// The small player's is on the page under Now Playing.
    var id = "speedButton"
    /// Opens the whole page (`SpeedSheet`).
    let more: () -> Void
    @ViewBuilder let face: () -> Face

    var body: some View {
        Button { Haptics.tick(); open = true } label: {
            // Lit while its bubble is open: it says the speed being picked.
            face().shadow(color: .white.opacity(open ? 0.55 : 0), radius: 8).animation(.easeInOut(duration: 0.2), value: open)
        }
        .buttonStyle(CleanTapStyle(pressedOpacity: 1))
        .accessibilityLabel("Speed \(SpeedChoice.text(model.speed))×").accessibilityIdentifier(id)
        .popover(isPresented: $open, arrowEdge: .top) {
            SpeedBubble {
                open = false
                // iOS opens nothing new while this is still closing.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: more)
            }
            .environment(\.theme, theme.onDark)
            .presentationCompactAdaptation(.popover)
            .preferredColorScheme(.dark)
        }
    }
}

enum SpeedChoice {
    static let least = 0.25, most = 2.0, step = 0.05
    /// Between two lines of the dial.
    static let gap: CGFloat = 8

    /// A song sounds different at every step; talk is only sped up.
    static func usual(talk: Bool) -> [Double] { talk ? [0.8, 1, 1.25, 1.5, 1.75, 2] : [0.8, 0.9, 1, 1.1, 1.25, 1.5] }

    /// 1, 1.1, 1.25.
    static func text(_ speed: Double) -> String {
        String(format: "%.2f", speed).replacingOccurrences(of: #"\.?0+$"#, with: "", options: .regularExpression)
    }

    /// Where the dial stands after a drag: to the left is faster, as the lines go by.
    static func dragged(from speed: Double, by width: CGFloat) -> Double {
        min(most, max(least, speed - Double(width / gap) * step))
    }
    static func nearest(_ speed: Double) -> Double { min(most, max(least, (speed / step).rounded() * step)) }
}

/// Reverb and the rest, the usual speeds, and on a swipe a dial with all of them.
struct SpeedBubble: View {
    @EnvironmentObject private var model: AppModel
    let more: () -> Void
    @State private var dial = false
    /// The dial between two lines, under the finger.
    @State private var held: Double?
    @State private var from: Double?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Button { Haptics.tick(); model.setReverb(!model.reverb) } label: {
                    Label("Reverb", systemImage: model.reverb ? "checkmark" : "wand.and.stars").contentTransition(.symbolEffect(.replace))
                        .frame(maxWidth: .infinity).frame(height: 48).contentShape(Rectangle())
                }
                .fontWeight(model.reverb ? .semibold : .regular)
                .accessibilityAddTraits(model.reverb ? .isSelected : []).accessibilityIdentifier("speedReverb")
                Rectangle().fill(.white.opacity(0.18)).frame(width: 0.5, height: 22)
                Button { more() } label: {
                    Label("More", systemImage: "slider.horizontal.3").frame(maxWidth: .infinity).frame(height: 48).contentShape(Rectangle())
                }
                .accessibilityHint("Your speeds, the equalizer, repeating a part").accessibilityIdentifier("speedMore")
            }
            .font(.subheadline)
            Rectangle().fill(.white.opacity(0.18)).frame(height: 0.5).padding(.horizontal, 24)
            ZStack {
                chips.opacity(dial ? 0 : 1).allowsHitTesting(!dial).accessibilityHidden(dial)
                if dial { wheel.transition(.opacity) }
            }
            .frame(height: 62)
            .contentShape(Rectangle())
            .highPriorityGesture(turn)
            Text(dial ? "Adjust playback speed" : "Swipe for more speeds").font(.footnote).foregroundStyle(.white.opacity(0.75))
                .contentTransition(.opacity)
                .frame(height: 34, alignment: .top)
        }
        .buttonStyle(CleanTapStyle(pressedOpacity: 0.6))
        .foregroundStyle(.white)
        .frame(width: 284)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .sensoryFeedback(.selection, trigger: model.speed)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("speedBubble")
    }

    private var chips: some View {
        HStack(spacing: 0) {
            ForEach(SpeedChoice.usual(talk: model.uri.contains(":episode:")), id: \.self) { speed in
                let on = abs(model.speed - speed) < 0.001, name = SpeedChoice.text(speed)
                Button { withAnimation(.spring(duration: 0.3, bounce: 0.3)) { model.setSpeed(speed) } } label: {
                    Text(on ? name + "×" : name).font(.system(size: name.count > 3 ? 12 : 13, weight: .medium)).monospacedDigit()
                        .foregroundStyle(on ? .black.opacity(0.7) : .white)
                        .frame(width: on ? 40 : 32, height: on ? 40 : 32)
                        .background(.white.opacity(on ? 0.75 : 0.14), in: Circle())
                        .frame(maxWidth: .infinity).frame(height: 48).contentShape(Rectangle())
                }
                .accessibilityLabel(name + "×").accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("speed-\(name)")
            }
        }
        .padding(.horizontal, 12)
    }

    private var wheel: some View {
        HStack(spacing: 4) {
            end("tortoise.fill", -SpeedChoice.step, "Slower")
            DialLines(speed: held ?? model.speed)
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.3), .init(color: .black, location: 0.7), .init(color: .clear, location: 1)],
                                     startPoint: .leading, endPoint: .trailing))
                .frame(height: 30)
                .accessibilityElement()
                .accessibilityLabel("Playback speed").accessibilityValue(SpeedChoice.text(model.speed) + "×")
                .accessibilityAdjustableAction { way in step(way == .increment ? SpeedChoice.step : -SpeedChoice.step) }
                .accessibilityIdentifier("speedDial")
            end("hare.fill", SpeedChoice.step, "Faster")
        }
        .padding(.horizontal, 10)
    }

    /// One line on at a tap.
    private func end(_ symbol: String, _ by: Double, _ name: String) -> some View {
        Button { step(by) } label: { Image(systemName: symbol).font(.footnote).frame(width: 44, height: 48).contentShape(Rectangle()) }
            .accessibilityLabel(name)
    }

    private func step(_ by: Double) { withAnimation(.snappy(duration: 0.2)) { model.setSpeed(SpeedChoice.nearest(model.speed + by)) } }

    private var turn: some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { touch in
                if from == nil {
                    from = model.speed
                    if !dial { withAnimation(.easeInOut(duration: 0.25)) { dial = true } }
                }
                let at = SpeedChoice.dragged(from: from ?? model.speed, by: touch.translation.width)
                held = at
                let line = SpeedChoice.nearest(at)
                if abs(line - model.speed) > 0.001 { model.setSpeed(line) }
            }
            .onEnded { _ in
                from = nil
                // Settles on the line.
                withAnimation(.snappy(duration: 0.2)) { held = nil }
            }
    }
}

/// The lines going by, the one picked bright in the middle.
private struct DialLines: View, Animatable {
    var speed: Double
    var animatableData: Double { get { speed } set { speed = newValue } }

    var body: some View {
        Canvas { context, size in
            let middle = size.width / 2, picked = Int((SpeedChoice.nearest(speed) / SpeedChoice.step).rounded())
            let first = Int((SpeedChoice.least / SpeedChoice.step).rounded()), last = Int((SpeedChoice.most / SpeedChoice.step).rounded())
            for line in first...last {
                let x = middle + (CGFloat(line) - CGFloat(speed / SpeedChoice.step)) * SpeedChoice.gap
                guard x > -2, x < size.width + 2 else { continue }
                let on = line == picked, high = size.height * (on ? 1 : 0.72)
                context.fill(Path(roundedRect: CGRect(x: x - (on ? 1 : 0.6), y: (size.height - high) / 2, width: on ? 2 : 1.2, height: high), cornerRadius: 1),
                             with: .color(.white.opacity(on ? 1 : 0.45)))
            }
        }
    }
}
