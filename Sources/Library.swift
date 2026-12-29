import Foundation

/// What Home and Library show: your playlists and what you played lately.
@MainActor
final class Library: ObservableObject {
    @Published var playlists: [MusicItem] = []
    @Published var albums: [MusicItem] = []
    @Published var artists: [MusicItem] = []
    @Published var sectionError: String?
    var sectionsLoaded = false
    /// What Spotify says you played, and when.
    @Published var recent: [Track] = []
    private(set) var recentAt: [String: Date] = [:]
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
        playlists = saved.playlists; recentAt = saved.recentAt ?? [:]; recent = saved.recent
        userName = saved.userName; userId = saved.userId
        loadedFor = saved.at
        versions = saved.versions ?? [:]
    }
    private var loadedFor: Date?
    private var versions: [String: String] = [:]

    /// A playlist's version as Spotify last listed it, and when that was.
    func version(_ item: MusicItem) -> TrackLoads.Version? {
        guard item.kind == .playlist, let at = loadedFor, let id = versions[item.id] else { return nil }
        return .init(id: id, at: at)
    }

    private struct Saved: Codable { var playlists: [MusicItem]; var recent: [Track]; var userName, userId: String; var at: Date; var versions: [String: String]?; var recentAt: [String: Date]? }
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
            // The versions are as old as the asking, not the answer.
            let asked = Date()
            let found = try await lists
            playlists = found.lists
            versions = found.versions
            let heard = try? await played
            recentAt = heard?.at ?? [:]
            recent = heard?.songs ?? []
            if userId.isEmpty, let me = try? await api.meWithId() { userName = me.name; userId = me.id }
            error = nil
            loadedFor = asked
            let saved = Saved(playlists: playlists, recent: recent, userName: userName, userId: userId, at: asked, versions: versions, recentAt: recentAt)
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
