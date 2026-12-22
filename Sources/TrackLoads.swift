import Foundation

/// Loads playlists and Liked Songs for the whole app, not for one screen:
/// leaving the page while it loads does not stop it, so a playlist you
/// pressed play on still joins the queue in full.
@MainActor
final class TrackLoads: ObservableObject {
    static let shared = TrackLoads()

    /// The songs to show for each page, by `key(_:)`.
    @Published private(set) var lists: [String: [Track]] = [:]
    /// Pages still loading from Spotify.
    @Published private(set) var loading: Set<String> = []
    /// Pages showing the saved copy while a fresh one loads behind it.
    @Published private(set) var fromCache: Set<String> = []
    @Published private(set) var errors: [String: String] = [:]
    /// How long the last first page took, for Settings.
    @Published private(set) var lastFirstPage: TimeInterval?

    private var tasks: [String: Task<Void, Never>] = [:]
    /// Pages whose list (shown or saved) has every song.
    private var whole: Set<String> = []

    static func key(_ item: MusicItem) -> String { "\(item.kind.rawValue)-\(item.id)" }

    /// The page's songs are still arriving from Spotify, and what is shown is not the saved copy.
    func isGrowing(_ item: MusicItem) -> Bool {
        let key = Self.key(item)
        return loading.contains(key) && !fromCache.contains(key)
    }

    /// Shows the saved copy at once (if any), then loads a fresh one.
    func load(_ item: MusicItem, api: SpotifyAPI) {
        let key = Self.key(item)
        if Demo.on {
            // Liked Songs as big as a real library (about 550), for the scroll and memory tests.
            lists[key] = Demo.tracks(item.name, count: item.kind == .liked ? 600 : 60)
            whole.insert(key)
            if item.kind == .liked { LikedCache.shared.list(lists[key]!.map(\.uri), complete: true, started: Date()) }
            return
        }
        guard tasks[key] == nil else { return }
        errors[key] = nil
        if !whole.contains(key) {
            // A list cut short by an earlier failure is never treated as whole.
            if let saved = TrackCache.read(key) {
                lists[key] = saved
                whole.insert(key)
            } else {
                lists[key] = nil
            }
        }
        if whole.contains(key) { fromCache.insert(key) } else { fromCache.remove(key) }
        loading.insert(key)
        let started = Date()
        tasks[key] = Task { [weak self] in
            var fresh: [Track] = []
            var complete = false
            do {
                for try await page in api.trackPages(item) {
                    guard let self else { return }
                    if fresh.isEmpty { self.lastFirstPage = Date().timeIntervalSince(started) }
                    fresh += page
                    // Every heart and tick goes by this list.
                    if item.kind == .liked { LikedCache.shared.list(page.map(\.uri), complete: false, started: started) }
                    if !self.fromCache.contains(key) {
                        self.lists[key] = fresh
                        // Songs that arrive after you pressed play join the queue.
                        AppModel.current?.appendLoaded(fresh, source: item)
                    }
                }
                complete = true
            } catch {
                self?.errors[key] = error.localizedDescription
            }
            guard let self else { return }
            if complete {
                self.lists[key] = fresh
                self.whole.insert(key)
                if item.kind == .liked { LikedCache.shared.list(fresh.map(\.uri), complete: true, started: started) }
                // Only a whole list is saved; a cut-short one would come back cut short.
                TrackCache.write(key, fresh)
            }
            self.fromCache.remove(key)
            self.loading.remove(key)
            self.tasks[key] = nil
            AppModel.current?.finishLoading(source: item)
        }
    }

    /// Takes a song off a page you changed (removed from a playlist or Liked Songs).
    func remove(_ uri: String, from item: MusicItem) {
        let key = Self.key(item)
        guard var list = lists[key] else { return }
        list.removeAll { $0.uri == uri }
        lists[key] = list
        if whole.contains(key) { TrackCache.write(key, list) }
    }

    /// Waits until the page has songs to play (the saved copy or the first page).
    func firstSongs(_ item: MusicItem, api: SpotifyAPI) async -> [Track]? {
        let key = Self.key(item)
        if lists[key] == nil { load(item, api: api) }
        for _ in 0..<80 {
            if let list = lists[key], !list.isEmpty { return list }
            if errors[key] != nil, !loading.contains(key) { return nil }
            try? await Task.sleep(nanoseconds: 250_000_000)
        }
        return lists[key]
    }
}
