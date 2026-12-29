import SwiftUI

/// Plays a playlist, album, artist or Liked Songs without opening it:
/// from a long-press menu on Home, Library or Search.
@MainActor
enum ItemPlayer {
    static func play(_ item: MusicItem, shuffled: Bool, api: SpotifyAPI, model: AppModel) async {
        let loads = TrackLoads.shared
        let tracks: [Track]?
        switch item.kind {
        case .playlist, .liked:
            tracks = await loads.firstSongs(item, api: api).map { ListSort.saved(TrackLoads.key(item)).apply($0) }
        case .album:
            tracks = try? await api.albumTracks(item)
        case .artist:
            tracks = try? await api.artistTracks(item.name)
        }
        guard let tracks, !tracks.isEmpty else {
            model.say("Couldn't load \(item.name)", icon: "exclamationmark.circle")
            return
        }
        let more = (item.kind == .playlist || item.kind == .liked) && loads.isGrowing(item)
        let start = shuffled ? Int.random(in: 0..<tracks.count) : 0
        model.play(tracks: tracks, start: start, shuffled: shuffled, from: item.name, source: item, more: more, whole: true)
    }

    static func shareURL(_ item: MusicItem) -> URL? {
        guard item.kind != .liked else { return nil }
        return URL(string: "https://open.spotify.com/\(item.kind.rawValue)/\(item.id)")
    }
}

/// The long-press menu on a playlist, album or artist.
struct ItemMenu: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var api: SpotifyAPI
    let item: MusicItem

    var body: some View {
        Button { Task { await ItemPlayer.play(item, shuffled: false, api: api, model: model) } } label: {
            Label("Play", systemImage: "play.fill")
        }
        Button { Task { await ItemPlayer.play(item, shuffled: true, api: api, model: model) } } label: {
            Label("Shuffle play", systemImage: "shuffle")
        }
        PinButton(item: item)
        if let url = ItemPlayer.shareURL(item) {
            ShareLink(item: url) { Label("Share", systemImage: "square.and.arrow.up") }
        }
    }
}

extension View {
    /// Adds the playlist / album / artist long-press menu.
    func itemMenu(_ item: MusicItem) -> some View {
        pressMenu { ItemMenu(item: item) }
    }
}
