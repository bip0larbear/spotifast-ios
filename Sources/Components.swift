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
struct TrackRow: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    let track: Track
    var showCover = true
    @State private var slide: CGFloat = 0

    var body: some View {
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
        }
        .contentShape(Rectangle())
        .offset(x: slide)
        .background(alignment: .leading) {
            Image(systemName: "text.line.first.and.arrowtriangle.forward")
                .foregroundStyle(theme.switchOn)
                .opacity(Double(min(1, slide / 60)))
                .padding(.leading, 4)
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 24)
                .onChanged { value in
                    guard value.translation.width > 0, value.translation.width > abs(value.translation.height) * 1.5 else { return }
                    slide = min(value.translation.width, 96)
                }
                .onEnded { value in
                    if slide > 70 { model.addToQueue(track) }
                    withAnimation(.spring(duration: 0.25)) { slide = 0 }
                }
        )
        .contextMenu {
            Button { model.addToQueue(track) } label: { Label("Add to queue", systemImage: "text.badge.plus") }
            Button { model.playNext(track) } label: { Label("Play next", systemImage: "text.line.first.and.arrowtriangle.forward") }
            Button { model.addTarget = track } label: { Label("Add to playlist…", systemImage: "music.note.list") }
            if track.albumId != nil { Button { model.goToAlbum(track) } label: { Label("Go to album", systemImage: "square.stack") } }
            if track.artistId != nil { Button { model.goToArtist(track) } label: { Label("Go to artist", systemImage: "music.mic") } }
            ShareLink(item: URL(string: "https://open.spotify.com/track/" + (track.uri.split(separator: ":").last.map(String.init) ?? ""))!) {
                Label("Share", systemImage: "square.and.arrow.up")
            }
        }
    }
}
