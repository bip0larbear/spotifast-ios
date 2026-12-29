import Foundation

/// Spotify's Web API for the library screens: playlists, liked songs, search.
/// Paths follow the 2026 API (`/playlists/{id}/items`, items hold `item`).
@MainActor
final class SpotifyAPI: ObservableObject {
    let auth: SpotifyAuth
    /// Siri reaches the running app's Web API through this.
    static weak var current: SpotifyAPI?

    init(auth: SpotifyAuth) {
        self.auth = auth
        Self.current = self
    }

    fileprivate func get(_ path: String, background: Bool = false) async throws -> Json.Dict {
        Json.parse(try await send("GET", path, background: background))
    }

    /// One call to api.spotify.com; throws with Spotify's own reason. Every
    /// request goes through the `RequestGate` budget. A short "slow down"
    /// (429) is waited out (it did nothing, so any request may repeat); a
    /// longer one throws `LimitError` and nothing more is sent until it's
    /// over. A dropped read is tried again.
    /// `background`: a check nobody is waiting for, like a heart's.
    @discardableResult
    private func send(_ method: String, _ path: String, body: [String: Any]? = nil, background: Bool = false) async throws -> Data {
        let area = RequestGate.area(path)
        let keeps = method == "GET"
        if keeps, let hit = AnswerStore.shared.read(path) { return hit }
        var started: Date?
        var attempt = 0
        while true {
            switch gate.ask(area: area, background: background, now: Date()) {
            case .no(let until):
                if !background { DayLog.note("Request held back", "\(area), \(Int(until.timeIntervalSinceNow)) s") }
                throw LimitError(until: until)
            case .wait(let seconds):
                DayLog.note("Request waits its turn", String(format: "%@, %.0f s", area, seconds))
                try await Task.sleep(nanoseconds: UInt64((seconds + 0.05) * 1_000_000_000))
                continue
            case .go: gate.save()
            }
            attempt += 1
            let first = started ?? Date()
            started = first
            do {
                let asked = Date()
                let data = try await sendOnce(method, path, body: body)
                let took = Date().timeIntervalSince(asked)
                if took > 3 { DayLog.note("Slow request", String(format: "%@ %@, %.1f s", method, area, took)) }
                if keeps { AnswerStore.shared.write(path, data) }
                return data
            } catch let limit as RetryAfter {
                DayLog.note("Spotify said slow down", "\(area), \(Int(limit.seconds)) s\(limit.quota ? ", quota used up" : ""), \(gate.sent.count) requests this hour")
                gate.refused(area: area, quota: limit.quota, seconds: limit.seconds, now: Date())
                gate.save()
                guard !background, !limit.quota,
                      let wait = Self.retryWait(asked: limit.seconds, attempt: attempt, spent: Date().timeIntervalSince(first)) else {
                    throw LimitError(until: Date().addingTimeInterval(max(1, limit.seconds)))
                }
                try await Task.sleep(nanoseconds: UInt64((wait + 0.1) * 1_000_000_000))
            } catch let error as WebError {
                DayLog.note("Request refused", "\(method) \(area): \(error.localizedDescription)")
                throw error
            } catch let error as URLError where attempt < 3 && !background && method == "GET" && Self.transient(error)
                && Date().timeIntervalSince(first) < Self.patience {
                // Only reads: a repeated add could add a song twice.
                try await Task.sleep(nanoseconds: UInt64(attempt) * 700_000_000)
            } catch let error as URLError {
                if error.code != .cancelled { DayLog.note("Request failed", "\(method) \(area): network error \(error.code.rawValue)") }
                throw WebError.failed(Self.plain(error))
            }
        }
    }

    private struct RetryAfter: Error { let seconds: Double; let quota: Bool }

    private var gate = RequestGate.load()
    var requestsThisHour: Int { gate.sent.filter { $0.timeIntervalSinceNow > -3600 }.count }
    /// This album was looked up lately: its page needs no request.
    func has(_ album: MusicItem) -> Bool {
        if Demo.on { return true }
        return ["/albums/\(album.id)", "/albums/\(album.id)/tracks?limit=50"].allSatisfy { AnswerStore.shared.has($0) }
    }

    /// No new try after this many seconds: better an answer than a spinner.
    nonisolated static let patience: TimeInterval = 25

    /// How long to wait before trying again after a short "slow down", or nil
    /// to give up and say so.
    nonisolated static func retryWait(asked: Double, attempt: Int, spent: TimeInterval) -> Double? {
        let wait = max(1, asked)
        return attempt < 4 && wait <= 10 && spent + wait <= patience ? wait : nil
    }

    /// A request may take 40 s in all, however slowly it trickles in.
    private static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForResource = 40
        return URLSession(configuration: config)
    }()

    /// What a network error means, in plain words.
    private static func plain(_ error: URLError) -> String {
        switch error.code {
        case .notConnectedToInternet, .dataNotAllowed: return "You're offline. Check your signal or Wi-Fi."
        case .timedOut: return "Spotify is taking too long to answer. Try again."
        case .networkConnectionLost: return "The connection dropped. Try again."
        case .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed: return "Can't reach Spotify right now. Try again in a moment."
        case .cancelled: return "Stopped."
        default: return "Something went wrong reaching Spotify. Try again."
        }
    }

    private static func transient(_ error: URLError) -> Bool {
        [.timedOut, .networkConnectionLost, .notConnectedToInternet, .cannotConnectToHost, .dnsLookupFailed].contains(error.code)
    }

    private func sendOnce(_ method: String, _ path: String, body: [String: Any]?) async throws -> Data {
        let token = try await auth.accessToken()
        var request = URLRequest(url: URL(string: "https://api.spotify.com/v1" + path)!)
        request.httpMethod = method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 20
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        }
        let (data, response) = try await Self.session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let json = Json.parse(data)
            if status == 429 {
                let wait = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init) ?? 2
                let quota = (json["error"] as? Json.Dict)?["reason"] as? String == "QUOTA_EXCEEDED"
                throw RetryAfter(seconds: wait, quota: quota)
            }
            if status == 401 { throw WebError.failed("Spotify signed the library out. Connect it again in Settings.") }
            let why = (json["error"] as? Json.Dict)?["message"] as? String ?? ""
            switch status {
            case 403: throw WebError.failed("\(WebError.notAllowed) \(why)")
            case 404 where path.hasPrefix("/me/player"): throw WebError.noDevice
            case 404: throw WebError.failed("Spotify couldn't find that. It may have been removed.")
            case 500...599: throw WebError.failed("Spotify is having trouble right now. Try again in a moment.")
            default: throw WebError.failed("Spotify answered \(status). \(why)")
            }
        }
        return data
    }

    /// Follows `next` links, up to `pages` pages.
    fileprivate func pages(_ first: String, pages: Int) async throws -> [Json.Dict] {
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

    /// Your playlists, and the version Spotify gives each one's songs: it
    /// changes whenever the songs do.
    func myPlaylists() async throws -> (lists: [MusicItem], versions: [String: String]) {
        let found = try await pages("/me/playlists?limit=50", pages: 40)
        return (found.compactMap(Json.playlist), Json.versions(found))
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
        if Demo.on { return Demo.tracks(album.name, count: 14) }
        let entries = try await pages("/albums/\(album.id)/tracks?limit=50", pages: 3)
        let artist = album.subtitle.replacingOccurrences(of: "Album · ", with: "")
        return entries.compactMap { entry in
            guard var track = Json.track(entry, fallbackCover: album.cover, fallbackAlbum: album.name, fallbackAlbumId: album.id) else { return nil }
            if track.artists.isEmpty { track = Track(uri: track.uri, name: track.name, artists: artist, album: track.album, durationMs: track.durationMs, cover: track.cover, albumId: track.albumId, artistId: track.artistId, artistRefs: album.artists, explicit: track.explicit, disc: track.disc) }
            return track
        }
    }

    /// What you play most, the most played first.
    func topSongs(_ span: TopSpan) async throws -> [Track] {
        if Demo.on { return Demo.tracks("Top", count: 20) }
        return Json.dicts(try await get("/me/top/tracks?limit=50&time_range=\(span.rawValue)")["items"]).compactMap { Json.track($0) }
    }

    func topArtists(_ span: TopSpan) async throws -> [MusicItem] {
        if Demo.on { return Demo.artists }
        return Json.dicts(try await get("/me/top/artists?limit=50&time_range=\(span.rawValue)")["items"]).compactMap(Json.artist)
    }

    /// The newest first, each song once, and when it was played.
    func recentlyPlayed() async throws -> (songs: [Track], at: [String: Date]) {
        let entries = try await pages("/me/player/recently-played?limit=30", pages: 1)
        var songs: [Track] = [], at: [String: Date] = [:], seen = Set<String>()
        let whole = ISO8601DateFormatter(), parts = ISO8601DateFormatter()
        parts.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        for entry in entries {
            guard let track = Json.track(entry["track"] as? Json.Dict ?? [:]), seen.insert(track.uri).inserted else { continue }
            songs.append(track)
            if let text = entry["played_at"] as? String { at[track.uri] = parts.date(from: text) ?? whole.date(from: text) }
        }
        return (songs, at)
    }

    func search(_ text: String) async throws -> SearchResults {
        if Demo.on { return Demo.search }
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
        try await meWithId().name
    }

    /// Your name and Spotify user id (the id decides which playlists you can add to).
    func meWithId() async throws -> (name: String, id: String) {
        let json = try await get("/me")
        let id = (json["id"] as? String) ?? ""
        return ((json["display_name"] as? String) ?? id, id)
    }

    /// An artist's picture, for pages opened from a song.
    func artistInfo(id: String) async throws -> MusicItem? {
        Json.artist(try await get("/artists/\(id)"))
    }
}

extension SpotifyAPI {
    /// Spotify removed "top tracks" for apps like this one, so an artist page
    /// shows the songs search finds under their name.
    func artistTracks(_ name: String) async throws -> [Track] {
        if Demo.on { return Demo.tracks(name, count: 10) }
        let found = try await search("artist:\"\(name)\"")
        return found.tracks
    }
}

extension SpotifyAPI {
    private func encoded(_ uri: String) -> String {
        uri.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed)?.replacingOccurrences(of: ":", with: "%3A") ?? uri
    }

    private func spotifyId(_ uri: String) -> String { uri.split(separator: ":").last.map(String.init) ?? uri }

    /// When a song was added to Liked Songs, so an undo can put it back in its
    /// place instead of at the top. One request: the list on the phone says
    /// where it is.
    func likedDate(_ uri: String) async -> String? {
        guard let at = TrackLoads.shared.known(.liked)?.firstIndex(where: { $0.uri == uri }),
              let page = try? await get("/me/tracks?limit=50&offset=\(max(0, at - 25))") else { return nil }
        let entry = Json.dicts(page["items"]).first { ($0["track"] as? Json.Dict)?["uri"] as? String == uri }
        return entry?["added_at"] as? String
    }

    /// Likes a song again with its original date, so it goes back where it was.
    func relike(_ uri: String, addedAt: String?) async throws {
        guard let addedAt else { return try await setLiked(uri, true) }
        try await send("PUT", "/me/tracks", body: ["timestamped_ids": [["id": spotifyId(uri), "added_at": addedAt]]])
        LikedCache.shared.set(uri, true)
        TrackLoads.shared.changed(.liked)
    }

    func setLiked(_ uri: String, _ liked: Bool) async throws {
        if Demo.on { Demo.store(uri, in: "liked", liked); LikedCache.shared.set(uri, liked); return }
        let method = liked ? "PUT" : "DELETE"
        do {
            try await send(method, "/me/library?uris=\(encoded(uri))")
        } catch let error where !(error is LimitError) {
            try await send(method, "/me/tracks?ids=\(spotifyId(uri))")
        }
        LikedCache.shared.set(uri, liked)
        if liked { TrackLoads.shared.changed(.liked) } else { TrackLoads.shared.remove(uri, from: .liked) }
    }

    /// Which of up to 40 songs are in Liked Songs, in one request. The 2026
    /// API checks by URI under /me/library; the older /me/tracks is the
    /// fallback. An answer that can't be read is an error, never "not saved".
    func likedMany(_ uris: [String]) async throws -> [String: Bool] {
        if Demo.on {
            // With -demoLiked, songs numbered 3, 13, 23… start saved, for tests.
            let seeded = ProcessInfo.processInfo.arguments.contains("-demoLiked")
            return Dictionary(uniqueKeysWithValues: uris.map { uri in
                (uri, Demo.saved["liked", default: []].contains(uri) || (seeded && uri.hasSuffix("3")))
            })
        }
        let joined = uris.map(encoded).joined(separator: ",")
        var list: [Bool]?
        do {
            let data = try await send("GET", "/me/library/contains?uris=\(joined)", background: true)
            list = (try? JSONSerialization.jsonObject(with: data)) as? [Bool]
        } catch is WebError {}
        if list?.count != uris.count {
            let data = try await send("GET", "/me/tracks/contains?ids=\(uris.map(spotifyId).joined(separator: ","))", background: true)
            list = (try? JSONSerialization.jsonObject(with: data)) as? [Bool]
        }
        guard let list, list.count == uris.count else { throw URLError(.cannotParseResponse) }
        return Dictionary(uniqueKeysWithValues: zip(uris, list).map { ($0, $1) })
    }

    func removeFromPlaylist(_ playlistId: String, uri: String) async throws {
        if Demo.on { Demo.store(uri, in: playlistId, false); return }
        do {
            try await send("DELETE", "/playlists/\(playlistId)/items", body: ["items": [["uri": uri]]])
        } catch let error where !(error is LimitError) {
            try await send("DELETE", "/playlists/\(playlistId)/tracks", body: ["tracks": [["uri": uri]]])
        }
        TrackLoads.shared.changed(playlist: playlistId)
    }

    /// A new private playlist of your own.
    func createPlaylist(named name: String) async throws -> MusicItem {
        if Demo.on { return MusicItem(id: "demo-new-\(UUID().uuidString.prefix(6))", kind: .playlist, name: name, subtitle: "Playlist", cover: nil, count: 0) }
        let data = try await send("POST", "/me/playlists", body: ["name": name, "public": false])
        guard let json = try JSONSerialization.jsonObject(with: data) as? Json.Dict, let item = Json.playlist(json) else {
            throw URLError(.cannotParseResponse)
        }
        return item
    }

    /// A new name for a playlist of yours.
    func renamePlaylist(_ playlistId: String, to name: String) async throws {
        if Demo.on { return }
        try await send("PUT", "/playlists/\(playlistId)", body: ["name": name])
    }

    /// A playlist's songs as they are on Spotify this moment, and its version.
    /// `hidden`: how many Spotify counts but doesn't show to apps.
    func playlistNow(_ item: MusicItem) async throws -> (tracks: [Track], version: String, hidden: Int) {
        if Demo.on { return (TrackLoads.shared.known(item) ?? [], "demo", 0) }
        guard let version = try await get("/playlists/\(item.id)?fields=snapshot_id")["snapshot_id"] as? String else { throw URLError(.cannotParseResponse) }
        // The songs on the phone are the ones, if they came with this version.
        let key = TrackLoads.key(item), store = TrackStore.shared
        if store.version(key) == version, let total = store.total(key), let tracks = TrackLoads.shared.known(item) {
            return (tracks, version, max(0, total - tracks.count))
        }
        var total: Int?
        var tracks: [Track] = []
        for try await page in trackPages(item, first: { _, count in total = count; return true }) { tracks += page }
        guard let total else { throw URLError(.cannotParseResponse) }
        return (tracks, version, max(0, total - tracks.count))
    }

    /// Puts the song at `from` before the one at `to`, counted in `version`;
    /// gives the version after it.
    func moveInPlaylist(_ playlistId: String, from: Int, to: Int, version: String) async throws -> String {
        if Demo.on { return version }
        let data = try await send("PUT", "/playlists/\(playlistId)/items", body: ["range_start": from, "insert_before": to, "range_length": 1, "snapshot_id": version])
        guard let next = Json.parse(data)["snapshot_id"] as? String else { throw URLError(.cannotParseResponse) }
        return next
    }

    /// Many songs at the end of a playlist, 100 to a request.
    func addToPlaylist(_ playlistId: String, uris: [String]) async throws {
        if Demo.on { uris.forEach { Demo.store($0, in: playlistId, true) }; return }
        for start in stride(from: 0, to: uris.count, by: 100) {
            try await send("POST", "/playlists/\(playlistId)/items", body: ["uris": Array(uris[start..<min(uris.count, start + 100)])])
        }
        TrackLoads.shared.changed(playlist: playlistId)
    }

    func addToPlaylist(_ playlistId: String, uri: String) async throws {
        if Demo.on { Demo.store(uri, in: playlistId, true); return }
        do {
            try await send("POST", "/playlists/\(playlistId)/items", body: ["uris": [uri]])
        } catch let error where !(error is LimitError) {
            try await send("POST", "/playlists/\(playlistId)/tracks", body: ["uris": [uri]])
        }
        TrackLoads.shared.changed(playlist: playlistId)
    }
}

extension SpotifyAPI {
    /// Albums you saved, newest first.
    func savedAlbums() async throws -> [MusicItem] {
        let entries = try await pages("/me/albums?limit=50", pages: 40)
        return entries.compactMap { Json.album($0["album"] as? Json.Dict ?? $0) }
    }

    /// Artists you follow.
    func followedArtists() async throws -> [MusicItem] {
        // Signed in before the app asked for this: Spotify always says no.
        guard auth.canFollow else { return [] }
        // This list pages by an `after` cursor, not by offset.
        var all: [MusicItem] = []
        var path: String? = "/me/following?type=artist&limit=50"
        var left = 40
        while let current = path, left > 0 {
            let json = try await get(current)
            let block = json["artists"] as? Json.Dict ?? [:]
            all += Json.dicts(block["items"]).compactMap(Json.artist)
            left -= 1
            if let after = (block["cursors"] as? Json.Dict)?["after"] as? String, !after.isEmpty,
               let next = block["next"] as? String, !next.isEmpty {
                path = "/me/following?type=artist&limit=50&after=\(after)"
            } else {
                path = nil
            }
        }
        return all
    }
}

extension SpotifyAPI {
    /// An artist's releases. `groups` is Spotify's include_groups, such as "album" or "single,compilation".
    /// The newest 30 albums and singles, 10 of the others (Spotify gives 10 a request).
    func artistAlbums(id: String, groups: String) async throws -> [MusicItem] {
        if Demo.on { return Demo.albums }
        return try await pages("/artists/\(id)/albums?include_groups=\(groups)&limit=10", pages: groups.contains("_") || groups.contains("compilation") ? 1 : 3).compactMap(Json.album)
    }
}

extension SpotifyAPI {
    /// A playlist's or Liked Songs' songs, page by page: the first page at once,
    /// the rest in batches behind it. Nothing is cut off at a fixed size.
    /// `first` sees the first page and how many songs there are in all, and
    /// returns false when the rest isn't needed.
    typealias FirstPage = @MainActor (_ page: [Track], _ total: Int?) -> Bool
    func trackPages(_ item: MusicItem, first wanted: @escaping FirstPage = { _, _ in true }) -> AsyncThrowingStream<[Track], Error> {
        let isLiked = item.kind == .liked
        let base = isLiked ? "/me/tracks?limit=50" : "/playlists/\(item.id)/items?limit=100"
        let size = isLiked ? 50 : 100
        return AsyncThrowingStream { continuation in
            let task = Task { @MainActor in
                do {
                    let first = try await self.get(base + "&offset=0")
                    let songs = Self.songs(first, liked: isLiked)
                    guard wanted(songs, first["total"] as? Int) else { continuation.finish(); return }
                    continuation.yield(songs)
                    guard let total = (first["total"] as? Int).map({ min($0, 10_000) }) else {
                        // No total in the answer: follow Spotify's own next links instead.
                        var next = first["next"] as? String
                        while let link = next, let url = URL(string: link) {
                            let path = url.path.replacingOccurrences(of: "/v1", with: "") + (url.query.map { "?\($0)" } ?? "")
                            let page = try await self.get(path)
                            continuation.yield(Self.songs(page, liked: isLiked))
                            next = page["next"] as? String
                        }
                        continuation.finish()
                        return
                    }
                    var offset = size
                    while offset < total {
                        let batch = Array(stride(from: offset, to: min(total, offset + size * 2), by: size))
                        var results: [Int: [Track]] = [:]
                        try await withThrowingTaskGroup(of: (Int, [Track]).self) { group in
                            for start in batch {
                                group.addTask { @MainActor in
                                    let page = try await self.get(base + "&offset=\(start)")
                                    return (start, Self.songs(page, liked: isLiked))
                                }
                            }
                            for try await (start, tracks) in group { results[start] = tracks }
                        }
                        for start in batch { continuation.yield(results[start] ?? []) }
                        offset += size * 2
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private static func songs(_ page: Json.Dict, liked: Bool) -> [Track] {
        Json.dicts(page["items"]).compactMap { entry in
            let t = liked ? (entry["track"] as? Json.Dict)
                          : ((entry["item"] as? Json.Dict) ?? (entry["track"] as? Json.Dict))
            return Json.track(t ?? [:])
        }
    }
}

/// What a page's header shows beyond the list: the year, an artist's or
/// owner's round photo, an artist's followers and picture.
struct PageInfo {
    var year: String?
    var followers: Int?
    var ownerPhoto: String?
    var picture: String?
    /// Albums: "March 3, 2024" (or just the year or month Spotify has), and
    /// the ℗ and © lines.
    var released: String?
    var rights: [String] = []

    /// Spotify's release date in words, as exact as it is.
    static func date(_ text: String, precision: String?, locale: Locale = .current) -> String? {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard let year = parts.first, year > 0 else { return nil }
        guard precision != "year", parts.count > 1 else { return String(year) }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let day = precision == "day" && parts.count > 2 ? parts[2] : 1
        guard let date = calendar.date(from: DateComponents(year: year, month: parts[1], day: day)) else { return String(year) }
        var style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: .gmt).year().month(.wide)
        if precision == "day", parts.count > 2 { style = style.day() }
        return date.formatted(style)
    }

    /// "℗ 2024 Label", without the sign twice when the text has its own.
    static func rights(_ entries: [Json.Dict]) -> [String] {
        var seen = Set<String>()
        return entries.compactMap { entry in
            guard var text = (entry["text"] as? String)?.trimmingCharacters(in: .whitespaces), !text.isEmpty else { return nil }
            for sign in ["(C)", "(P)", "©", "℗"] where text.uppercased().hasPrefix(sign) {
                text = String(text.dropFirst(sign.count)).trimmingCharacters(in: .whitespaces)
            }
            let line = (entry["type"] as? String == "P" ? "℗ " : "© ") + text
            return seen.insert(line).inserted ? line : nil
        }
    }
}

extension SpotifyAPI {
    func pageInfo(_ item: MusicItem) async -> PageInfo {
        if Demo.on { return PageInfo(year: "2024", followers: item.kind == .artist ? 1_234_567 : nil,
                                       picture: item.kind == .artist ? Demo.photo : nil,
                                       released: item.kind == .album ? "March 3, 2024" : nil,
                                       rights: item.kind == .album ? ["© 2024 Demo label", "℗ 2024 Demo label"] : []) }
        var info = PageInfo()
        switch item.kind {
        case .album:
            if let album = try? await get("/albums/\(item.id)") {
                info.year = (album["release_date"] as? String).map { String($0.prefix(4)) }
                info.released = (album["release_date"] as? String).flatMap { PageInfo.date($0, precision: album["release_date_precision"] as? String) }
                info.rights = PageInfo.rights(Json.dicts(album["copyrights"]))
                if let first = Json.dicts(album["artists"]).first?["id"] as? String,
                   let artist = try? await get("/artists/\(first)") { info.ownerPhoto = Json.cover(artist) }
            }
        case .artist:
            if let artist = try? await get("/artists/\(item.id)") {
                info.followers = (artist["followers"] as? Json.Dict)?["total"] as? Int
                info.picture = Json.cover(artist)
            }
        case .playlist:
            if let owner = item.ownerId, !owner.isEmpty, Refused.mayAsk(Refused.people) {
                do { info.ownerPhoto = Json.cover(try await get("/users/\(owner)")) } catch { Refused.note(Refused.people, error) }
            }
        case .liked: break
        }
        return info
    }

    private func libraryUri(_ item: MusicItem) -> String { "spotify:\(item.kind.rawValue):\(item.id)" }

    /// Whether an album or playlist is in your library, or an artist followed.
    func isSaved(_ item: MusicItem) async -> Bool? {
        if Demo.on { return Demo.saved["items", default: []].contains(item.id) }
        if item.kind == .artist, !auth.canFollow { return nil }
        do {
            let data = try await send("GET", "/me/library/contains?uris=\(encoded(libraryUri(item)))")
            if let list = try? JSONSerialization.jsonObject(with: data) as? [Bool], let first = list.first { return first }
        } catch { if error is LimitError { return nil } }
        let path: String
        switch item.kind {
        case .album: path = "/me/albums/contains?ids=\(item.id)"
        case .artist: path = "/me/following/contains?type=artist&ids=\(item.id)"
        case .playlist: path = "/playlists/\(item.id)/followers/contains"
        case .liked: return nil
        }
        guard let data = try? await send("GET", path) else { return nil }
        return ((try? JSONSerialization.jsonObject(with: data)) as? [Bool])?.first
    }

    func setSaved(_ item: MusicItem, _ on: Bool) async throws {
        if Demo.on { Demo.store(item.id, in: "items", on); return }
        if item.kind == .artist, !auth.canFollow { throw WebError.failed("To follow artists here, connect your library again in Settings.") }
        let method = on ? "PUT" : "DELETE"
        do {
            try await send(method, "/me/library?uris=\(encoded(libraryUri(item)))")
        } catch let error where !(error is LimitError) {
            switch item.kind {
            case .album: try await send(method, "/me/albums?ids=\(item.id)")
            case .artist: try await send(method, "/me/following?type=artist&ids=\(item.id)")
            case .playlist: try await send(method, "/playlists/\(item.id)/followers")
            case .liked: throw error
            }
        }
    }
}

/// Things Spotify doesn't let this app see at all: asked again a week later,
/// not every time a page opens.
enum Refused {
    static let people = "people"
    static func mayAsk(_ what: String, now: Date = Date(), in store: UserDefaults = .standard) -> Bool {
        guard let at = store.object(forKey: "refused-" + what) as? Date else { return true }
        return now.timeIntervalSince(at) > 7 * 86400
    }
    static func note(_ what: String, _ error: Error, now: Date = Date(), in store: UserDefaults = .standard) {
        guard case WebError.failed(let text) = error, text.hasPrefix(WebError.notAllowed) else { return }
        store.set(now, forKey: "refused-" + what)
    }
}

/// One of your Spotify devices (your PC's Spotify, a speaker, a TV).
struct SpotifyDevice: Identifiable, Equatable {
    let id: String
    let name: String
    let type: String
    let active: Bool

    /// An icon for the kind of device Spotify says it is.
    var icon: String {
        switch type.lowercased() {
        case "computer": return "desktopcomputer"
        case "smartphone": return "iphone"
        case "tablet": return "ipad"
        case "speaker": return "hifispeaker.fill"
        case "tv", "castvideo": return "tv"
        case "automobile": return "car.fill"
        case "gameconsole": return "gamecontroller.fill"
        default: return "hifispeaker.fill"
        }
    }
}

/// What another device is playing, to take it over here.
struct RemotePlayback {
    let device: SpotifyDevice
    let track: Track
    let progressMs: Int
    let playing: Bool
    let context: MusicItem?
    var shuffle = false
    /// 0 off, 1 the playlist, 2 this song (as Spotifast counts).
    var repeatMode = 0
    /// The device's volume, 0–100, when it has one.
    var volume: Int?
}

extension SpotifyAPI {
    func devices() async throws -> [SpotifyDevice] {
        if Demo.on {
            return [SpotifyDevice(id: "demopc", name: "Demo PC", type: "Computer", active: false),
                    SpotifyDevice(id: "demospeaker", name: "Kitchen speaker", type: "Speaker", active: false)]
        }
        let reply = try await get("/me/player/devices")
        return Json.dicts(reply["devices"]).compactMap { d in
            guard let id = d["id"] as? String, let name = d["name"] as? String else { return nil }
            return SpotifyDevice(id: id, name: name, type: d["type"] as? String ?? "", active: d["is_active"] as? Bool ?? false)
        }
    }

    /// What's playing on another device right now, if anything.
    func remotePlayback() async -> RemotePlayback? { (try? await remotePlayback(background: false)) ?? nil }

    /// The same, telling "nothing plays" (nil) from "couldn't ask" (throws).
    func remotePlayback(background: Bool) async throws -> RemotePlayback? {
        if Demo.on { return nil }
        let reply = try await get("/me/player", background: background)
        guard let d = reply["device"] as? Json.Dict,
              let id = d["id"] as? String, let name = d["name"] as? String,
              let item = reply["item"] as? Json.Dict, let track = Json.track(item) else { return nil }
        let device = SpotifyDevice(id: id, name: name, type: d["type"] as? String ?? "", active: true)
        var context: MusicItem?
        if let c = reply["context"] as? Json.Dict, let uri = c["uri"] as? String {
            let parts = uri.split(separator: ":").map(String.init)
            if parts.count >= 3 {
                switch parts[1] {
                case "playlist": context = MusicItem(id: parts[2], kind: .playlist, name: "", subtitle: "Playlist", cover: nil)
                case "album": context = MusicItem(id: parts[2], kind: .album, name: track.album, subtitle: "Album", cover: track.cover)
                default: break
                }
            }
            if uri.hasSuffix(":collection") { context = MusicItem.liked }
        }
        let repeatMode = switch reply["repeat_state"] as? String { case "context": 1; case "track": 2; default: 0 }
        return RemotePlayback(device: device, track: track, progressMs: reply["progress_ms"] as? Int ?? 0,
                              playing: reply["is_playing"] as? Bool ?? false, context: context,
                              shuffle: reply["shuffle_state"] as? Bool ?? false, repeatMode: repeatMode,
                              volume: d["volume_percent"] as? Int)
    }

    /// The songs around a song another device was playing.
    func contextTracks(_ item: MusicItem) async throws -> [Track] {
        // The list on the phone, when there is one: no request at all.
        if let known = TrackLoads.shared.known(item) { return known }
        switch item.kind {
        case .album: return try await albumTracks(item)
        case .playlist: return try await playlistTracks(id: item.id)
        case .liked: return try await likedSongs(pages: 10)
        case .artist: return []
        }
    }

    /// Hands a song to another device at the same spot.
    func playThere(_ device: SpotifyDevice, track: Track, positionMs: Int, context: MusicItem?) async throws {
        if Demo.on { return }
        var body: [String: Any] = ["position_ms": positionMs]
        if let context, context.kind == .album || context.kind == .playlist {
            body["context_uri"] = "spotify:\(context.kind.rawValue):\(context.id)"
            body["offset"] = ["uri": track.uri]
        } else {
            body["uris"] = [track.uri]
        }
        try await send("PUT", "/me/player/play?device_id=\(device.id)", body: body)
    }

    /// Pauses another device after taking its song over.
    /// One song's details, for showing what another device plays.
    func track(uri: String) async -> Track? {
        if Demo.on { return Demo.tracks("Elsewhere", count: 1).first }
        guard let id = uri.split(separator: ":").last, uri.hasPrefix("spotify:track:"),
              let t = try? await get("/tracks/\(id)") else { return nil }
        return Json.track(t)
    }

    /// Pauses or plays whatever device is playing now.
    /// `quietly`: on the way to playing here, where a device already stopped is fine.
    func setPlayingElsewhere(_ on: Bool, quietly: Bool = false) async {
        if Demo.on { return }
        let path = on ? "/me/player/play" : "/me/player/pause"
        if quietly { _ = try? await send("PUT", path) } else { await ask("PUT", path) }
    }

    /// What plays next on the device playing now: the songs you queued
    /// there first, then its playlist or album (Spotify mixes the two in one
    /// list, at most about 20).
    func upcomingQueue() async throws -> [Track] {
        if Demo.on { return [] }
        let reply = try await get("/me/player/queue")
        guard let items = reply["queue"] as? [Json.Dict] else { return [] }
        return items.compactMap { Json.track($0) }
    }

    /// Adds songs to the end of the queue on the device playing now (or the
    /// one named), in order. Tells how many got there.
    @discardableResult
    func addToQueueThere(_ tracks: [Track], device: SpotifyDevice? = nil) async -> Int {
        if Demo.on { return tracks.count }
        return await Self.oneByOne(tracks) { track in
            var path = "/me/player/queue?uri=\(track.uri.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? track.uri)"
            if let device { path += "&device_id=\(device.id)" }
            _ = try await self.send("POST", path)
        }
    }

    /// A device that just took over needs a moment before it takes a queue:
    /// the first refusal is waited out (nothing was added, so it may repeat).
    /// After that the rest stays unsent. It used to ask once for every song,
    /// all refused, and the songs were gone.
    static func oneByOne(_ tracks: [Track], waits: [Double] = [1, 2, 4], pause: (Double) async -> Void = { try? await Task.sleep(nanoseconds: UInt64($0 * 1_000_000_000)) },
                         send: (Track) async throws -> Void) async -> Int {
        var left = waits[...], sent = 0
        while sent < tracks.count {
            do { try await send(tracks[sent]); sent += 1 } catch WebError.noDevice {
                guard let wait = left.popFirst() else { return sent }
                await pause(wait)
            } catch { return sent }
        }
        return sent
    }

    /// Something you asked of another device. If it doesn't happen, you're told.
    private func ask(_ method: String, _ path: String) async {
        do { try await send(method, path) } catch {
            guard !(error is CancellationError) else { return }
            AppModel.current?.elsewhereRefused(error)
        }
    }

    /// Skips on whatever device is playing now.
    func skipElsewhere(next: Bool) async {
        if Demo.on { return }
        await ask("POST", next ? "/me/player/next" : "/me/player/previous")
    }

    /// Shuffle and repeat on the device playing now.
    func setModesElsewhere(shuffle: Bool? = nil, repeatMode: Int? = nil) async {
        if Demo.on { return }
        if let shuffle { await ask("PUT", "/me/player/shuffle?state=\(shuffle)") }
        if let repeatMode { await ask("PUT", "/me/player/repeat?state=\(["off", "context", "track"][max(0, min(2, repeatMode))])") }
    }

    /// The volume of the device playing now, 0–100.
    func setVolumeElsewhere(_ percent: Int) async {
        if Demo.on { return }
        await ask("PUT", "/me/player/volume?volume_percent=\(max(0, min(100, percent)))")
    }

    /// Moves the song playing on another device.
    func seekElsewhere(ms: Int, device: SpotifyDevice? = nil) async {
        if Demo.on { return }
        let path = "/me/player/seek?position_ms=\(max(0, ms))"
        // A named device: the app's own touch after a hand-over, not yours.
        if let device { _ = try? await send("PUT", path + "&device_id=\(device.id)") } else { await ask("PUT", path) }
    }

    func pauseThere(_ device: SpotifyDevice) async {
        if Demo.on { return }
        _ = try? await send("PUT", "/me/player/pause?device_id=\(device.id)")
    }
}
