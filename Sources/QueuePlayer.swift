import SwiftUI

/// The song's position and back, play, next at the foot of the queue: change
/// the song without closing the list. In every theme.
struct QueuePlayer: View {
    @Environment(\.theme) private var theme
    @Environment(\.verticalSizeClass) private var tall
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            ScrubBar(clock: model.clock)
                .environment(\.theme, theme.with {
                    // The tall and the round ones are made for the player's page.
                    $0.waveScroll = false; $0.waveBubbles = false
                    if $0.seekBar == .mirror { $0.seekBar = .wave } else if $0.seekBar == .arc { $0.seekBar = .line }
                })
            HStack {
                Button { model.previous() } label: { Image(systemName: "backward.fill").hitTarget(56) }
                    .accessibilityLabel("Previous").accessibilityIdentifier("queuePrevious")
                Spacer()
                Button { model.togglePause() } label: {
                    Group {
                        if model.loading { ProgressView().tint(theme.text).scaleEffect(1.2) }
                        else { Image(systemName: model.audible ? "pause.fill" : "play.fill").font(.system(size: 32)) }
                    }
                    .frame(width: 64, height: 52).contentShape(Rectangle())
                }
                .accessibilityLabel(model.audible ? "Pause" : "Play").accessibilityIdentifier("queuePlay")
                Spacer()
                Button { model.next() } label: { Image(systemName: "forward.fill").hitTarget(56) }
                    .disabled(!model.canNext).opacity(model.canNext ? 1 : 0.4)
                    .accessibilityLabel("Next").accessibilityIdentifier("queueNext")
            }
            .font(.title2)
            .buttonStyle(CleanTapStyle(pressedOpacity: 1))
            .padding(.horizontal, 28)
        }
        .foregroundStyle(theme.text)
        .environment(\.playerInk, theme.text)
        .padding(.horizontal, 24)
        .padding(.top, 4)
        // A phone on its side has no room to spare: the list keeps it.
        .frame(height: tall == .compact ? 0 : nil).clipped()
        .accessibilityHidden(tall == .compact)
    }
}
