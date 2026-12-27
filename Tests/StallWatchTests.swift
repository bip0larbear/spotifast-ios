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
        XCTAssertEqual(LoadRule.next(slowFor: 45, tries: 0, givenUp: 0, waitingForKey: true), .wait, "Spotify holds back for up to 40 s")
        XCTAssertEqual(LoadRule.next(slowFor: 66, tries: 0, givenUp: 0, waitingForKey: true), .reconnect, "not forever")
    }

    func testAStuckSongIsRescuedSoonerAfterANetworkChange() {
        let now = Date()
        XCTAssertEqual(LoadRule.limit(tries: 0, movedAt: now.addingTimeInterval(-90), now: now), 6)
        XCTAssertEqual(LoadRule.limit(tries: 1, movedAt: now.addingTimeInterval(-90), now: now), 12, "a slow signal needs its time")
        XCTAssertEqual(LoadRule.limit(tries: 0, movedAt: now.addingTimeInterval(-400), now: now), 12)
        XCTAssertEqual(LoadRule.limit(tries: 0, movedAt: nil, now: now), 12)
        XCTAssertEqual(StallWatch.verdict(now: now, userPaused: false, playing: false, loading: true, lastProgress: now,
                                          loadingSince: now.addingTimeInterval(-7), lastRescue: .distantPast, busy: false, limit: 6), .stuckLoading)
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

/// The owner: a freeze left the reverb ringing by itself at night, the app
/// showing Play and the lock screen Pause.
final class SoundRestTests: XCTestCase {
    func testAStallDropsTheEchoOnceAndKeepsTheOutput() {
        XCTAssertEqual(SoundRest.step(running: true, echoDropped: false, quietFor: 0.1, stoppedFor: nil), .leave)
        XCTAssertEqual(SoundRest.step(running: true, echoDropped: false, quietFor: 0.4, stoppedFor: nil), .dropEcho)
        XCTAssertEqual(SoundRest.step(running: true, echoDropped: true, quietFor: 30, stoppedFor: nil), .leave,
                       "turned off while signing in again, iOS would suspend the app")
    }

    func testNothingPlayingTurnsTheOutputOff() {
        XCTAssertEqual(SoundRest.step(running: true, echoDropped: true, quietFor: 5, stoppedFor: 2), .turnOff, "the lock screen would go on showing Pause")
        XCTAssertEqual(SoundRest.step(running: true, echoDropped: false, quietFor: 0, stoppedFor: 2), .turnOff, "sound still waiting played on under a Play button")
        XCTAssertEqual(SoundRest.step(running: false, echoDropped: false, quietFor: 99, stoppedFor: 99), .leave)
    }

    func testPlayOnAnEndedSongStartsItOver() {
        XCTAssertEqual(SoundRest.start(atMs: 200_000, durationMs: 200_000), 0)
        XCTAssertEqual(SoundRest.start(atMs: 70_000, durationMs: 200_000), 70_000)
        XCTAssertEqual(SoundRest.start(atMs: 70_000, durationMs: 0), 70_000)
    }
}

/// The owner follows the words in bed: the buttons waited 5 seconds to go.
final class CanvasRestTests: XCTestCase {
    func testTheButtonsWaitAsLongAsChosen() {
        XCTAssertFalse(CanvasRest.isDue(alone: 29, after: CanvasRest.usual))
        XCTAssertTrue(CanvasRest.isDue(alone: 31, after: CanvasRest.usual))
        XCTAssertFalse(CanvasRest.isDue(alone: 86_400, after: 0), "never means never")
        XCTAssertEqual(Set(CanvasRest.choices.map(CanvasRest.name)).count, CanvasRest.choices.count)
        XCTAssertTrue(CanvasRest.choices.contains(CanvasRest.usual))
    }
}

final class WaitsTests: XCTestCase {
    func testTheMiddleWaitIsntSwayedByOneBadSignal() {
        XCTAssertNil(Waits.middle([]))
        XCTAssertEqual(Waits.middle([0.5, 60, 0.4]), 0.5)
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
