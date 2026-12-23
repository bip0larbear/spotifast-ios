import Foundation

/// The order a playlist or Liked Songs shows and plays in. Each list keeps
/// its own, on this phone; the playlist itself doesn't change.
enum ListSort: String, CaseIterable, Identifiable {
    case own, title, artist, album, shortest, longest, reversed
    var id: String { rawValue }

    var name: String {
        switch self {
        case .own: "Playlist order"
        case .title: "Title"
        case .artist: "Artist"
        case .album: "Album"
        case .shortest: "Shortest first"
        case .longest: "Longest first"
        case .reversed: "Bottom to top"
        }
    }

    static let key = "listSorts"

    static func saved(_ list: String, in defaults: UserDefaults = .standard) -> ListSort {
        ((defaults.dictionary(forKey: key) as? [String: String])?[list]).flatMap(ListSort.init) ?? .own
    }

    static func save(_ sort: ListSort, for list: String, in defaults: UserDefaults = .standard) {
        var all = defaults.dictionary(forKey: key) as? [String: String] ?? [:]
        all[list] = sort == .own ? nil : sort.rawValue
        defaults.set(all, forKey: key)
    }

    /// Ties keep the playlist's order, so an album's songs stay in theirs.
    func apply(_ tracks: [Track]) -> [Track] {
        switch self {
        case .own: return tracks
        case .reversed: return tracks.reversed()
        case .title: return Self.byName(tracks) { [$0.name] }
        case .artist: return Self.byName(tracks) { [$0.artists, $0.album] }
        case .album: return Self.byName(tracks) { [$0.album] }
        case .shortest: return Self.stable(tracks) { $0.durationMs < $1.durationMs }
        case .longest: return Self.stable(tracks) { $0.durationMs > $1.durationMs }
        }
    }

    /// Accents and capitals don't count; made once per song, as long lists
    /// compare each name many times.
    private static func byName(_ tracks: [Track], _ words: (Track) -> [String]) -> [Track] {
        let keys = tracks.map { words($0).map { $0.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) } }
        return tracks.indices.sorted { a, b in
            for (x, y) in zip(keys[a], keys[b]) where x != y { return x < y }
            return a < b
        }.map { tracks[$0] }
    }

    private static func stable(_ tracks: [Track], _ before: (Track, Track) -> Bool) -> [Track] {
        tracks.indices.sorted { a, b in
            if before(tracks[a], tracks[b]) { return true }
            if before(tracks[b], tracks[a]) { return false }
            return a < b
        }.map { tracks[$0] }
    }
}

/// Keeps the last sorted list, so a page redrawing doesn't sort again.
final class SortMemo {
    private var from: [Track] = []
    private var by = ListSort.own
    private var out: [Track] = []

    func sorted(_ tracks: [Track], by sort: ListSort) -> [Track] {
        guard sort != .own else { return tracks }
        if sort == by, from == tracks { return out }
        from = tracks; by = sort; out = sort.apply(tracks)
        return out
    }
}
