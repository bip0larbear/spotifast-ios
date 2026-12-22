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
    /// Counts each page's loads, so one that was stopped can't end a newer one.
    private var runs: [String: Int] = [:]
    /// Pages whose list (shown or saved) has every song.
    private var whole: Set<String> = []
    /// Pages whose last load failed, to try again when the signal is back.
    private var failed: [String: MusicItem] = [:]
    private var retriedAt = Date.distantPast

    /// Where the songs come from and are kept, replaced in tests.
    typealias Pages = @MainActor (MusicItem, @escaping SpotifyAPI.FirstPage) -> AsyncThrowingStream<[Track], Error>
    private let store: TrackStore
    init(store: TrackStore = .shared) { self.store = store }

    static func key(_ item: MusicItem) -> String { "\(item.kind.rawValue)-\(item.id)" }

    /// The page's songs are still arriving from Spotify, and what is shown is not the saved copy.
    func isGrowing(_ item: MusicItem) -> Bool {
        let key = Self.key(item)
        return loading.contains(key) && !fromCache.contains(key)
    }

    /// Shows the saved copy at once (if any), then loads a fresh one.
    /// `again`: Try again was tapped, so a load that is stuck is dropped.
    func load(_ item: MusicItem, api: SpotifyAPI, again: Bool = false) {
        if Demo.on { loadDemo(item, again: again); return }
        load(item, again: again) { api.trackPages($0, first: $1) }
    }

    func load(_ item: MusicItem, again: Bool = false, pages: @escaping Pages) {
        let key = Self.key(item)
        if again { tasks[key]?.cancel(); tasks[key] = nil }
        guard tasks[key] == nil else { return }
        errors[key] = nil
        failed[key] = nil
        if !whole.contains(key) {
            // A list cut short by an earlier failure is never treated as whole.
            if let saved = store.read(key) {
                lists[key] = saved
                whole.insert(key)
            } else if lists[key] == nil {
                // What came last time is better than an empty page.
                lists[key] = store.read(key + Self.part)
            }
        }
        if whole.contains(key) { fromCache.insert(key) } else { fromCache.remove(key) }
        loading.insert(key)
        let started = Date()
        let run = (runs[key] ?? 0) + 1
        runs[key] = run
        tasks[key] = Task { [weak self] in
            var fresh: [Track] = []
            var total: Int?
            var complete = false
            var unchanged = false
            var problem: String?
            do {
                let stream = pages(item) { [weak self] page, count in
                    guard let self, self.runs[key] == run else { return true }
                    self.lastFirstPage = Date().timeIntervalSince(started)
                    total = count
                    // Liked Songs is newest first: the same top and the same
                    // number of songs means nothing changed, so the other
                    // pages (dozens, in a big library) needn't load again.
                    unchanged = item.kind == .liked && self.whole.contains(key)
                        && Self.same(page, total: count, saved: self.lists[key] ?? [], savedTotal: self.store.total(key))
                    return !unchanged
                }
                for try await page in stream {
                    guard let self, self.runs[key] == run else { return }
                    fresh += page
                    // Every heart and tick goes by this list.
                    if item.kind == .liked { LikedCache.shared.list(page.map(\.uri), complete: false, started: started) }
                    // Never fewer songs than are already shown.
                    if !self.fromCache.contains(key), fresh.count >= self.lists[key]?.count ?? 0 {
                        self.lists[key] = fresh
                        // Songs that arrive after you pressed play join the queue.
                        AppModel.current?.appendLoaded(fresh, source: item)
                    }
                }
                complete = true
            } catch {
                problem = error.localizedDescription
            }
            // A stopped load ends its stream early: that isn't the whole list.
            guard let self, self.runs[key] == run, !Task.isCancelled else { return }
            if let problem {
                self.errors[key] = problem
                self.failed[key] = item
                if !self.whole.contains(key), fresh.count >= self.lists[key]?.count ?? 0, !fresh.isEmpty {
                    self.store.write(key + Self.part, fresh)
                }
            } else if complete {
                if !unchanged {
                    self.lists[key] = fresh
                    // Only a whole list is saved as one; a cut-short one would come back cut short.
                    self.store.write(key, fresh, total: total)
                    self.store.remove(key + Self.part)
                }
                self.whole.insert(key)
                if item.kind == .liked { LikedCache.shared.list((self.lists[key] ?? []).map(\.uri), complete: true, started: started) }
            }
            self.fromCache.remove(key)
            self.loading.remove(key)
            self.tasks[key] = nil
            AppModel.current?.finishLoading(source: item)
        }
    }

    private static let part = ".part"

    /// Whether Liked Songs still is what was saved, going by its first page.
    nonisolated static func same(_ first: [Track], total: Int?, saved: [Track], savedTotal: Int?) -> Bool {
        guard let total, total == savedTotal, !first.isEmpty, saved.count >= first.count else { return false }
        return first.map(\.uri) == saved.prefix(first.count).map(\.uri)
    }

    /// The signal is back: pages that failed load again by themselves.
    func retryFailed() {
        // The network changes often on the road: not at every change.
        guard !failed.isEmpty, Date().timeIntervalSince(retriedAt) > 30, let api = SpotifyAPI.current else { return }
        retriedAt = Date()
        for item in Array(failed.values) { load(item, api: api) }
    }

    /// Disconnected from Spotify: another account's songs must not show.
    func reset() {
        for task in tasks.values { task.cancel() }
        for key in runs.keys { runs[key]! += 1 }
        tasks = [:]; lists = [:]; loading = []; fromCache = []; errors = [:]; whole = []; failed = [:]
        store.removeAll()
    }

    private func loadDemo(_ item: MusicItem, again: Bool) {
        let key = Self.key(item)
        // -demoStuck: pages wait forever until Try again, for the tests.
        if !again, lists[key] == nil, ProcessInfo.processInfo.arguments.contains("-demoStuck") { loading.insert(key); return }
        loading.remove(key)
        // Liked Songs as big as a real library (about 550), for the scroll and memory tests.
        lists[key] = Demo.tracks(item.name, count: item.kind == .liked ? 600 : 60)
        whole.insert(key)
        if item.kind == .liked { LikedCache.shared.list(lists[key]!.map(\.uri), complete: true, started: Date()) }
    }

    /// Takes a song off a page you changed (removed from a playlist or Liked Songs).
    func remove(_ uri: String, from item: MusicItem) {
        let key = Self.key(item)
        guard var list = lists[key] else { return }
        let before = list.count
        list.removeAll { $0.uri == uri }
        lists[key] = list
        if whole.contains(key), !Demo.on { store.write(key, list, total: store.total(key).map { $0 - (before - list.count) }) }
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

/// Songs of pages already opened, kept on the phone so they show at once next
/// time, even with no signal. Not in Caches: iOS (or Clear cache) emptying
/// it left Liked Songs with nothing to show. Text only, well under 1 MB for
/// most lists.
final class TrackStore: @unchecked Sendable {
    static let shared: TrackStore = {
        let files = FileManager.default
        let store = TrackStore(folder: files.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Song lists", isDirectory: true),
                               movingFrom: files.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("songs", isDirectory: true))
        return store
    }()

    let folder: URL
    /// Writes in order, off the main thread.
    private let queue = DispatchQueue(label: "song-lists", qos: .utility)

    init(folder: URL, movingFrom old: URL? = nil) {
        self.folder = folder
        let files = FileManager.default
        try? files.createDirectory(at: folder.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let old, files.fileExists(atPath: old.path), !files.fileExists(atPath: folder.path) { try? files.moveItem(at: old, to: folder) }
        try? files.createDirectory(at: folder, withIntermediateDirectories: true)
        var unbacked = folder
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? unbacked.setResourceValues(values)
    }

    private func file(_ key: String) -> URL { folder.appendingPathComponent(key.replacingOccurrences(of: "/", with: "_") + ".json") }
    private func totalKey(_ key: String) -> String { "songTotal-\(folder.lastPathComponent)-\(key)" }

    func read(_ key: String) -> [Track]? {
        guard let data = try? Data(contentsOf: file(key)) else { return nil }
        return try? JSONDecoder().decode([Track].self, from: data)
    }

    /// How many songs Spotify said the list has (some, like local files, can't show).
    func total(_ key: String) -> Int? { UserDefaults.standard.object(forKey: totalKey(key)) as? Int }

    func write(_ key: String, _ tracks: [Track], total: Int? = nil) {
        UserDefaults.standard.set(total, forKey: totalKey(key))
        let url = file(key)
        queue.async { if let data = try? JSONEncoder().encode(tracks) { try? data.write(to: url, options: .atomic) } }
    }

    func remove(_ key: String) {
        let url = file(key)
        queue.async { try? FileManager.default.removeItem(at: url) }
    }

    func removeAll() {
        let folder = folder
        queue.async {
            for url in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] { try? FileManager.default.removeItem(at: url) }
        }
    }

    /// Lists not opened for two months go; Liked Songs always stays.
    func tidy() { Storage.removeOld(in: folder, days: 60, keeping: TrackLoads.key(.liked)) }

    /// Waits for the writes, for the tests.
    func settle() { queue.sync {} }
}
