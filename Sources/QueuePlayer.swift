import SwiftUI

/// The song's position and back, play, next at the foot of the queue: change
/// the song without closing the list. In every theme.
struct QueuePlayer: View {
    @Environment(\.theme) private var theme
    @Environment(\.verticalSizeClass) private var tall
    @EnvironmentObject private var model: AppModel
    /// The queue inside Now Playing has more room, and bigger buttons.
    var large = false

    var body: some View {
        VStack(spacing: large ? 8 : 0) {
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
                        else { Image(systemName: model.audible ? "pause.fill" : "play.fill").font(.system(size: large ? 44 : 32)) }
                    }
                    .frame(width: 64, height: large ? 64 : 52).contentShape(Rectangle())
                }
                .accessibilityLabel(model.audible ? "Pause" : "Play").accessibilityIdentifier("queuePlay")
                Spacer()
                Button { model.next() } label: { Image(systemName: "forward.fill").hitTarget(56) }
                    .disabled(!model.canNext).opacity(model.canNext ? 1 : 0.4)
                    .accessibilityLabel("Next").accessibilityIdentifier("queueNext")
            }
            .font(large ? .largeTitle : .title2)
            .buttonStyle(CleanTapStyle(pressedOpacity: 1))
            .padding(.horizontal, 28)
        }
        .foregroundStyle(theme.text)
        .environment(\.playerInk, theme.text)
        .padding(.horizontal, 24)
        .padding(.top, large ? 8 : 4)
        // A phone on its side has no room to spare: the list keeps it.
        .frame(height: tall == .compact ? 0 : nil).clipped()
        .accessibilityHidden(tall == .compact)
    }
}

/// The queue as part of Now Playing, for themes that ask for it: the song as a
/// row at the top, the list on the cover's own colours, and the player's
/// buttons staying where they were.
struct QueueInside: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @Binding var shown: Bool
    @Binding var showLyrics: Bool
    @Binding var showDevices: Bool
    @State private var pull: CGFloat = 0

    static func fits(_ theme: Theme) -> Bool { theme.queueInside }

    var body: some View {
        VStack(spacing: 0) {
            Capsule().fill(theme.text.opacity(0.35)).frame(width: 40, height: 5)
                .frame(maxWidth: .infinity).frame(height: 32).contentShape(Rectangle())
                .onTapGesture { close() }
                .highPriorityGesture(DragGesture(minimumDistance: 6, coordinateSpace: .global)
                    .onChanged { pull = max(0, $0.translation.height) }
                    .onEnded { value in
                        if value.translation.height > 90 || value.predictedEndTranslation.height > 220 { close() }
                        else { withAnimation(.spring(duration: 0.3)) { pull = 0 } }
                    })
                .accessibilityElement().accessibilityAddTraits(.isButton)
                .accessibilityLabel("Close the queue").accessibilityIdentifier("closeQueue")
                .accessibilityAction { close() }
            QueueView(close: close)
            QueuePlayer(large: true)
            if theme.volumeBar, !model.mirroring { SystemVolume().padding(.horizontal, 28).padding(.top, 6) }
            bottomRow
        }
        .foregroundStyle(theme.text)
        .environment(\.playerInk, theme.text)
        .environment(\.rowGround, .clear)
        .background { ground.ignoresSafeArea() }
        .offset(y: pull)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityIdentifier("queueInside")
    }

    private func close() { withAnimation(.easeInOut(duration: 0.25)) { shown = false } }

    /// The cover's colours, blurred, or the theme's plain one.
    @ViewBuilder private var ground: some View {
        if theme.calmPlayer { CalmBackground() }
        else if theme.tintsFromCover || theme.artBlur { BlurredArtBackground(url: model.coverUrl, floor: theme.background) }
        else { theme.background }
    }

    /// Lyrics, where it plays, and the queue you're in, lit.
    private var bottomRow: some View {
        HStack(alignment: .top, spacing: 0) {
            Group {
                Button { close(); showLyrics = true } label: { Image(systemName: "quote.bubble").font(.title3).hitTarget() }
                    .accessibilityLabel("Lyrics").accessibilityIdentifier("queueLyrics")
                VStack(spacing: 0) {
                    RoutePicker(showDevices: $showDevices).frame(width: 44, height: 44)
                    if let name = (model.mirroring ? model.elsewhere?.device : nil) ?? model.outputDevice?.name {
                        Text(name).font(.caption2.weight(.semibold)).lineLimit(1).truncationMode(.tail).opacity(0.8)
                            .accessibilityHidden(true)
                    }
                }
                Button { close() } label: {
                    Image(systemName: "list.bullet").font(.title3).foregroundStyle(theme.background)
                        .frame(width: 36, height: 36).background(theme.text.opacity(0.85), in: RoundedRectangle(cornerRadius: 9, style: .continuous)).hitTarget()
                }
                .accessibilityLabel("Close the queue").accessibilityIdentifier("queueDone")
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(CleanTapStyle(pressedOpacity: 1))
        .padding(.horizontal, 24).padding(.top, 4).padding(.bottom, 6)
    }
}
