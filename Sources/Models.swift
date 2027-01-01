import Foundation

/// One song, as the app queues and shows it.
struct Track: Identifiable, Hashable, Codable {
    let uri: String
    let name: String
    let artists: String
    let album: String
    let durationMs: Int
    let cover: String?
    /// Ids for Go to album and Go to artist; songs saved by an older build have none.
    var albumId: String? = nil
    var artistId: String? = nil
    /// Every artist on the song, for picking one when there are several.
    var artistRefs: [ArtistRef]? = nil
    /// Marked explicit by Spotify; nil when it isn't, or in lists kept by an
    /// older build.
    var explicit: Bool? = nil
    /// Which disc of the album, on albums of several.
    var disc: Int? = nil
    var id: String { uri }

    /// The song's artists with their ids, as far as they're known.
    var artistList: [ArtistRef] {
        if let artistRefs, !artistRefs.isEmpty { return artistRefs }
        guard let artistId else { return [] }
        return [ArtistRef(id: artistId, name: artists.components(separatedBy: ", ").first ?? artists)]
    }
}

/// An artist's id and name, enough to open their page.
struct ArtistRef: Hashable, Codable, Identifiable {
    let id: String
    let name: String
    var item: MusicItem { MusicItem(id: id, kind: .artist, name: name, subtitle: "Artist", cover: nil) }

    static func list(_ value: Any?) -> [ArtistRef] {
        Json.dicts(value).compactMap { a in
            guard let id = a["id"] as? String, let name = a["name"] as? String else { return nil }
            return ArtistRef(id: id, name: name)
        }
    }
}

/// Something you can open: a playlist, an album or an artist.
extension MusicItem {
    /// Whose it is, without "Playlist · " or "Album · " before it; an artist is nobody's.
    var by: String {
        if kind == .artist, subtitle == "Artist" { return "" }
        for kind in ["Album · ", "Playlist · "] where subtitle.hasPrefix(kind) { return String(subtitle.dropFirst(kind.count)) }
        return subtitle
    }
}

struct MusicItem: Identifiable, Hashable, Codable {
    enum Kind: String, Codable { case playlist, album, artist, liked }
    let id: String
    let kind: Kind
    let name: String
    let subtitle: String
    let cover: String?
    /// Playlists only: who owns it and whether others may add to it.
    var ownerId: String? = nil
    var collaborative: Bool? = nil
    /// Playlists and albums: how many songs, when Spotify says.
    var count: Int? = nil
    /// Albums: who made it, so the names in the header open their pages.
    var artists: [ArtistRef]? = nil
    /// Albums: the year it came out, when Spotify says.
    var year: String? = nil
    /// Albums: the day it came out, as Spotify writes it (2024-03-08, or less).
    var released: String? = nil

    func renamed(_ name: String) -> MusicItem {
        MusicItem(id: id, kind: kind, name: name, subtitle: subtitle, cover: cover, ownerId: ownerId,
                  collaborative: collaborative, count: count, artists: artists, year: year, released: released)
    }

    static let liked = MusicItem(id: "liked", kind: .liked, name: "Liked Songs", subtitle: "Playlist", cover: nil)
}

struct SearchResults {
    var tracks: [Track] = []
    var albums: [MusicItem] = []
    var artists: [MusicItem] = []
    var playlists: [MusicItem] = []
    var isEmpty: Bool { tracks.isEmpty && albums.isEmpty && artists.isEmpty && playlists.isEmpty }
}

/// Reads Spotify's JSON without insisting on every field being there.
enum Json {
    typealias Dict = [String: Any]

    static func parse(_ data: Data) -> Dict {
        (try? JSONSerialization.jsonObject(with: data)) as? Dict ?? [:]
    }

    static func dicts(_ value: Any?) -> [Dict] {
        (value as? [Any])?.compactMap { $0 as? Dict } ?? []
    }

    static func cover(_ dict: Dict) -> String? {
        // Spotify lists images largest first.
        dicts(dict["images"]).first?["url"] as? String
    }

    static func track(_ t: Dict, fallbackCover: String? = nil, fallbackAlbum: String = "", fallbackAlbumId: String? = nil) -> Track? {
        guard let uri = t["uri"] as? String, uri.hasPrefix("spotify:track:"),
              let name = t["name"] as? String else { return nil }
        let album = t["album"] as? Dict ?? [:]
        return Track(
            uri: uri,
            name: name,
            artists: dicts(t["artists"]).compactMap { $0["name"] as? String }.joined(separator: ", "),
            album: (album["name"] as? String) ?? fallbackAlbum,
            durationMs: (t["duration_ms"] as? Int) ?? 0,
            cover: cover(album) ?? fallbackCover,
            albumId: (album["id"] as? String) ?? fallbackAlbumId,
            artistId: dicts(t["artists"]).first?["id"] as? String,
            artistRefs: ArtistRef.list(t["artists"]),
            explicit: t["explicit"] as? Bool == true ? true : nil,
            disc: t["disc_number"] as? Int
        )
    }

    static func playlist(_ p: Dict) -> MusicItem? {
        guard let id = p["id"] as? String, let name = p["name"] as? String else { return nil }
        let owner = (p["owner"] as? Dict)?["display_name"] as? String
        return MusicItem(id: id, kind: .playlist, name: name, subtitle: owner.map { "Playlist · \($0)" } ?? "Playlist", cover: cover(p),
                         ownerId: (p["owner"] as? Dict)?["id"] as? String, collaborative: p["collaborative"] as? Bool,
                         count: ((p["items"] as? Dict)?["total"] ?? (p["tracks"] as? Dict)?["total"]) as? Int)
    }

    /// Each playlist's version by its id, where Spotify says.
    static func versions(_ playlists: [Dict]) -> [String: String] {
        playlists.reduce(into: [:]) { all, p in
            if let id = p["id"] as? String, let version = p["snapshot_id"] as? String, !version.isEmpty { all[id] = version }
        }
    }

    static func album(_ a: Dict) -> MusicItem? {
        guard let id = a["id"] as? String, let name = a["name"] as? String else { return nil }
        let artists = dicts(a["artists"]).compactMap { $0["name"] as? String }.joined(separator: ", ")
        return MusicItem(id: id, kind: .album, name: name, subtitle: artists.isEmpty ? "Album" : "Album · \(artists)", cover: cover(a),
                         count: a["total_tracks"] as? Int, artists: ArtistRef.list(a["artists"]), year: (a["release_date"] as? String).map { String($0.prefix(4)) },
                         released: a["release_date"] as? String)
    }

    static func artist(_ a: Dict) -> MusicItem? {
        guard let id = a["id"] as? String, let name = a["name"] as? String else { return nil }
        return MusicItem(id: id, kind: .artist, name: name, subtitle: "Artist", cover: cover(a))
    }
}

extension Int {
    /// 3:43
    var clock: String {
        let total = Swift.max(0, self / 1000)
        return "\(total / 60):" + String(format: "%02d", total % 60)
    }
}
