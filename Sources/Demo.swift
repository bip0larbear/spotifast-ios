import Foundation

/// Made-up library, songs and a playing song, for screenshots in the iPhone
/// Simulator (CI's "Screens" workflow). On only when the app is started with
/// `-demo`; nothing here touches Spotify or the network.
enum Demo {
    static let on = ProcessInfo.processInfo.arguments.contains("-demo")

    static func tracks(_ prefix: String, count: Int) -> [Track] {
        (1...count).map { n in
            Track(uri: "spotify:track:demo\(prefix)\(n)", name: "\(prefix) song \(n) with a fairly long title",
                  artists: n % 3 == 0 ? "Artist \(n % 7), Featured Artist" : "Artist \(n % 7)",
                  album: "Album \(n % 5)", durationMs: 150_000 + n * 3_100, cover: nil,
                  albumId: "demoalbum\(n % 5)", artistId: "demoartist\(n % 7)")
        }
    }

    static var playlists: [MusicItem] {
        var list = (1...30).map { n in
            MusicItem(id: "demolist\(n)", kind: .playlist, name: "Playlist \(n)", subtitle: "Playlist · Demo user", cover: nil,
                      ownerId: "demo", collaborative: false)
        }
        // The last row: screenshots check it can be scrolled clear and tapped.
        list.append(MusicItem(id: "demolast", kind: .playlist, name: "Last playlist", subtitle: "Playlist · Demo user", cover: nil,
                              ownerId: "demo", collaborative: false))
        return list
    }

    static var albums: [MusicItem] {
        (1...12).map { MusicItem(id: "demoalbum\($0)", kind: .album, name: "Album \($0)", subtitle: "Album · Artist \($0)", cover: nil) }
    }

    static var artists: [MusicItem] {
        (1...12).map { MusicItem(id: "demoartist\($0)", kind: .artist, name: "Artist \($0)", subtitle: "Artist", cover: nil) }
    }

    static var search: SearchResults {
        var result = SearchResults()
        result.tracks = tracks("Found", count: 10)
        result.albums = Array(albums.prefix(6))
        result.artists = Array(artists.prefix(6))
        result.playlists = Array(playlists.prefix(6))
        return result
    }
}
