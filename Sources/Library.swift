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

    static weak var current: Library?

    init() { Self.current = self }
    private var loadedFor: Date?

    func load(api: SpotifyAPI, force: Bool = false) async {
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
            if userName.isEmpty { userName = (try? await api.me()) ?? "" }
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
