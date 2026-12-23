import XCTest
@testable import Spotifast

/// Loading playlists and Liked Songs on a bad signal: what came is kept and
/// shown, a failure says so, and nothing waits forever.
@MainActor final class TrackLoadsTests: XCTestCase {
    private struct Dropped: LocalizedError { var errorDescription: String? { "The connection dropped. Try again." } }
    private let liked = MusicItem.liked
    private var key: String { TrackLoads.key(liked) }
    private var folder: URL!
    private var store: TrackStore!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("lists-\(UUID().uuidString)")
        store = TrackStore(folder: folder)
    }

    override func tearDown() async throws { try? FileManager.default.removeItem(at: folder) }

    private func songs(_ range: Range<Int>) -> [Track] {
        range.map { Track(uri: "spotify:track:\($0)", name: "Song \($0)", artists: "A", album: "B", durationMs: 1000, cover: nil) }
    }

    /// Pages of 50 as Spotify sends them; `failAfter` pages the signal drops.
    private func pages(_ all: [Track], failAfter: Int = .max, count: @escaping @MainActor () -> Void = {}) -> TrackLoads.Pages {
        { _, first in
            AsyncThrowingStream { out in
                Task { @MainActor in
                    for (n, start) in stride(from: 0, to: all.count, by: 50).enumerated() {
                        if n >= failAfter { return out.finish(throwing: Dropped()) }
                        count()
                        let page = Array(all[start..<min(all.count, start + 50)])
                        if n == 0, !first(page, all.count) { return out.finish() }
                        out.yield(page)
                    }
                    out.finish()
                }
            }
        }
    }

    private func wait(_ loads: TrackLoads) async {
        for _ in 0..<100 where loads.loading.contains(key) { try? await Task.sleep(nanoseconds: 20_000_000) }
        XCTAssertFalse(loads.loading.contains(key), "still loading")
        store.settle()
    }

    func testAFailureSaysSoAndTryAgainLoads() async {
        let loads = TrackLoads(store: store)
        loads.load(liked, pages: pages(songs(0..<120), failAfter: 0))
        await wait(loads)
        XCTAssertNil(loads.lists[key])
        XCTAssertEqual(loads.errors[key], "The connection dropped. Try again.")
        loads.load(liked, again: true, pages: pages(songs(0..<120)))
        await wait(loads)
        XCTAssertEqual(loads.lists[key]?.count, 120)
        XCTAssertNil(loads.errors[key])
    }

    func testSongsThatCameAreKeptForNextTime() async {
        let loads = TrackLoads(store: store)
        loads.load(liked, pages: pages(songs(0..<200), failAfter: 2))
        await wait(loads)
        XCTAssertEqual(loads.lists[key]?.count, 100)
        // The app was closed; no signal at all now.
        let later = TrackLoads(store: store)
        later.load(liked, pages: pages(songs(0..<200), failAfter: 0))
        XCTAssertEqual(later.lists[key]?.count, 100, "the songs that came weren't kept")
        await wait(later)
        XCTAssertNotNil(later.errors[key], "a cut-short list must say so")
        XCTAssertEqual(later.lists[key]?.count, 100)
    }

    func testTryAgainReplacesAStuckLoad() async {
        let loads = TrackLoads(store: store)
        loads.load(liked, pages: { _, _ in AsyncThrowingStream { _ in } })
        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertTrue(loads.loading.contains(key))
        loads.load(liked, again: true, pages: pages(songs(0..<60)))
        await wait(loads)
        XCTAssertEqual(loads.lists[key]?.count, 60, "the stopped load emptied or ended the new one")
    }

    func testUnchangedLikedSongsLoadOnlyTheFirstPage() async {
        let loads = TrackLoads(store: store)
        loads.load(liked, pages: pages(songs(0..<500)))
        await wait(loads)
        var asked = 0
        loads.load(liked, pages: pages(songs(0..<500), count: { asked += 1 }))
        await wait(loads)
        XCTAssertEqual(asked, 1)
        XCTAssertEqual(loads.lists[key]?.count, 500)
        // One more liked on another device: still one page.
        asked = 0
        loads.load(liked, pages: pages(songs(1000..<1001) + songs(0..<500), count: { asked += 1 }))
        await wait(loads)
        XCTAssertEqual(asked, 1)
        XCTAssertEqual(loads.lists[key]?.map(\.uri), (songs(1000..<1001) + songs(0..<500)).map(\.uri))
        // One unliked somewhere deep: every page is needed.
        loads.load(liked, pages: pages(songs(1000..<1001) + songs(0..<400) + songs(401..<500)))
        await wait(loads)
        XCTAssertEqual(loads.lists[key]?.count, 500)
        // Just loaded: opening the page again asks nothing.
        asked = 0
        loads.load(liked, maxAge: 120, pages: pages(songs(0..<10), count: { asked += 1 }))
        XCTAssertFalse(loads.loading.contains(key))
        XCTAssertEqual(asked, 0)
    }

    /// A list kept by a build from before the explicit marks is read whole
    /// once, however recent; a very long one isn't.
    func testAnOlderListGetsItsExplicitMarksOnce() async {
        for (count, whole) in [(200, true), (TrackLoads.remark + 50, false)] {
            let loads = TrackLoads(store: store)
            loads.load(liked, again: true, pages: pages(songs(0..<count)))
            await wait(loads)
            store.mark(key, false)
            var asked = 0
            loads.load(liked, maxAge: 120, pages: pages(songs(0..<count), count: { asked += 1 }))
            await wait(loads)
            XCTAssertEqual(asked, whole ? 4 : 0, "\(count) songs")
            asked = 0
            loads.load(liked, maxAge: 120, pages: pages(songs(0..<count), count: { asked += 1 }))
            await wait(loads)
            XCTAssertEqual(asked, 0, "read again though nothing changed")
        }
    }

    /// Spotify's version of a playlist says whether its songs changed.
    func testAPlaylistsVersionSaysWhetherToLoadIt() async {
        let loads = TrackLoads(store: store)
        let list = MusicItem(id: "p", kind: .playlist, name: "P", subtitle: "", cover: nil)
        let key = TrackLoads.key(list)
        func settle() async {
            for _ in 0..<100 where loads.loading.contains(key) { try? await Task.sleep(nanoseconds: 20_000_000) }
            store.settle()
        }
        func version(_ id: String, minutesAgo: Double = 0) -> TrackLoads.Version { .init(id: id, at: Date(timeIntervalSinceNow: -minutesAgo * 60)) }
        loads.load(list, version: version("one"), pages: pages(songs(0..<300)))
        await settle()
        XCTAssertEqual(loads.lists[key]?.count, 300)
        store.loaded(key, at: Date(timeIntervalSinceNow: -86_400))
        // Read yesterday, but Spotify just said it hasn't changed.
        var asked = 0
        loads.load(list, maxAge: 600, version: version("one"), pages: pages(songs(0..<300), count: { asked += 1 }))
        XCTAssertFalse(loads.loading.contains(key))
        XCTAssertEqual(asked, 0)
        // Said an hour ago: worth one look.
        loads.load(list, maxAge: 600, version: version("one", minutesAgo: 60), pages: pages(songs(0..<300), count: { asked += 1 }))
        await settle()
        XCTAssertEqual(asked, 1)
        // One song swapped far down: the first page and the number of songs look the same.
        store.loaded(key, at: Date(timeIntervalSinceNow: -86_400))
        let swapped = songs(0..<250) + songs(900..<901) + songs(251..<300)
        loads.load(list, maxAge: 600, version: version("two"), pages: pages(swapped))
        await settle()
        XCTAssertEqual(loads.lists[key]?.map(\.uri), swapped.map(\.uri))
        // Changed from here: asked again, whatever the version.
        store.loaded(key, at: nil)
        asked = 0
        loads.load(list, maxAge: 600, version: version("two"), pages: pages(swapped, count: { asked += 1 }))
        await settle()
        XCTAssertGreaterThan(asked, 0)
    }

    func testVersionsComeFromTheLibraryList() {
        XCTAssertEqual(Json.versions([["id": "a", "snapshot_id": "x"], ["id": "b"], ["id": "c", "snapshot_id": ""]]), ["a": "x"])
    }

    func testSearchAnswersAreKeptForAWhile() {
        let answers = SearchAnswers()
        let found = SearchResults(tracks: songs(0..<3))
        let now = Date()
        answers.keep(found, for: "Song ", now: now)
        XCTAssertEqual(answers.answer("song", now: now)?.tracks.count, 3)
        XCTAssertNil(answers.answer("son", now: now))
        XCTAssertNil(answers.answer("song", now: now.addingTimeInterval(3600)), "old answers must be asked again")
        for n in 0..<60 { answers.keep(found, for: "\(n)", now: now.addingTimeInterval(Double(n + 1))) }
        XCTAssertNil(answers.answer("song", now: now), "the oldest goes first")
        XCTAssertNotNil(answers.answer("59", now: now))
        answers.clear()
        XCTAssertNil(answers.answer("59", now: now))
    }

    func testSlowDownWaitsShortlyOrSaysSo() {
        XCTAssertEqual(SpotifyAPI.retryWait(asked: 3, attempt: 1, spent: 0), 3)
        XCTAssertNil(SpotifyAPI.retryWait(asked: 3600, attempt: 1, spent: 0), "asking early makes Spotify wait longer")
        XCTAssertNil(SpotifyAPI.retryWait(asked: 9, attempt: 3, spent: 20), "nobody should watch a spinner that long")
        XCTAssertNil(SpotifyAPI.retryWait(asked: 1, attempt: 4, spent: 5))
    }

    func testClosedByIOSSaysWhy() {
        XCTAssertEqual(CrashNotes.reason(memory: 1, frozen: 0, cpu: 0), "Closed by iOS: too much memory")
        XCTAssertNil(CrashNotes.reason(memory: 0, frozen: 0, cpu: 0))
    }
}
