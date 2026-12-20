import SwiftUI

/// A cover picture from a web address, with a gray tile while it loads.
struct Cover: View {
    @Environment(\.theme) private var theme
    let url: String?
    var radius: CGFloat?

    var body: some View {
        ZStack {
            theme.tile
            if let url, let link = URL(string: url) {
                AsyncImage(url: link) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        Color.clear
                    }
                }
            } else {
                Image(systemName: "music.note").foregroundStyle(theme.dim)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: radius ?? theme.tileRadius, style: .continuous))
    }
}

/// The blue-to-white Liked Songs square.
struct LikedCover: View {
    var radius: CGFloat = 6
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.29, green: 0.18, blue: 0.82), Color(red: 0.66, green: 0.72, blue: 0.94)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Image(systemName: "heart.fill").foregroundStyle(.white).font(.title3)
        }
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

struct ItemCover: View {
    let item: MusicItem
    var radius: CGFloat?
    var body: some View {
        if item.kind == .liked {
            LikedCover(radius: radius ?? 6)
        } else {
            Cover(url: item.cover, radius: item.kind == .artist ? 1000 : radius)
        }
    }
}

struct Chip: View {
    @Environment(\.theme) private var theme
    let title: String
    var on = false
    var action: () -> Void = {}
    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 14).padding(.vertical, 7)
                .background(on ? theme.text : theme.tile, in: Capsule())
                .foregroundStyle(on ? theme.background : theme.text)
        }
        .buttonStyle(.plain)
    }
}

/// Error line with a way to try again.
struct Notice: View {
    @Environment(\.theme) private var theme
    let text: String
    var retry: (() -> Void)?
    var body: some View {
        VStack(spacing: 8) {
            Text(text).font(.subheadline).foregroundStyle(theme.dim).multilineTextAlignment(.center)
            if let retry { Button("Try again", action: retry).font(.subheadline.weight(.semibold)) }
        }
        .padding(24)
        .frame(maxWidth: .infinity)
    }
}

/// A song in a list: cover, title, artist; the playing song is green.
/// Swipe right to add it to the queue; press and hold for more.
/// Small taps the hand can feel.
enum Haptics {
    static func tick() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func thump() { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
    static func strong() { UIImpactFeedbackGenerator(style: .heavy).impactOccurred() }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func warning() { UINotificationFeedbackGenerator().notificationOccurred(.warning) }
}

/// The confirmation pill: an icon and what just happened.
struct ToastLabel: View {
    let text: String
    let icon: String?
    var body: some View {
        HStack(spacing: 8) {
            if let icon { Image(systemName: icon) }
            Text(text)
        }
    }
}

struct TrackRow: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var api: SpotifyAPI
    @EnvironmentObject private var auth: SpotifyAuth
    let track: Track
    var showCover = true
    @State private var slide: CGFloat = 0
    @State private var armed = false

    private let reach: CGFloat = 80

    private var queueColor: Color { Color(red: 0.12, green: 0.78, blue: 0.36) }
    private var likeColor: Color { Color(red: 0.95, green: 0.25, blue: 0.45) }

    var body: some View {
        content
            .padding(.vertical, 2)
            .background(theme.background)
            .offset(x: slide)
            .background { actionBackdrop }
            .simultaneousGesture(
                DragGesture(minimumDistance: 24)
                    .onChanged { value in
                        guard abs(value.translation.width) > abs(value.translation.height) * 1.5 else { return }
                        model.swipeUntil = .distantFuture
                        slide = max(-140, min(value.translation.width, 140))
                        let nowArmed = abs(slide) >= reach
                        if nowArmed != armed {
                            armed = nowArmed
                            if nowArmed { Haptics.strong() } else { Haptics.tick() }
                        }
                    }
                    .onEnded { _ in
                        let result = slide
                        model.swipeUntil = Date().addingTimeInterval(0.4)
                        withAnimation(.spring(duration: 0.28)) { slide = 0 }
                        armed = false
                        if result >= reach { queueIt() } else if result <= -reach { likeIt() }
                    }
            )
            .contextMenu { menu }
    }

    /// Green fill and a queue icon on the right swipe, pink and a heart on the left.
    private var actionBackdrop: some View {
        let right = slide > 0
        let progress = min(1, abs(slide) / reach)
        return ZStack(alignment: right ? .leading : .trailing) {
            Rectangle().fill(right ? queueColor : likeColor).opacity(slide == 0 ? 0 : 0.35 + 0.65 * progress)
            VStack(spacing: 3) {
                Image(systemName: right ? "text.badge.plus" : "heart.fill")
                    .font(.title3.weight(.bold))
                    .scaleEffect(armed ? 1.25 : 0.8 + 0.2 * progress)
                Text(armed ? "Release" : (right ? "Queue" : "Like")).font(.caption2.weight(.bold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 22)
            .opacity(slide == 0 ? 0 : Double(progress))
            .animation(.spring(duration: 0.2), value: armed)
        }
    }

    private var content: some View {
        HStack(spacing: 12) {
            if showCover {
                Cover(url: track.cover, radius: 4).frame(width: 48, height: 48)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(track.name)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(model.uri == track.uri ? theme.switchOn : theme.text)
                    .lineLimit(1)
                Text(track.artists).font(.subheadline).foregroundStyle(theme.dim).lineLimit(1)
            }
            Spacer(minLength: 0)
            if model.loading, model.currentUri == track.uri { ProgressView().tint(theme.switchOn) }
        }
        .contentShape(Rectangle())
    }

    private func queueIt() {
        Haptics.tick()
        model.addToQueue(track)
    }

    private func likeIt() {
        guard auth.connected else {
            Haptics.warning()
            model.say("Connect your library in Settings to like songs", icon: "exclamationmark.circle")
            return
        }
        Task {
            do {
                try await api.setLiked(track.uri, true)
                Haptics.tick()
                model.say("Added to Liked Songs", icon: "heart.fill")
            } catch {
                Haptics.warning()
                model.say(error.localizedDescription, icon: "exclamationmark.circle")
            }
        }
    }

    @ViewBuilder private var menu: some View {
        Button { Haptics.tick(); model.addToQueue(track) } label: { Label("Add to queue", systemImage: "text.badge.plus") }
        Button { Haptics.tick(); model.playNext(track) } label: { Label("Play next", systemImage: "text.line.first.and.arrowtriangle.forward") }
        Button { likeIt() } label: { Label("Like", systemImage: "heart") }
        Button { model.addTarget = track } label: { Label("Add to playlist…", systemImage: "music.note.list") }
        if track.albumId != nil { Button { model.goToAlbum(track) } label: { Label("Go to album", systemImage: "square.stack") } }
        if track.artistId != nil { Button { model.goToArtist(track) } label: { Label("Go to artist", systemImage: "music.mic") } }
        ShareLink(item: URL(string: "https://open.spotify.com/track/" + (track.uri.split(separator: ":").last.map(String.init) ?? ""))!) {
            Label("Share", systemImage: "square.and.arrow.up")
        }
    }
}

/// A row that dims while pressed, like Spotify's.
struct PressRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.55 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
