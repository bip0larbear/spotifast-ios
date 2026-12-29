import SwiftUI

/// Songs you've heard too much of: lists skip them for a month, then they're
/// back by themselves, or for good, and all of an artist's. Kept on this device; nothing changes on Spotify.
struct SongsAside: Equatable, Codable {
    static let key = "songsAside", days = 30
    struct Song: Equatable, Codable, Identifiable {
        let uri, name, artists: String
        let until: Date
        var id: String { uri }
        var forGood: Bool { until == .distantFuture }
    }
    private(set) var songs: [Song] = []
    /// Artists lists never play. Nil in what an older build saved.
    private(set) var artists: [ArtistRef]?
    var isEmpty: Bool { songs.isEmpty && (artists ?? []).isEmpty }
    var count: Int { songs.count + (artists ?? []).count }

    static func saved(now: Date = Date()) -> SongsAside {
        var all = UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(SongsAside.self, from: $0) } ?? SongsAside()
        all.songs.removeAll { $0.until <= now }
        return all
    }

    func keep() {
        if isEmpty { UserDefaults.standard.removeObject(forKey: Self.key) }
        else if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data, forKey: Self.key) }
    }

    func has(_ track: Track, now: Date = Date()) -> Bool {
        // Empty for most people: nothing to look through for each row.
        !isEmpty && (songs.contains { $0.uri == track.uri && $0.until > now } || track.artistList.contains { has(artist: $0.id) })
    }

    func has(artist id: String) -> Bool { artists?.contains { $0.id == id } == true }

    mutating func put(_ track: Track, forGood: Bool = false, now: Date = Date()) {
        songs.removeAll { $0.uri == track.uri }
        guard let until = forGood ? .distantFuture : Calendar.current.date(byAdding: .day, value: Self.days, to: now) else { return }
        songs.insert(Song(uri: track.uri, name: track.name, artists: track.artists, until: until), at: 0)
    }

    mutating func put(artist: ArtistRef) {
        bringBack(artist: artist.id)
        artists = [artist] + (artists ?? [])
    }

    mutating func bringBack(artist id: String) { artists?.removeAll { $0.id == id } }

    /// The song, and whoever on it kept it out.
    mutating func bringBack(_ track: Track) {
        bringBack(song: track.uri)
        track.artistList.forEach { bringBack(artist: $0.id) }
    }

    mutating func bringBack(song uri: String) { songs.removeAll { $0.uri == uri } }

    /// The list without them. A song you tapped yourself plays; Play and
    /// Shuffle on a list go to the next one. A list of nothing else plays whole.
    func leftOut(of tracks: [Track], start: Int, picked: Bool) -> ([Track], Int) {
        guard !isEmpty, tracks.indices.contains(start) else { return (tracks, start) }
        let away = Set(songs.filter { $0.until > Date() }.map(\.uri)), people = Set((artists ?? []).map(\.id))
        func isAway(_ track: Track) -> Bool {
            away.contains(track.uri) || !people.isEmpty && track.artistList.contains { people.contains($0.id) }
        }
        var left: [Track] = [], at: Int?
        for (n, track) in tracks.enumerated() where !isAway(track) || picked && n == start {
            if n >= start, at == nil { at = left.count }
            left.append(track)
        }
        return left.isEmpty ? (tracks, start) : (left, at ?? 0)
    }
}

/// How to leave a song out of lists.
enum AsideChoice: Hashable, Identifiable {
    case month, forGood, artist(ArtistRef)
    static func all(for track: Track) -> [AsideChoice] { [.month, .forGood] + track.artistList.map { .artist($0) } }
    var id: Self { self }
    var name: String {
        switch self {
        case .month: return "For \(SongsAside.days) days"
        case .forGood: return "Always"
        case .artist(let artist): return "Everything by \(artist.name)"
        }
    }
    var said: String {
        switch self {
        case .month: return "Lists skip it for \(SongsAside.days) days"
        case .forGood: return "Lists skip it from now on"
        case .artist(let artist): return "Lists skip \(artist.name) from now on"
        }
    }
}

/// The same choice in every song menu.
struct AsideButton: View {
    @EnvironmentObject private var model: AppModel
    let track: Track

    var body: some View {
        if model.aside.has(track) {
            Button { model.bringBack(track) } label: { Label("Play it again in lists", systemImage: "arrow.uturn.backward") }
        } else {
            Menu {
                ForEach(AsideChoice.all(for: track)) { choice in Button(choice.name) { model.setAside(track, choice) } }
            } label: { Label("Skip in lists", systemImage: "archivebox") }
        }
    }
}

/// The same for a whole artist, on their page.
struct ArtistAsideButton: View {
    @EnvironmentObject private var model: AppModel
    let artist: ArtistRef

    var body: some View {
        if model.aside.has(artist: artist.id) {
            Button { model.bringBack(artist: artist) } label: { Label("Play them again in lists", systemImage: "arrow.uturn.backward") }
        } else {
            Button { model.setAside(artist: artist) } label: { Label("Skip in lists", systemImage: "archivebox") }
        }
    }
}

/// The choice as a page of big rows, for sheet-style themes.
struct AsidePage: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    let track: Track
    let done: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("Skip in lists").font(.title3.weight(.bold)).foregroundStyle(theme.text).padding(.bottom, 8)
                ForEach(AsideChoice.all(for: track)) { choice in
                    Button { done(); model.setAside(track, choice) } label: {
                        Text(choice.name).font(.body).foregroundStyle(theme.text).frame(maxWidth: .infinity, minHeight: 56, alignment: .leading).contentShape(Rectangle())
                    }
                }
            }
            .padding(.horizontal, 20).padding(.top, 20)
        }
        .background(theme.background.ignoresSafeArea())
    }
}

/// What's set aside, in Settings while there is any.
struct SongsAsideView: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel

    var body: some View {
        List {
            Section {
                ForEach(model.aside.artists ?? []) { artist in
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(artist.name).foregroundStyle(theme.text).lineLimit(1)
                            Text("Everything by them").font(.subheadline).foregroundStyle(theme.dim)
                        }
                        Spacer(minLength: 8)
                        Button("Bring back") { Haptics.tick(); model.bringBack(artist: artist) }
                            .font(.subheadline.weight(.semibold)).buttonStyle(.borderless).tint(theme.switchOn)
                            .accessibilityLabel("Bring back \(artist.name)").accessibilityIdentifier("bringBackArtist")
                    }
                }
                ForEach(model.aside.songs) { song in
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(song.name).foregroundStyle(theme.text).lineLimit(1)
                            Text(song.artists).font(.subheadline).foregroundStyle(theme.dim).lineLimit(1)
                            Text(song.forGood ? "Always skipped" : "Back on \(song.until.formatted(.dateTime.day().month(.wide)))").font(.caption).foregroundStyle(theme.dim)
                        }
                        Spacer(minLength: 8)
                        Button("Bring back") { Haptics.tick(); model.bringBack(song: song.uri) }
                            .font(.subheadline.weight(.semibold)).buttonStyle(.borderless).tint(theme.switchOn)
                            .accessibilityLabel("Bring back \(song.name)").accessibilityIdentifier("bringBack")
                    }
                }
            } footer: {
                Text(model.aside.isEmpty ? "Nothing is skipped. Hold a song, or tap its “…”, and pick Skip in lists." : "Lists skip these. Tap a song yourself and it plays.")
            }
        }
        .navigationTitle("Skipped in lists")
    }
}
