import SwiftUI

/// Words to finish what is being typed, under the search field. Made from
/// what's already here (the answer so far, your library, what you searched
/// before), so they ask Spotify for nothing.
enum SearchHints {
    static let most = 4

    static func plain(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespaces).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    /// A song's name without its "(feat. …)" and "- Remastered".
    static func short(_ name: String) -> String {
        var end = name.endIndex
        for mark in [" (", " [", " - "] { if let at = name.range(of: mark)?.lowerBound, at > name.startIndex { end = min(end, at) } }
        return String(name[..<end])
    }

    static func find(_ typed: String, in results: SearchResults, recents: [String] = [], library: [String] = []) -> [String] {
        let query = plain(typed)
        guard query.count > 1 else { return [] }
        let songs = results.tracks.flatMap { song -> [String] in
            let name = short(song.name), artist = song.artists.components(separatedBy: ", ").first ?? ""
            return artist.isEmpty ? [name] : ["\(name) \(artist)", "\(artist) \(name)"]
        }
        var seen: Set<String> = [query]
        return Array((recents + results.artists.map(\.name) + library + songs + results.albums.map { short($0.name) })
            .filter { plain($0).hasPrefix(query) && seen.insert(plain($0)).inserted }.prefix(most))
    }
}

/// Your own music, looked through on this device: at once, and with no signal.
/// Songs are those of Liked Songs and of every list opened here.
struct LibrarySearch: Sendable {
    struct Song: Sendable { let track: Track; let words: String }
    private(set) var songs: [Song] = []

    init(_ lists: [[Track]] = []) {
        var seen = Set<String>()
        for track in lists.joined() where seen.insert(track.uri).inserted {
            songs.append(Song(track: track, words: SearchHints.plain("\(track.name) \(track.artists) \(track.album)")))
        }
    }

    private static func terms(_ typed: String) -> [String] { SearchHints.plain(typed).split(separator: " ").map(String.init) }

    func songs(_ typed: String, most: Int = 50) -> [Track] {
        let terms = Self.terms(typed)
        guard !terms.isEmpty else { return [] }
        return songs.lazy.filter { song in terms.allSatisfy { song.words.contains($0) } }.prefix(most).map(\.track)
    }

    static func items(_ typed: String, in all: [MusicItem], most: Int = 20) -> [MusicItem] {
        let terms = Self.terms(typed)
        guard !terms.isEmpty else { return [] }
        return Array(all.lazy.filter { item in
            let words = SearchHints.plain(item.kind == .album ? "\(item.name) \(item.subtitle)" : item.name)
            return terms.allSatisfy { words.contains($0) }
        }.prefix(most))
    }
}

/// One suggestion: what was typed, then the rest of it paler.
struct HintRow: View {
    @Environment(\.theme) private var theme
    let hint: String
    let typed: String
    let pick: () -> Void

    var body: some View {
        let known = min(hint.count, typed.trimmingCharacters(in: .whitespaces).count)
        Button(action: pick) {
            HStack(spacing: 14) {
                Image(systemName: "magnifyingglass").accessibilityHidden(true).foregroundStyle(theme.dim)
                (Text(String(hint.prefix(known))).foregroundStyle(theme.text) + Text(String(hint.dropFirst(known))).foregroundStyle(theme.dim)).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16).frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(CleanTapStyle())
        .accessibilityLabel("Search for \(hint)").accessibilityIdentifier("searchHint")
    }
}
