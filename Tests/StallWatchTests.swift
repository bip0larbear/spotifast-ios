import XCTest
@testable import Spotifast

/// A pause by the user must never be picked up again by the safety timer,
/// however long it lasts.
final class StallWatchTests: XCTestCase {
    private let now = Date()
    private func ago(_ s: TimeInterval) -> Date { now.addingTimeInterval(-s) }

    func testPausedIsNeverAStall() {
        for paused in [10.0, 21, 60, 600] {
            // Paused, with the engine's own "paused" event missing (still says playing).
            XCTAssertEqual(StallWatch.verdict(now: now, userPaused: true, playing: true, loading: false,
                                              lastProgress: ago(paused), loadingSince: nil,
                                              lastRescue: .distantPast, busy: false), .fine)
            // Paused while a song was still loading.
            XCTAssertEqual(StallWatch.verdict(now: now, userPaused: true, playing: false, loading: true,
                                              lastProgress: ago(paused), loadingSince: ago(paused),
                                              lastRescue: .distantPast, busy: false), .fine)
        }
    }

    func testPlayingButSilentIsAStall() {
        XCTAssertEqual(StallWatch.verdict(now: now, userPaused: false, playing: true, loading: false,
                                          lastProgress: ago(9), loadingSince: nil,
                                          lastRescue: .distantPast, busy: false), .silent)
        XCTAssertEqual(StallWatch.verdict(now: now, userPaused: false, playing: true, loading: false,
                                          lastProgress: ago(3), loadingSince: nil,
                                          lastRescue: .distantPast, busy: false), .fine)
    }

    func testLongLoadIsRetried() {
        XCTAssertEqual(StallWatch.verdict(now: now, userPaused: false, playing: false, loading: true,
                                          lastProgress: ago(30), loadingSince: ago(21),
                                          lastRescue: .distantPast, busy: false), .stuckLoading)
    }

    /// The owner: a song sat on a spinner. Never forever: a word after 5 s,
    /// a new connection after 12, then the next song, then a stop.
    func testAStuckSongIsTriedAfreshThenLeft() {
        XCTAssertEqual(LoadRule.next(slowFor: 13, tries: 0, givenUp: 0, waitingForKey: false), .reconnect)
        XCTAssertEqual(LoadRule.next(slowFor: 13, tries: 1, givenUp: 0, waitingForKey: false), .reconnect)
        XCTAssertEqual(LoadRule.next(slowFor: 13, tries: 2, givenUp: 0, waitingForKey: false), .skip)
        XCTAssertEqual(LoadRule.next(slowFor: 13, tries: 2, givenUp: 1, waitingForKey: false), .stop, "it must not skip through the whole queue")
        XCTAssertEqual(LoadRule.next(slowFor: 13, tries: 0, givenUp: 0, waitingForKey: true), .wait)
        XCTAssertEqual(LoadRule.next(slowFor: 26, tries: 0, givenUp: 0, waitingForKey: true), .reconnect, "not forever")
    }

    func testASlowSongSaysWhy() {
        XCTAssertNil(LoadRule.note(slowFor: 2, offline: true, connecting: true, waitingForKey: true))
        let notes = [LoadRule.note(slowFor: 6, offline: true, connecting: true, waitingForKey: false),
                     LoadRule.note(slowFor: 6, offline: false, connecting: true, waitingForKey: false),
                     LoadRule.note(slowFor: 6, offline: false, connecting: false, waitingForKey: true),
                     LoadRule.note(slowFor: 6, offline: false, connecting: false, waitingForKey: false)]
        XCTAssertEqual(Set(notes.compactMap { $0 }).count, 4)
    }

    func testStoppedIsNotAStall() {
        XCTAssertEqual(StallWatch.verdict(now: now, userPaused: false, playing: false, loading: false,
                                          lastProgress: ago(300), loadingSince: nil,
                                          lastRescue: .distantPast, busy: false), .fine)
    }
}

/// Calls, Siri and alarms: paused while they last, back on only when iOS says so.
final class InterruptionRuleTests: XCTestCase {
    func testNeverResumesDuringACall() {
        XCTAssertEqual(InterruptionRule.afterEnd(wasPlaying: true, iosSaysResume: true, callGoingOn: true), .waitForCallToEnd)
    }

    func testPausedBeforeStaysPaused() {
        XCTAssertEqual(InterruptionRule.afterEnd(wasPlaying: false, iosSaysResume: true, callGoingOn: false), .stayPaused)
    }

    func testOnlyWhenIOSSaysSo() {
        XCTAssertEqual(InterruptionRule.afterEnd(wasPlaying: true, iosSaysResume: false, callGoingOn: false), .stayPaused)
        XCTAssertEqual(InterruptionRule.afterEnd(wasPlaying: true, iosSaysResume: true, callGoingOn: false), .resume)
    }
}
