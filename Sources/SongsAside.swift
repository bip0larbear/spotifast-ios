import SwiftUI

/// Songs you've heard too much of: lists skip them for a month, then they're
/// back by themselves. Kept on this device; nothing changes on Spotify.
struct SongsAside: Equatable, Codable {
    static let key = "songsAside", days = 30
    struct Song: Equatable, Codable, Identifiable {
        let uri, name, artists: String
        let until: Date
        var id: String { uri }
    }
    private(set) var songs: [Song] = []

    static func saved(now: Date = Date()) -> SongsAside {
        var all = UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(SongsAside.self, from: $0) } ?? SongsAside()
        all.songs.removeAll { $0.until <= now }
        return all
    }

    func keep() {
        if songs.isEmpty { UserDefaults.standard.removeObject(forKey: Self.key) }
        else if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data, forKey: Self.key) }
    }

    func has(_ uri: String, now: Date = Date()) -> Bool {
        // Empty for most people: nothing to look through for each row.
        !songs.isEmpty && songs.contains { $0.uri == uri && $0.until > now }
    }

    mutating func put(_ track: Track, now: Date = Date()) {
        bringBack(track.uri)
        guard let until = Calendar.current.date(byAdding: .day, value: Self.days, to: now) else { return }
        songs.insert(Song(uri: track.uri, name: track.name, artists: track.artists, until: until), at: 0)
    }

    mutating func bringBack(_ uri: String) { songs.removeAll { $0.uri == uri } }

    /// The list without them. A song you tapped yourself plays; Play and
    /// Shuffle on a list go to the next one. A list of nothing else plays whole.
    func leftOut(of tracks: [Track], start: Int, picked: Bool) -> ([Track], Int) {
        guard !songs.isEmpty, tracks.indices.contains(start) else { return (tracks, start) }
        let away = Set(songs.filter { $0.until > Date() }.map(\.uri))
        var left: [Track] = [], at: Int?
        for (n, track) in tracks.enumerated() where !away.contains(track.uri) || picked && n == start {
            if n >= start, at == nil { at = left.count }
            left.append(track)
        }
        return left.isEmpty ? (tracks, start) : (left, at ?? 0)
    }
}

/// The same choice in every song menu.
struct AsideButton: View {
    @EnvironmentObject private var model: AppModel
    let track: Track

    var body: some View {
        if model.aside.has(track.uri) {
            Button { model.bringBack(track.uri) } label: { Label("Play it again in lists", systemImage: "arrow.uturn.backward") }
        } else {
            Button { model.setAside(track) } label: { Label("Set aside for \(SongsAside.days) days", systemImage: "archivebox") }
        }
    }
}

/// What's set aside, in Settings while there is any.
struct SongsAsideView: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel

    var body: some View {
        List {
            Section {
                ForEach(model.aside.songs) { song in
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(song.name).foregroundStyle(theme.text).lineLimit(1)
                            Text(song.artists).font(.subheadline).foregroundStyle(theme.dim).lineLimit(1)
                            Text("Back on \(song.until.formatted(.dateTime.day().month(.wide)))").font(.caption).foregroundStyle(theme.dim)
                        }
                        Spacer(minLength: 8)
                        Button("Bring back") { Haptics.tick(); model.bringBack(song.uri) }
                            .font(.subheadline.weight(.semibold)).buttonStyle(.borderless).tint(theme.switchOn)
                            .accessibilityLabel("Bring back \(song.name)").accessibilityIdentifier("bringBack")
                    }
                }
            } footer: {
                Text(model.aside.songs.isEmpty ? "Nothing is set aside. Hold a song, or tap its “…”, to set it aside." : "Lists skip these songs until then. Tap one yourself and it plays.")
            }
        }
        .navigationTitle("Songs set aside")
    }
}
