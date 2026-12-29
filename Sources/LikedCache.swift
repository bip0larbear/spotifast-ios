import SwiftUI

/// Which songs are in Liked Songs: the one answer every heart and tick reads
/// (song rows, Now Playing, the mini player, menus, Save in), so they can't
/// disagree. It's the Liked Songs list on the phone that answers, with no
/// request and no signal needed; saving or unsaving anywhere updates it at
/// once. Only before that list has ever loaded is Spotify asked about the
/// song playing.
@MainActor
final class LikedCache: ObservableObject {
    static let shared = LikedCache(readSavedList: true)
    @Published private(set) var liked: [String: Bool] = [:]
    /// Songs in the Liked Songs list as last loaded (or as saved on the phone).
    @Published private(set) var listed: Set<String> = []
    /// The whole list was loaded from Spotify since the app started.
    private var listIsFresh = false
    /// When a song was saved or unsaved here, so a list that was already
    /// loading then doesn't bring back the old answer.
    private var changed: [String: Date] = [:]
    /// Songs seen playing from Liked Songs before the list has been loaded.
    private var vouched: Set<String> = []
    private var waiting: Set<String> = []
    private var asking: Set<String> = []
    private var flush: Task<Void, Never>?
    private var failures = 0
    /// Every liked song is known (loaded now or a moment ago), so a song
    /// not in it isn't liked: no heart needs a request.
    private var hasWhole = false
    private var listAskedAt = Date.distantPast
    /// Songs whose check didn't settle it (Spotify disagrees with the list,
    /// or couldn't be reached), and when to ask again. Without this every
    /// redraw of a heart asked again, enough for Spotify to refuse the app.
    private var rest: [String: Date] = [:]
    /// How long to leave those alone, in seconds.
    var restTime: TimeInterval = 300

    /// What to ask, replaced in tests. Nil: not signed in.
    var ask: @MainActor ([String]) async throws -> [String: Bool]? = { uris in
        guard let api = SpotifyAPI.current, api.auth.connected else { return nil }
        return try await api.likedMany(uris)
    }
    var loadList: @MainActor () -> Void = {
        guard let api = SpotifyAPI.current else { return }
        TrackLoads.shared.load(.liked, api: api, maxAge: 1800)
    }
    /// The waits before asking again after a failed check, in seconds.
    var retryWaits: [Double] = [2, 6, 20, 60]

    init(readSavedList: Bool = false) {
        guard readSavedList, !Demo.on else { return }
        let key = TrackLoads.key(.liked)
        Task { [weak self] in
            // Off the main thread: a big library is a big file.
            let (saved, whole, recent) = await Task.detached { () -> ([String]?, Bool, Bool) in
                let store = TrackStore.shared
                guard let list = store.read(key) else {
                    // Cut short last time: still, every song in it is saved.
                    return (store.read(key + TrackLoads.part)?.map(\.uri), false, false)
                }
                let age = store.loadedAt(key).map { Date().timeIntervalSince($0) } ?? .infinity
                return (list.map(\.uri), true, age < 1800)
            }.value
            guard let self, !self.listIsFresh, self.listed.isEmpty, let saved else { return }
            self.saved(whole: whole, recent: recent)
            self.listed = Set(saved).filter { self.changed[$0] == nil }
        }
    }

    /// Whether the song is saved; nil until known (and starts finding out).
    /// `fromLiked`: it's playing from Liked Songs, so it's saved unless it
    /// was unsaved since.
    /// `ask`: worth a request of its own while the list isn't here yet (the
    /// song playing or a menu, not every row that scrolls by).
    func isLiked(_ uri: String, fromLiked: Bool = false, ask: Bool = true) -> Bool? {
        if let known = liked[uri] { return known }
        needList()
        // Once the whole list is here, it decides.
        let vouch = fromLiked && !listIsFresh
        if vouch { vouched.insert(uri) }
        if listed.contains(uri) { return true }
        if hasWhole { return vouch }
        // Not in an old copy proves nothing (saved since, on another device):
        // the song playing is asked about, a row just shows no mark.
        if ask || Demo.on { want(uri) }
        return vouch ? true : nil
    }

    /// What the list saved on the phone can answer: "not saved" only when it's
    /// whole and was checked with Spotify a moment ago.
    func saved(whole: Bool, recent: Bool) { hasWhole = whole && recent }

    /// Has the list looked at again, at most every half hour (one request
    /// when nothing changed).
    private func needList() {
        guard !Demo.on, Date().timeIntervalSince(listAskedAt) > 1800 else { return }
        listAskedAt = Date()
        // Not while a view is being drawn.
        Task { [weak self] in self?.loadList() }
    }

    /// The same, waiting for the answer when it isn't known yet.
    func find(_ uri: String, fromLiked: Bool = false) async -> Bool? {
        if let known = isLiked(uri, fromLiked: fromLiked) { return known }
        guard let found = try? await ask([uri])?[uri] else { return nil }
        if liked[uri] == nil { liked[uri] = found }
        return liked[uri]
    }

    func want(_ uri: String) {
        guard uri.hasPrefix("spotify:track:"), liked[uri] == nil, !asking.contains(uri), !waiting.contains(uri) else { return }
        if let until = rest[uri], until > Date() { return }
        waiting.insert(uri)
        checkSoon()
    }

    /// Saved or unsaved here.
    func set(_ uri: String, _ value: Bool) {
        changed[uri] = Date()
        liked[uri] = value
        if value { listed.insert(uri) } else { listed.remove(uri); vouched.remove(uri) }
    }

    /// Songs of the Liked Songs list, as they arrive from Spotify.
    /// `complete`: that's all of them, so a song no longer there is asked about again.
    func list(_ uris: [String], complete: Bool, started: Date) {
        let current = uris.filter { (changed[$0] ?? .distantPast) < started }
        let new = current.filter { liked[$0] != true }
        if !new.isEmpty { liked.merge(new.map { ($0, true) }) { $1 } }
        if complete {
            listIsFresh = true
            hasWhole = !Demo.on
            vouched = []
            rest = [:]
            let all = Set(uris)
            let gone = listed.filter { !all.contains($0) && (changed[$0] ?? .distantPast) < started }
            listed = listed.subtracting(gone).union(current)
            for uri in gone { liked[uri] = false }
        } else if !listed.isSuperset(of: current) {
            listed.formUnion(current)
        }
    }

    /// Forgets everything, e.g. after signing out.
    func reset() {
        flush?.cancel(); flush = nil
        liked = [:]; listed = []; changed = [:]; vouched = []; waiting = []; asking = []; rest = [:]
        failures = 0; listIsFresh = false; hasWhole = false; listAskedAt = .distantPast
    }

    private func checkSoon(after seconds: Double = 0.15) {
        guard flush == nil else { return }
        flush = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            await self?.check()
        }
    }

    private func check() async {
        flush = nil
        let batch = Array(waiting)
        waiting = []
        asking.formUnion(batch)
        var failed: [String] = []
        for chunk in Self.chunks(batch) {
            let asked = Date()
            do {
                if let found = try await ask(chunk) {
                    for (uri, value) in found where (changed[uri] ?? .distantPast) < asked { learn(uri, value) }
                }
            } catch { failed += chunk }
            asking.subtract(chunk)
        }
        guard !failed.isEmpty else { failures = 0; return }
        // A weak signal: try again a few times instead of leaving the heart
        // empty for the whole song.
        guard failures < retryWaits.count else {
            failures = 0
            for uri in failed { rest[uri] = Date().addingTimeInterval(restTime) }
            return
        }
        waiting.formUnion(failed)
        checkSoon(after: retryWaits[failures])
        failures += 1
    }

    private func learn(_ uri: String, _ value: Bool) {
        if !value, listed.contains(uri) || vouched.contains(uri) {
            // The list decides, once it's here.
            rest[uri] = Date().addingTimeInterval(restTime)
            return
        }
        if liked[uri] != value { liked[uri] = value }
    }

    /// Batches of 40 and no more, and nothing asked twice: what the tests check.
    nonisolated static func chunks(_ uris: [String], size: Int = 40) -> [[String]] {
        let unique = Array(NSOrderedSet(array: uris)) as? [String] ?? uris
        return stride(from: 0, to: unique.count, by: size).map { Array(unique[$0..<min($0 + size, unique.count)]) }
    }
}

/// The saved tick (or heart, per theme) on a song row: shown only when the
/// song is saved, as Spotify; tapping it opens Save in.
struct SavedMark: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var cache = LikedCache.shared
    let track: Track
    /// On the Liked Songs page every song is saved: shown at once, no check,
    /// until it's unliked.
    var inLiked = false

    private var saved: Bool {
        if inLiked { return cache.liked[track.uri] ?? true }
        return cache.isLiked(track.uri, ask: false) == true
    }

    var body: some View {
        if saved {
            Button { Haptics.tick(); model.addTarget = track } label: {
                Image(systemName: theme.mark.symbol(true))
                    .font(.body)
                    .foregroundStyle(theme.switchOn)
                    .frame(width: 32, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(CleanTapStyle(pressedOpacity: 1))
            .accessibilityLabel("Saved. Change where it's saved")
            .accessibilityIdentifier("savedMark")
        }
    }
}

/// Like, or Remove from Liked Songs when it's already there, in a song's
/// touch-and-hold menu. Its own view, so it knows the answer when it opens.
struct LikeMenuButton: View {
    @Environment(\.theme) private var theme
    @ObservedObject private var cache = LikedCache.shared
    let uri: String
    let inLiked: Bool
    let like: () -> Void
    let remove: () -> Void

    var body: some View {
        if inLiked || cache.isLiked(uri) == true {
            Button(role: .destructive, action: remove) { Label("Remove from Liked Songs", systemImage: theme.mark.off) }
        } else {
            Button(action: like) { Label("Like", systemImage: theme.mark.symbol(false)) }
        }
    }
}
