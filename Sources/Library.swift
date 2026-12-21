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

    init() { Self.current = self }
    private var loadedFor: Date?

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
            return
        }
        if !force, let at = loadedFor, Date().timeIntervalSince(at) < 120 { return }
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
