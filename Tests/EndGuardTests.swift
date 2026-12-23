import XCTest
@testable import Spotifast

/// A song's end starts the next song exactly once: natural end, seeking to
/// the very end, past it, or into the last second can all report "ended"
/// more than once, and each repeat used to be able to start a song again.
final class EndGuardTests: XCTestCase {
    func testASongCutShortIsNotOver() {
        XCTAssertTrue(EndGuard.cutShort(heardMs: 60_000, durationMs: 200_000))
        XCTAssertFalse(EndGuard.cutShort(heardMs: 199_500, durationMs: 200_000))
        XCTAssertFalse(EndGuard.cutShort(heardMs: 60_000, durationMs: 0), "length unknown")
    }

    /// The player is done with a song some seconds before it is heard to the
    /// end: a jump back in that time has to open it again.
    func testASongReadToItsEndIsOverUntilItPlaysAgain() {
        var guardian = EndGuard()
        XCTAssertFalse(guardian.over("spotify:track:a"))
        XCTAssertFalse(guardian.over(""))
        _ = guardian.shouldMoveOn(after: "spotify:track:a")
        XCTAssertTrue(guardian.over("spotify:track:a"))
        XCTAssertFalse(guardian.over("spotify:track:b"))
        guardian.started()
        XCTAssertFalse(guardian.over("spotify:track:a"))
    }

    func testASongsEndMovesOnOnce() {
        var guardian = EndGuard()
        XCTAssertTrue(guardian.shouldMoveOn(after: "spotify:track:a"))
        XCTAssertFalse(guardian.shouldMoveOn(after: "spotify:track:a"), "a second end started the next song again")
        XCTAssertFalse(guardian.shouldMoveOn(after: "spotify:track:a"))
    }

    func testTheNextSongsEndStillMovesOn() {
        var guardian = EndGuard()
        _ = guardian.shouldMoveOn(after: "spotify:track:a")
        guardian.started()
        XCTAssertTrue(guardian.shouldMoveOn(after: "spotify:track:b"))
    }

    func testRepeatOneMovesOnEachTime() {
        var guardian = EndGuard()
        for round in 1...3 {
            XCTAssertTrue(guardian.shouldMoveOn(after: "spotify:track:a"), "round \(round)")
            XCTAssertFalse(guardian.shouldMoveOn(after: "spotify:track:a"))
            guardian.started()
        }
    }

    func testAnOldSongsLateEndDoesNotBlockTheNewOne() {
        var guardian = EndGuard()
        _ = guardian.shouldMoveOn(after: "spotify:track:a")
        guardian.started()
        // A different song's end before the new one plays still counts.
        XCTAssertTrue(guardian.shouldMoveOn(after: "spotify:track:b"))
    }
}
