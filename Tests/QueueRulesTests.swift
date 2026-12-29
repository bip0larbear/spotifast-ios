import XCTest
@testable import Spotifast

/// Queued songs play once, like Spotify: never history, so going back skips them.
final class QueueRulesTests: XCTestCase {
    func testExplicitSongsAreLeftOut() throws {
        func song(_ n: Int, _ explicit: Bool) -> Track {
            Track(uri: "spotify:track:\(n)", name: "\(n)", artists: "", album: "", durationMs: 1, cover: nil, explicit: explicit ? true : nil)
        }
        let songs = [song(0, true), song(1, false), song(2, true), song(3, false), song(4, true)]
        func from(_ start: Int) throws -> String {
            let (list, at) = try XCTUnwrap(ExplicitRule.clean(songs, start: start))
            XCTAssertEqual(list.map(\.name), ["1", "3"])
            return list[at].name
        }
        XCTAssertEqual(try from(0), "1")
        XCTAssertEqual(try from(1), "1")
        XCTAssertEqual(try from(2), "3", "the next clean one")
        XCTAssertEqual(try from(3), "3")
        XCTAssertEqual(try from(4), "1", "none after it: from the top")
        XCTAssertNil(ExplicitRule.clean([song(0, true)], start: 0))
        XCTAssertNil(ExplicitRule.clean([], start: 0))
    }

    func testSongsSetAsideAreSkippedForAMonth() {
        func song(_ n: Int) -> Track { Track(uri: "spotify:track:\(n)", name: "\(n)", artists: "", album: "", durationMs: 1, cover: nil) }
        let songs = (0..<5).map(song), now = Date()
        var aside = SongsAside()
        XCTAssertEqual(aside.leftOut(of: songs, start: 2, picked: false).1, 2)
        aside.put(songs[0]); aside.put(songs[2]); aside.put(songs[2])
        XCTAssertEqual(aside.songs.count, 2)
        // Play for the whole list goes to the next one.
        var (list, at) = aside.leftOut(of: songs, start: 0, picked: false)
        XCTAssertEqual(list.map(\.name), ["1", "3", "4"]); XCTAssertEqual(list[at].name, "1")
        // One you tap yourself plays, and the other stays out.
        (list, at) = aside.leftOut(of: songs, start: 2, picked: true)
        XCTAssertEqual(list.map(\.name), ["1", "2", "3", "4"]); XCTAssertEqual(list[at].name, "2")
        // None left after it: from the top. Nothing else at all: it plays whole.
        aside.put(songs[4]); aside.put(songs[3])
        (list, at) = aside.leftOut(of: songs, start: 3, picked: false)
        XCTAssertEqual(list[at].name, "1")
        XCTAssertEqual(aside.leftOut(of: [songs[0]], start: 0, picked: false).0.count, 1)
        XCTAssertTrue(aside.has(songs[0].uri, now: now.addingTimeInterval(29 * 86_400)))
        XCTAssertFalse(aside.has(songs[0].uri, now: now.addingTimeInterval(32 * 86_400)), "back by itself")
        aside.bringBack(songs[0].uri)
        XCTAssertFalse(aside.has(songs[0].uri))
    }

    func testTheSleepTimerFadesOutAtItsEndOnly() {
        let now = Date()
        XCTAssertEqual(SleepFade.level(until: nil, now: now), 1)
        XCTAssertEqual(SleepFade.level(until: now.addingTimeInterval(600), now: now), 1)
        XCTAssertEqual(SleepFade.level(until: now.addingTimeInterval(SleepFade.seconds / 2), now: now), 0.25, accuracy: 0.001)
        XCTAssertEqual(SleepFade.level(until: now, now: now), 0)
        XCTAssertEqual(SleepFade.level(until: now.addingTimeInterval(-5), now: now), 0)
    }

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

    /// 22 Dec: a song taken for one sent from the PC replaced a playlist of
    /// 557 songs, with nothing next.
    func testASongHandedOverNeverLosesThePlaylist() {
        var s = QueueState(tracks: list, index: 1, userQueued: 0)
        XCTAssertTrue(s.take(list[3]))
        XCTAssertEqual(s.index, 3, "a song of the playlist: the playlist moves to it")
        XCTAssertEqual(s.tracks, list)
        XCTAssertTrue(s.take(list[0]))
        XCTAssertEqual(s.index, 0)

        XCTAssertTrue(s.take(mine[0]))
        XCTAssertEqual(now(s), mine[0].uri)
        XCTAssertTrue(s.next(repeatAll: false))
        XCTAssertEqual(now(s), list[1].uri, "the playlist must go on after it")
        XCTAssertEqual(s.tracks, list)

        var none = QueueState(tracks: [], index: 0, userQueued: 0)
        XCTAssertFalse(none.take(list[0]))
    }

    /// Header, queue, next button and the playlist's page all tell the same.
    @MainActor func testASongFromALinkLeavesNothingOfThePlaylistBehind() {
        let model = AppModel(sample: ())
        model.playingSource = .liked
        model.playingFrom = "Liked Songs"
        model.play(link: "spotify:track:x")
        XCTAssertNil(model.playingSource, "the playlist's page still shows as playing")
        XCTAssertEqual(model.playingFrom, "")
        model.handle(.track(uri: "spotify:track:x", title: "X", artist: "A", album: "B", durationMs: 1000, coverUrl: nil))
        XCTAssertEqual(model.queue.map(\.uri), ["spotify:track:x"])
        XCTAssertFalse(model.canNext)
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
