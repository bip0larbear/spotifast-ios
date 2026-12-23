import XCTest
@testable import Spotifast

/// Every heart and tick reads LikedCache, so these are the rules for all of
/// them: Now Playing, the mini player, song rows, menus and Save in.
@MainActor final class LikedCacheTests: XCTestCase {
    private let song = "spotify:track:one"
    private struct Offline: Error {}

    private func make(_ ask: @escaping @MainActor ([String]) async throws -> [String: Bool]?) -> LikedCache {
        let cache = LikedCache()
        cache.ask = ask
        cache.loadList = {}
        cache.retryWaits = [0.05, 0.05]
        return cache
    }

    private func wait(_ what: String, until done: () -> Bool) async {
        for _ in 0..<60 where !done() { try? await Task.sleep(nanoseconds: 50_000_000) }
        XCTAssertTrue(done(), what)
    }

    func testASongPlayingFromLikedSongsShowsSavedWithNoConnection() async {
        var asked = 0
        let cache = make { _ in asked += 1; throw Offline() }
        XCTAssertEqual(cache.isLiked(song, fromLiked: true), true, "empty heart while playing from Liked Songs")
        await wait("it never asked again") { asked >= 3 }
        XCTAssertEqual(cache.isLiked(song, fromLiked: true), true)
        XCTAssertNil(cache.isLiked("spotify:track:other"), "an unknown song was shown as saved or not")
    }

    func testAFailedCheckIsTriedAgain() async {
        var asked = 0
        let song = self.song
        let cache = make { _ in
            asked += 1
            if asked == 1 { throw Offline() }
            return [song: true]
        }
        XCTAssertNil(cache.isLiked(song))
        await wait("one failed check left the heart empty") { cache.liked[song] == true }
    }

    func testTheListWinsOverASingleCheck() async {
        var asked = 0, loads = 0
        let song = self.song
        let cache = make { _ in asked += 1; return [song: false] }
        cache.loadList = { loads += 1 }
        _ = cache.isLiked(song, fromLiked: true)
        await wait("the list wasn't loaded to settle it") { loads == 1 }
        XCTAssertEqual(cache.isLiked(song, fromLiked: true), true)
        cache.list([song], complete: true, started: Date())
        XCTAssertEqual(cache.isLiked(song), true)
    }

    func testASongGoneFromTheWholeListIsNoLongerSaved() async {
        let song = self.song
        let cache = make { _ in [song: false] }
        cache.list([song, "spotify:track:two"], complete: true, started: Date())
        cache.list(["spotify:track:two"], complete: true, started: Date())
        _ = cache.isLiked(song, fromLiked: true)
        await wait("a song unliked on another device still shows saved") { cache.liked[song] == false }
        XCTAssertEqual(cache.isLiked("spotify:track:two"), true)
    }

    func testUnlikingHereBeatsAListThatWasAlreadyLoading() {
        let cache = make { _ in nil }
        let started = Date().addingTimeInterval(-1)
        cache.set(song, false)
        cache.list([song], complete: true, started: started)
        XCTAssertEqual(cache.isLiked(song, fromLiked: true), false)
    }

    /// Every redraw of a heart reads `isLiked`. An answer that settles nothing
    /// used to be asked again each time, until Spotify refused the whole app
    /// (22 Dec: Liked Songs stopped loading).
    func testRedrawsNeverRepeatACheckThatSettlesNothing() async {
        var asked = 0
        let song = self.song
        let disagrees = make { _ in asked += 1; return [song: false] }
        for _ in 0..<20 {
            XCTAssertEqual(disagrees.isLiked(song, fromLiked: true), true)
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertEqual(asked, 1, "a check that disagrees with the list repeats at every redraw")

        asked = 0
        let offline = make { _ in asked += 1; throw Offline() }
        for _ in 0..<40 {
            _ = offline.isLiked(song)
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertEqual(asked, 3, "failed checks go on for as long as the song shows")
    }

    /// With the whole list on the phone, scrolling thousands of songs past
    /// asks Spotify nothing.
    func testHeartsNeedNoRequestsOnceTheListIsHere() async {
        var asked = 0
        let cache = make { _ in asked += 1; return [:] }
        cache.list([song], complete: true, started: Date())
        XCTAssertEqual(cache.isLiked(song), true)
        for n in 0..<500 { XCTAssertEqual(cache.isLiked("spotify:track:x\(n)"), false) }
        try? await Task.sleep(nanoseconds: 400_000_000)
        XCTAssertEqual(asked, 0)
    }

    /// Spotify refusing the app (22 Dec): a liked song missing from an old
    /// copy of the list showed a plus, as if it wasn't saved.
    func testAnOldCopyOfTheListNeverSaysNotSaved() {
        let cache = make { _ in throw Offline() }
        cache.saved(whole: true, recent: false)
        XCTAssertNil(cache.isLiked(song))
        XCTAssertNil(cache.isLiked("spotify:track:row", ask: false))
        XCTAssertEqual(cache.isLiked("spotify:track:playing", fromLiked: true), true)
        cache.saved(whole: true, recent: true)
        XCTAssertEqual(cache.isLiked("spotify:track:new"), false)
        for tick in [true, false] {
            XCTAssertFalse(["plus.circle", "heart"].contains(LikeIcon.symbol(nil, tick: tick)), "not known looks like not saved")
        }
    }

    func testSigningOutForgetsEverything() {
        let cache = make { _ in nil }
        cache.list([song], complete: true, started: Date())
        cache.reset()
        XCTAssertNil(cache.isLiked(song))
    }
}
