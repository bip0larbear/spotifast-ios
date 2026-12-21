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
