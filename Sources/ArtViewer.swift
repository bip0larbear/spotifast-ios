import SwiftUI

/// The cover full screen on black, as Spotify shows it when you tap the art.
/// Touch and drag tilts it in 3D after the finger, the near corner lifting
/// toward it; letting go springs it flat. X closes; Go to album opens the
/// album page.
struct ArtViewer: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let url: String?
    var goToAlbum: (() -> Void)?
    @State private var tilt: CGSize = .zero
    @GestureState private var touched = false

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height) - 32
            ZStack {
                // Beside the cover a pull down closes it; on the cover it tilts.
                Color.black.ignoresSafeArea()
                    .gesture(DragGesture(minimumDistance: 20).onEnded {
                        if $0.translation.height > abs($0.translation.width), PullDown.closes(pulled: $0.translation.height, thrown: $0.predictedEndTranslation.height) { dismiss() }
                    })
                Cover(url: url, radius: 6)
                    .frame(width: side, height: side)
                    .rotation3DEffect(.degrees(Double(tilt.height) * 14), axis: (x: 1, y: 0, z: 0), perspective: 0.6)
                    .rotation3DEffect(.degrees(Double(-tilt.width) * 14), axis: (x: 0, y: 1, z: 0), perspective: 0.6)
                    .shadow(color: .black.opacity(0.6), radius: 24, x: -tilt.width * 14, y: 12 - tilt.height * 14)
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .updating($touched) { _, on, _ in on = true }
                            .onChanged { g in
                                guard !reduceMotion else { return }
                                // -1…1 from the art's centre: the corner under the finger lifts.
                                let x = (g.location.x / side - 0.5) * 2, y = (g.location.y / side - 0.5) * 2
                                withAnimation(.interactiveSpring(response: 0.25)) {
                                    tilt = CGSize(width: max(-1, min(1, x)), height: max(-1, min(1, y)))
                                }
                            }
                            .onEnded { _ in withAnimation(.spring(response: 0.5, dampingFraction: 0.6)) { tilt = .zero } }
                    )
                    .onChange(of: touched) { _, on in if !on, tilt != .zero { withAnimation(.spring(response: 0.5, dampingFraction: 0.6)) { tilt = .zero } } }
                    .accessibilityLabel("Album cover")
                    .accessibilityIdentifier("artViewerCover")
                    .position(x: geo.size.width / 2, y: geo.size.height / 2)
            }
            .overlay(alignment: .topLeading) {
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.title3.weight(.semibold)).foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Close").accessibilityIdentifier("closeArtViewer")
                .padding(.leading, 12)
            }
            .overlay(alignment: .bottom) {
                if let goToAlbum {
                    Button {
                        dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: goToAlbum)
                    } label: {
                        Label("Go to album", systemImage: "square.stack")
                            .font(.subheadline.weight(.semibold)).lineLimit(1).fixedSize()
                            .padding(.horizontal, 16).padding(.vertical, 10)
                            .background(.white.opacity(0.15), in: Capsule())
                            .foregroundStyle(.white)
                    }
                    .accessibilityIdentifier("artViewerAlbum")
                    .padding(.bottom, 24)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

/// The lyric being sung now, big and bold between the cover and the title,
/// as Spotify shows it. Only for synced lyrics; nothing otherwise.
struct LiveLyricLine: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var clock: PlaybackClock
    var centered = false
    /// On the theme's black strips.
    var strips = false
    @ObservedObject private var lyrics = LyricsStore.shared

    private var line: String? {
        guard lyrics.synced else { return nil }
        // The same current line as the Lyrics card and full screen.
        guard let id = lyrics.current(at: clock.ms), let current = lyrics.lines.first(where: { $0.id == id }) else { return nil }
        let text = current.text.trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? nil : text
    }

    var body: some View {
        Group {
            if let line {
                Text(line)
                    .font(.title2.weight(.heavy))
                    .lineLimit(2).minimumScaleFactor(0.8)
                    .multilineTextAlignment(centered ? .center : .leading)
                    .tagged(strips)
                    .frame(maxWidth: .infinity, alignment: centered ? .center : .leading)
                    .id(line)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                    .accessibilityIdentifier("liveLyric")
            }
        }
        .animation(.easeOut(duration: 0.25), value: line)
        .task(id: model.uri) { await lyrics.load(model: model) }
    }
}
