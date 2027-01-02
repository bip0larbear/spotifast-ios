import SwiftUI

struct SearchView: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var api: SpotifyAPI
    @EnvironmentObject private var auth: SpotifyAuth
    @State private var text = ""
    @State private var results = SearchResults()
    @State private var searching = false
    @State private var error: String?
    @State private var kind = "Top"
    @AppStorage("recentSearches") private var recentRaw = ""
    /// Picked or sent off: the suggestions have done their job.
    @State private var chosen: String?
    @State private var yours = LibrarySearch()
    @State private var yourSongs: [Track] = []
    @EnvironmentObject private var library: Library
    private var recents: [String] { recentRaw.split(separator: "\n").map(String.init) }

    private let kinds = ["Top", "Your Library", "Songs", "Albums", "Artists", "Playlists"]

    var body: some View {
        PageStack {
            ScrollView {
                if !auth.connected {
                    Notice(text: "Connect your library in Settings to search.")
                } else if text.trimmingCharacters(in: .whitespaces).isEmpty {
                    let played = Self.artists(in: library.recent)
                    if recents.isEmpty, played.isEmpty {
                        Notice(text: "Search for songs, albums, artists and playlists.")
                    }
                    if !recents.isEmpty {
                        VStack(alignment: .leading, spacing: 0) {
                            HStack {
                                Text("Recent searches").font(.headline)
                                Spacer()
                                Button("Clear") { recentRaw = "" }.font(.subheadline)
                            }
                            .padding(16)
                            ForEach(recents, id: \.self) { term in
                                Button { chosen = term; text = term } label: {
                                    HStack(spacing: 14) {
                                        Image(systemName: "clock.arrow.circlepath").accessibilityHidden(true).foregroundStyle(theme.dim)
                                        Text(term)
                                        Spacer()
                                    }
                                    .padding(.leading, 16).padding(.trailing, 48).padding(.vertical, 10)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(CleanTapStyle())
                                .overlay(alignment: .trailing) {
                                    Button { recentRaw = recents.filter { $0 != term }.joined(separator: "\n") } label: {
                                        Image(systemName: "xmark").font(.footnote.weight(.semibold)).foregroundStyle(theme.dim).hitTarget()
                                    }
                                    .buttonStyle(CleanTapStyle())
                                    .padding(.trailing, 6)
                                    .accessibilityLabel("Remove \(term)")
                                    .accessibilityIdentifier("forget-\(term)")
                                }
                            }
                        }
                    }
                    // A start with one tap, from what's already on the phone.
                    if !played.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Artists you played").font(.headline).accessibilityAddTraits(.isHeader)
                            FlowLayout(spacing: 8) {
                                ForEach(played, id: \.self) { name in Chip(title: name) { chosen = name; text = name } }
                            }
                            .accessibilityElement(children: .contain)
                            .accessibilityIdentifier("playedArtists")
                        }
                        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                    }
                } else if let error {
                    Notice(text: error) { Task { await run() } }
                    // No answer from Spotify: your own music is still here.
                    if !yourItems.isEmpty || !yourSongs.isEmpty { heading("In your library"); yourRows }
                } else if searching && results.isEmpty {
                    hintRows
                    LoadingNotice { Task { await run() } }
                } else if results.isEmpty, yourItems.isEmpty, yourSongs.isEmpty {
                    Notice(text: "Nothing found for “\(text)”.")
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack { ForEach(kinds, id: \.self) { k in Chip(title: k, on: kind == k) { kind = k } } }
                                .padding(.horizontal, 16).padding(.vertical, 8)
                        }
                        switch kind {
                        case "Top":
                            hintRows
                            top
                        case "Your Library":
                            if yourItems.isEmpty, yourSongs.isEmpty {
                                Notice(text: "Nothing in your library for “\(text)”. Songs are found in Liked Songs and in playlists you’ve opened.")
                            } else { yourRows }
                        case "Songs": songRows(results.tracks)
                        case "Albums": itemRows(results.albums)
                        case "Artists": itemRows(results.artists)
                        default: itemRows(results.playlists)
                        }
                    }
                }
                // Room for the mini player and tab bar, so the last row can scroll clear of them.
                BarSpacer()
            }
            .background(alignment: .top) { if theme.litRoom { HomeWash().ignoresSafeArea() } }
            .pageBackground()
            .litBar(theme)
            .navigationTitle("Search")
            // As high as Home's and the Library's.
            .toolbarTitleDisplayMode(theme.home == .bands || theme.home == .now ? .inlineLarge : .automatic)
            .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: "What do you want to play?")
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .onSubmit(of: .search) { chosen = text; Task { await run(save: true) } }
            .task(id: text) {
                // Search as you type, after a short pause. One letter waits
                // longer: more are coming, and requests are few.
                // An answer already here shows at once.
                if let known = SearchAnswers.shared.answer(text) { show(known); return }
                try? await Task.sleep(for: .seconds(text.count < 3 ? 0.7 : 0.35))
                if !Task.isCancelled { await run() }
            }
            // Your own music is read once, when you start to type.
            .task(id: text.isEmpty) {
                guard !text.isEmpty else { yours = LibrarySearch(); return }
                // Saved albums and followed artists too, before Library was ever opened.
                Task { await library.loadSections(api: api) }
                let shown = [library.recent] + Array(TrackLoads.shared.lists.values)
                let all = await Task.detached(priority: .userInitiated) { LibrarySearch(TrackStore.shared.readAll() + shown) }.value
                guard !Task.isCancelled else { return }
                yours = all
                yourSongs = all.songs(text)
            }
            .onChange(of: text) {
                yourSongs = yours.songs(text)
                if text != chosen { chosen = nil }
            }
            .hiddenWhenTabAway()
            .navigationDestination(for: MusicItem.self) { ItemView(item: $0).cleanBack().modifier(OwnColours(item: $0)) }
        }
    }

    /// Each song's first artist, the latest first, without doubles. A name too
    /// long for one line of chips is left out.
    nonisolated static func artists(in songs: [Track], most: Int = 10) -> [String] {
        var seen = Set<String>(), out: [String] = []
        for song in songs {
            let name = song.artists.components(separatedBy: ", ").first?.trimmingCharacters(in: .whitespaces) ?? ""
            guard !name.isEmpty, name.count <= 28, seen.insert(name.lowercased()).inserted else { continue }
            out.append(name)
            if out.count == most { break }
        }
        return out
    }

    private var yourItems: [MusicItem] { LibrarySearch.items(text, in: [MusicItem.liked] + library.playlists + library.albums + library.artists) }

    @ViewBuilder private var yourRows: some View {
        itemRows(yourItems)
        songRows(yourSongs, of: yourSongs, from: "Your library")
    }

    @ViewBuilder private var hintRows: some View {
        if chosen != text {
            ForEach(SearchHints.find(text, in: results, recents: recents, library: library.artists.map(\.name) + library.playlists.map(\.name)), id: \.self) { hint in
                HintRow(hint: hint, typed: text) { chosen = hint; text = hint; Keyboard.hide() }
            }
        }
    }

    /// The best match first, then a few of each kind, each with the rest a
    /// tap away. All from the one answer: nothing more is asked.
    @ViewBuilder private var top: some View {
        let best = SearchTop.best(text, in: results)
        if let best {
            heading("Top result")
            Group {
                switch best {
                case .item(let item): itemRows([item])
                case .song(let track): songRows([track])
                }
            }
            .accessibilityIdentifier("topResult")
        }
        let songs = results.tracks.filter { best != .song($0) }
        if !songs.isEmpty {
            heading("Songs", more: results.tracks.count > 5)
            songRows(Array(songs.prefix(5)))
        }
        ForEach([("Artists", results.artists), ("Albums", results.albums), ("Playlists", results.playlists)], id: \.0) { name, all in
            let items = all.filter { best != .item($0) }
            if !items.isEmpty {
                heading(name, more: all.count > 3)
                itemRows(Array(items.prefix(3)))
            }
        }
    }

    private func heading(_ title: String, more: Bool = false) -> some View {
        HStack {
            Heading(title, big: false)
            Spacer(minLength: 0)
            if more {
                Button { kind = title } label: {
                    Text("See all").font(.subheadline.weight(.semibold)).foregroundStyle(theme.dim).hitTarget()
                }
                .buttonStyle(CleanTapStyle())
                .accessibilityLabel("See all \(title.lowercased())")
                .accessibilityIdentifier("all-\(title)")
            }
        }
        .frame(minHeight: 44)
        .padding(.horizontal, 16).padding(.top, 6)
    }

    /// Songs found; a tap plays from there on through all of them.
    private func songRows(_ tracks: [Track], of list: [Track]? = nil, from name: String = "Search") -> some View {
        let list = list ?? results.tracks
        return ForEach(Array(tracks.enumerated()), id: \.element.id) { row, track in
            Button {
                rememberTyped()
                model.play(tracks: list, start: list.firstIndex(of: track) ?? 0, from: name)
            } label: {
                TrackRow(track: track).padding(.horizontal, 16).padding(.vertical, theme.rows.gap).modifier(Striped(row: row))
            }
            .buttonStyle(CleanTapStyle())
        }
    }

    private func itemRows(_ items: [MusicItem]) -> some View {
        ForEach(Array(items.enumerated()), id: \.element.id) { row, item in
            NavigationLink(value: item) { ItemRow(item: item, row: row, small: true, more: true) }
            .buttonStyle(CleanTapStyle())
            .simultaneousGesture(TapGesture().onEnded { rememberTyped() })
            .itemMenu(item)
        }
    }

    /// A search is kept in Recent searches only once you press Search or open
    /// a result, so half-typed words don't fill the list.
    private func rememberTyped() {
        let query = text.trimmingCharacters(in: .whitespaces)
        if !query.isEmpty { remember(query) }
    }

    private func remember(_ query: String) {
        var list = recents.filter { $0.caseInsensitiveCompare(query) != .orderedSame }
        list.insert(query, at: 0)
        recentRaw = list.prefix(10).joined(separator: "\n")
    }

    private func show(_ found: SearchResults) {
        results = found
        error = nil
        searching = false
    }

    private func run(save: Bool = false) async {
        let query = text.trimmingCharacters(in: .whitespaces)
        guard auth.connected, !query.isEmpty else { return }
        if let known = SearchAnswers.shared.answer(query) {
            show(known)
            if save, !known.isEmpty { remember(query) }
            return
        }
        searching = true
        defer { searching = false }
        do {
            let asked = Date()
            let found = try await api.search(query)
            Waits.shared.note(.search, Date().timeIntervalSince(asked))
            SearchAnswers.shared.keep(found, for: query)
            if query == text.trimmingCharacters(in: .whitespaces) {
                results = found
                if save, !found.isEmpty { remember(query) }
                error = nil
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// The one result to put on top. Spotify ranks within each kind but not
/// between them: something named just what was typed wins (an artist first),
/// otherwise the first song.
enum SearchTop {
    enum Best: Equatable { case item(MusicItem), song(Track) }

    private static func plain(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespaces).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    static func best(_ typed: String, in results: SearchResults) -> Best? {
        let query = plain(typed)
        guard !query.isEmpty else { return nil }
        if let artist = results.artists.prefix(3).first(where: { plain($0.name) == query }) { return .item(artist) }
        if let song = results.tracks.first, plain(song.name) == query { return .song(song) }
        if let album = results.albums.prefix(3).first(where: { plain($0.name) == query }) { return .item(album) }
        if let song = results.tracks.first { return .song(song) }
        return (results.artists.first ?? results.albums.first ?? results.playlists.first).map { .item($0) }
    }
}

/// What Spotify answered lately, so deleting a letter, coming back to Search
/// or tapping a recent search shows it at once and asks nothing.
@MainActor final class SearchAnswers {
    static let shared = SearchAnswers()
    private var kept: [String: (found: SearchResults, at: Date)] = [:]
    private let most = 40, minutes = 10.0

    private func key(_ text: String) -> String { text.trimmingCharacters(in: .whitespaces).lowercased() }

    func answer(_ text: String, now: Date = Date()) -> SearchResults? {
        guard let one = kept[key(text)], now.timeIntervalSince(one.at) < minutes * 60 else { return nil }
        return one.found
    }

    func keep(_ found: SearchResults, for text: String, now: Date = Date()) {
        kept[key(text)] = (found, now)
        if kept.count > most, let oldest = kept.min(by: { $0.value.at < $1.value.at })?.key { kept[oldest] = nil }
    }

    func clear() { kept = [:] }
}
