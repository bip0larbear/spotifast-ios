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

    nonisolated static func key(_ item: MusicItem) -> String { "\(item.kind.rawValue)-\(item.id)" }

    /// The page's songs are still arriving from Spotify, and what is shown is not the saved copy.
    func isGrowing(_ item: MusicItem) -> Bool {
        let key = Self.key(item)
        return loading.contains(key) && !fromCache.contains(key)
    }

    /// Shows the saved copy at once (if any), then loads a fresh one.
    /// `again`: Try again was tapped, so a load that is stuck is dropped.
    /// `maxAge`: a list loaded from Spotify within this many seconds is
    /// shown as it is, with no request.
    func load(_ item: MusicItem, api: SpotifyAPI, again: Bool = false, maxAge: TimeInterval? = nil) {
        if Demo.on { loadDemo(item, again: again); return }
        load(item, again: again, maxAge: maxAge ?? (item.kind == .liked ? 120 : 600), version: Library.current?.version(item)) { api.trackPages($0, first: $1) }
    }

    /// Which songs a playlist holds, in a word from Spotify, and when it said so.
    struct Version { let id: String; let at: Date }

    /// `version`: as listed in your library. The songs kept are known to be
    /// right while it is the one they came with, and known to be old when not.
    func load(_ item: MusicItem, again: Bool = false, maxAge: TimeInterval = 0, version: Version? = nil, pages: @escaping Pages) {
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
        // Kept by a build from before the explicit marks: read whole once,
        // unless it is so long that this would take many requests.
        let unmarked = whole.contains(key) && !store.marked(key) && (lists[key]?.count ?? 0) <= Self.remark
        if !again, !unmarked, whole.contains(key), let at = store.loadedAt(key), Date().timeIntervalSince(at) < maxAge { return }
        let kept = store.version(key)
        if !again, !unmarked, whole.contains(key), store.loadedAt(key) != nil, let version, version.id == kept,
           Date().timeIntervalSince(version.at) < maxAge { return }
        // Changed somewhere the first page may not show: every page is needed.
        let moved = version != nil && kept != nil && version?.id != kept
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
                    let took = Date().timeIntervalSince(started)
                    self.lastFirstPage = took
                    Waits.shared.note(.list, took, self.whole.contains(key) ? "saved copy already showing" : "\(count ?? 0) songs")
                    total = count
                    // The same songs on top and the same number of them:
                    // the other pages (dozens, in a big library) needn't
                    // load again. Pulling the page down loads them all.
                    guard !again, !moved, !unmarked, self.whole.contains(key), let saved = self.lists[key],
                          let now = Self.merged(page, total: count, saved: saved, savedTotal: self.store.total(key),
                                                newestFirst: item.kind == .liked) else { return true }
                    unchanged = true
                    if now.count != saved.count {
                        self.lists[key] = now
                        self.store.write(key, now, total: count)
                    }
                    return false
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
                DayLog.note("List didn't load", problem)
                self.failed[key] = item
                if !self.whole.contains(key), fresh.count >= self.lists[key]?.count ?? 0, !fresh.isEmpty {
                    self.store.write(key + Self.part, fresh)
                }
            } else if complete {
                if !unchanged {
                    self.lists[key] = fresh
                    // Only a whole list is saved as one; a cut-short one would come back cut short.
                    self.store.write(key, fresh, total: total)
                    self.store.mark(key)
                    self.store.remove(key + Self.part)
                }
                self.whole.insert(key)
                self.store.loaded(key, at: started)
                // Listed before these songs were read, so at worst they're newer.
                if let version { self.store.setVersion(key, version.id) }
                if item.kind == .liked { LikedCache.shared.list((self.lists[key] ?? []).map(\.uri), complete: true, started: started) }
            }
            self.fromCache.remove(key)
            self.loading.remove(key)
            self.tasks[key] = nil
            AppModel.current?.finishLoading(source: item)
        }
    }

    /// Ten requests' worth of songs.
    nonisolated static let remark = 500

    /// What came of a list before it was cut short.
    nonisolated static let part = ".part"

    /// The whole list as it is now, going by its first page alone: the saved
    /// one, plus songs newly on top where the newest come first. Nil when
    /// that can't be told and every page is needed.
    nonisolated static func merged(_ first: [Track], total: Int?, saved: [Track], savedTotal: Int?, newestFirst: Bool) -> [Track]? {
        guard let total, let savedTotal else { return nil }
        let new = total - savedTotal
        guard new >= 0, new == 0 || newestFirst, new < first.count else { return nil }
        let rest = first.dropFirst(new).map(\.uri)
        guard rest == saved.prefix(rest.count).map(\.uri) else { return nil }
        return Array(first.prefix(new)) + saved
    }

    /// Every song of a page, if the phone has them all.
    func known(_ item: MusicItem) -> [Track]? {
        let key = Self.key(item)
        return whole.contains(key) ? lists[key] : store.read(key)
    }

    /// Changed from here: the next look asks Spotify, however recent the list.
    func changed(_ item: MusicItem) { store.loaded(Self.key(item), at: nil) }
    func changed(playlist id: String) { store.loaded("\(MusicItem.Kind.playlist.rawValue)-\(id)", at: nil) }

    /// The signal is back: pages that failed load again by themselves.
    func retryFailed() {
        // The network changes often on the road: not at every change.
        guard !failed.isEmpty, Date().timeIntervalSince(retriedAt) > 30, let api = SpotifyAPI.current else { return }
        retriedAt = Date()
        for item in Array(failed.values) { load(item, api: api) }
    }

    /// Disconnected from Spotify: another account's songs must not show.
    func reset() {
        SearchAnswers.shared.clear()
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
        guard var list = lists[key] ?? known(item) else { return }
        let before = list.count
        list.removeAll { $0.uri == uri }
        if lists[key] != nil { lists[key] = list }
        if whole.contains(key) || lists[key] == nil, !Demo.on { store.write(key, list, total: store.total(key).map { $0 - (before - list.count) }) }
    }

    /// The songs of a page, put in another order here and on Spotify.
    func reorder(_ item: MusicItem, _ tracks: [Track], version: String) {
        let key = Self.key(item)
        guard !tracks.isEmpty else { return }
        tasks[key]?.cancel(); tasks[key] = nil
        runs[key] = (runs[key] ?? 0) + 1
        loading.remove(key); fromCache.remove(key); errors[key] = nil
        lists[key] = tracks
        whole.insert(key)
        if Demo.on { return }
        store.write(key, tracks, total: tracks.count)
        store.mark(key)
        store.setVersion(key, version)
        store.loaded(key, at: Date())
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

    /// Every list kept, for searching your own music.
    func readAll() -> [[Track]] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).compactMap { url in
            (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode([Track].self, from: $0) }
        }
    }

    /// How many songs Spotify said the list has (some, like local files, can't show).
    func total(_ key: String) -> Int? { UserDefaults.standard.object(forKey: totalKey(key)) as? Int }

    private func ageKey(_ key: String) -> String { "songsAt-\(folder.lastPathComponent)-\(key)" }
    /// When the whole list last came from Spotify.
    func loadedAt(_ key: String) -> Date? { UserDefaults.standard.object(forKey: ageKey(key)) as? Date }
    func loaded(_ key: String, at date: Date?) { UserDefaults.standard.set(date, forKey: ageKey(key)) }

    private func versionKey(_ key: String) -> String { "songsVersion-\(folder.lastPathComponent)-\(key)" }
    /// The version Spotify gave the list when its songs were read.
    func version(_ key: String) -> String? { UserDefaults.standard.string(forKey: versionKey(key)) }
    func setVersion(_ key: String, _ version: String?) { UserDefaults.standard.set(version, forKey: versionKey(key)) }

    private func markKey(_ key: String) -> String { "songsMarked-\(folder.lastPathComponent)-\(key)" }
    /// The songs kept say which are explicit.
    func marked(_ key: String) -> Bool { UserDefaults.standard.bool(forKey: markKey(key)) }
    func mark(_ key: String, _ on: Bool = true) { UserDefaults.standard.set(on, forKey: markKey(key)) }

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
