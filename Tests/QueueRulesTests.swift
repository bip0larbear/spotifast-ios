import XCTest
@testable import Spotifast

/// Queued songs play once, like Spotify: never history, so going back skips them.
final class QueueRulesTests: XCTestCase {
    private let list = Demo.tracks("P", count: 5)       // the playlist
    private let mine = Demo.tracks("Mine", count: 2)    // songs you queued

    /// Playing playlist song 0, with your two songs next.
    private func start() -> QueueState {
        QueueState(tracks: [list[0]] + mine + Array(list[1...]), index: 0, userQueued: 2)
    }

    private func now(_ s: QueueState) -> String { s.tracks[s.index].uri }

    func testQueuedSongsPlayThenTheList() {
        var s = start()
        XCTAssertTrue(s.next(repeatAll: false)); XCTAssertEqual(now(s), mine[0].uri); XCTAssertTrue(s.nowQueued)
        XCTAssertTrue(s.next(repeatAll: false)); XCTAssertEqual(now(s), mine[1].uri)
        XCTAssertTrue(s.next(repeatAll: false)); XCTAssertEqual(now(s), list[1].uri); XCTAssertFalse(s.nowQueued)
        XCTAssertFalse(s.tracks.contains { $0.uri == mine[0].uri || $0.uri == mine[1].uri }, "queued songs stayed in history")
    }

    func testBackAfterQueuedSongsGoesToThePlaylist() {
        var s = start()
        _ = s.next(repeatAll: false); _ = s.next(repeatAll: false); _ = s.next(repeatAll: false)
        XCTAssertTrue(s.previous())
        XCTAssertEqual(now(s), list[0].uri, "back went to a queued song that already played")
    }

    func testBackFromAQueuedSongGoesToThePlaylistAndKeepsTheRestQueued() {
        var s = start()
        _ = s.next(repeatAll: false)                    // first queued song playing
        XCTAssertTrue(s.previous())
        XCTAssertEqual(now(s), list[0].uri)
        XCTAssertEqual(s.userQueued, 1)
        XCTAssertEqual(s.tracks[s.index + 1].uri, mine[1].uri, "the other queued song should still come next")
    }

    func testJumpingPastQueuedSongsDropsThem() {
        var s = start()
        s.jump(to: 4)                                   // playlist song 2
        XCTAssertEqual(now(s), list[2].uri)
        XCTAssertEqual(s.userQueued, 0)
        XCTAssertFalse(s.tracks.contains { $0.uri == mine[0].uri })
    }

    func testJumpingToTheSecondQueuedSongDropsTheFirst() {
        var s = start()
        s.jump(to: 2)
        XCTAssertEqual(now(s), mine[1].uri)
        XCTAssertTrue(s.nowQueued)
        XCTAssertFalse(s.tracks.contains { $0.uri == mine[0].uri })
    }

    func testRepeatAllStartsOverWithoutTheQueuedSongs() {
        var s = QueueState(tracks: [list[0], mine[0]], index: 0, userQueued: 1)
        _ = s.next(repeatAll: true)
        XCTAssertTrue(s.next(repeatAll: true))
        XCTAssertEqual(s.tracks.map(\.uri), [list[0].uri])
        XCTAssertEqual(s.index, 0)
    }
}
