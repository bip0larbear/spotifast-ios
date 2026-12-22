import Foundation

/// What Home and Library show: your playlists and what you played lately.
@MainActor
final class Library: ObservableObject {
    @Published var playlists: [MusicItem] = []
    @Published var albums: [MusicItem] = []
    @Published var artists: [MusicItem] = []
    @Published var sectionError: String?
    var sectionsLoaded = false
    @Published var recent: [Track] = []
    @Published var loading = false
    @Published var error: String?
    @Published var userName = ""
    var userId = ""

    /// Playlists you can add songs to: your own and collaborative ones.
    /// Lists saved by an older build don't know their owner, so they stay in.
    var editablePlaylists: [MusicItem] {
        playlists.filter { $0.ownerId == nil || userId.isEmpty || $0.ownerId == userId || $0.collaborative == true }
    }

    static weak var current: Library?

    init() {
        Self.current = self
        // Last time's playlists show at once, also with no signal.
        guard !Demo.on, let data = try? Data(contentsOf: Self.file), let saved = try? JSONDecoder().decode(Saved.self, from: data) else { return }
        playlists = saved.playlists; recent = saved.recent
        userName = saved.userName; userId = saved.userId
        loadedFor = saved.at
    }
    private var loadedFor: Date?

    private struct Saved: Codable { var playlists: [MusicItem]; var recent: [Track]; var userName, userId: String; var at: Date }
    /// Beside the song lists, so Disconnect removes it too.
    private static var file: URL { TrackStore.shared.folder.appendingPathComponent("library.json") }

    func load(api: SpotifyAPI, force: Bool = false) async {
        if Demo.on {
            playlists = Demo.playlists
            recent = Demo.tracks("Recent", count: 12)
            userName = "Demo"; userId = "demo"
            return
        }
        guard api.auth.connected else {
            playlists = []
            recent = []
            loadedFor = nil
            return
        }
        if !force, let at = loadedFor, !playlists.isEmpty, Date().timeIntervalSince(at) < 1800 { return }
        loading = true
        defer { loading = false }
        do {
            async let lists = api.myPlaylists()
            async let played = api.recentlyPlayed()
            playlists = try await lists
            recent = (try? await played) ?? []
            if userId.isEmpty, let me = try? await api.meWithId() { userName = me.name; userId = me.id }
            error = nil
            loadedFor = Date()
            let saved = Saved(playlists: playlists, recent: recent, userName: userName, userId: userId, at: Date())
            if let data = try? JSONEncoder().encode(saved) { try? data.write(to: Self.file, options: .atomic) }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

extension Library {
    /// Albums and artists load when the Library tab asks for them.
    func loadSections(api: SpotifyAPI, force: Bool = false) async {
        if Demo.on { albums = Demo.albums; artists = Demo.artists; sectionsLoaded = true; return }
        guard api.auth.connected, force || !sectionsLoaded else { return }
        sectionError = nil
        do {
            async let a = api.savedAlbums()
            async let b = api.followedArtists()
            albums = try await a
            artists = try await b
            sectionsLoaded = true
        } catch {
            sectionError = error.localizedDescription
        }
    }
}
