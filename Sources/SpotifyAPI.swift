import Foundation

/// Spotify's Web API for the library screens: playlists, liked songs, search.
/// Paths follow the 2026 API (`/playlists/{id}/items`, items hold `item`).
@MainActor
final class SpotifyAPI: ObservableObject {
    let auth: SpotifyAuth

    init(auth: SpotifyAuth) {
        self.auth = auth
    }

    private func get(_ path: String) async throws -> Json.Dict {
        let token = try await auth.accessToken()
        var request = URLRequest(url: URL(string: "https://api.spotify.com/v1" + path)!)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 20
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let json = Json.parse(data)
        guard (200..<300).contains(status) else {
            if status == 429 {
                let wait = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Retry-After") ?? "a few"
                throw WebError.failed("Spotify says slow down. Try again in \(wait) seconds.")
            }
            if status == 401 { throw WebError.failed("Spotify signed the library out. Connect it again in Settings.") }
            let why = (json["error"] as? Json.Dict)?["message"] as? String ?? ""
            throw WebError.failed("Spotify answered \(status). \(why)")
        }
        return json
    }

    /// Follows `next` links, up to `pages` pages.
    private func pages(_ first: String, pages: Int) async throws -> [Json.Dict] {
        var path: String? = first
        var all: [Json.Dict] = []
        var left = pages
        while let current = path, left > 0 {
            let page = try await get(current)
            all.append(contentsOf: Json.dicts(page["items"]))
            left -= 1
            if let next = page["next"] as? String, let url = URL(string: next) {
                path = url.path.replacingOccurrences(of: "/v1", with: "") + (url.query.map { "?\($0)" } ?? "")
            } else {
                path = nil
            }
        }
        return all
    }

    func myPlaylists() async throws -> [MusicItem] {
        try await pages("/me/playlists?limit=50", pages: 4).compactMap(Json.playlist)
    }

    func likedSongs(pages count: Int = 4) async throws -> [Track] {
        try await pages("/me/tracks?limit=50", pages: count).compactMap { Json.track($0["track"] as? Json.Dict ?? [:]) }
    }

    func playlistTracks(id: String) async throws -> [Track] {
        let entries = try await pages("/playlists/\(id)/items?limit=100", pages: 5)
        return entries.compactMap { entry in
            // The 2026 API calls it `item`; older answers say `track`.
            let t = (entry["item"] as? Json.Dict) ?? (entry["track"] as? Json.Dict) ?? [:]
            return Json.track(t)
        }
    }

    func albumTracks(_ album: MusicItem) async throws -> [Track] {
        let entries = try await pages("/albums/\(album.id)/tracks?limit=50", pages: 3)
        let artist = album.subtitle.replacingOccurrences(of: "Album · ", with: "")
        return entries.compactMap { entry in
            guard var track = Json.track(entry, fallbackCover: album.cover, fallbackAlbum: album.name) else { return nil }
            if track.artists.isEmpty { track = Track(uri: track.uri, name: track.name, artists: artist, album: track.album, durationMs: track.durationMs, cover: track.cover) }
            return track
        }
    }

    func recentlyPlayed() async throws -> [Track] {
        let entries = try await pages("/me/player/recently-played?limit=30", pages: 1)
        var seen = Set<String>()
        return entries.compactMap { Json.track($0["track"] as? Json.Dict ?? [:]) }.filter { seen.insert($0.uri).inserted }
    }

    func search(_ text: String) async throws -> SearchResults {
        let query = text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed)?
            .replacingOccurrences(of: "&", with: "%26") ?? text
        // Spotify allows at most 10 results per type.
        let json = try await get("/search?q=\(query)&type=track,album,artist,playlist&limit=10")
        func items(_ key: String) -> [Json.Dict] { Json.dicts((json[key] as? Json.Dict)?["items"]) }
        var result = SearchResults()
        result.tracks = items("tracks").compactMap { Json.track($0) }
        result.albums = items("albums").compactMap(Json.album)
        result.artists = items("artists").compactMap(Json.artist)
        result.playlists = items("playlists").compactMap(Json.playlist)
        return result
    }

    func me() async throws -> String {
        let json = try await get("/me")
        return (json["display_name"] as? String) ?? (json["id"] as? String) ?? ""
    }
}

extension SpotifyAPI {
    /// Spotify removed "top tracks" for apps like this one, so an artist page
    /// shows the songs search finds under their name.
    func artistTracks(_ name: String) async throws -> [Track] {
        let found = try await search("artist:\"\(name)\"")
        return found.tracks
    }
}
