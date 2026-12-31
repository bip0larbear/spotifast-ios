import XCTest
@testable import Spotifast

/// What counts as a pull that closes a page.
@MainActor final class PlayerPullTests: XCTestCase {
    func testAShortFlickIsNoTap() {
        let from = CGPoint(x: 100, y: 200)
        XCTAssertFalse(TouchWatch.isMove(from: from, to: CGPoint(x: 104, y: 207)), "a thumb always rolls a little")
        XCTAssertTrue(TouchWatch.isMove(from: from, to: CGPoint(x: 106, y: 234)))
    }

    /// A swipe up or down that starts on the timeline is the page's.
    func testWhoseATouchOnTheTimelineIs() {
        func flat(_ x: CGFloat, _ y: CGFloat, _ held: TimeInterval = 0.05) -> TouchAim { TouchAim.of(along: x, across: y, held: held) }
        XCTAssertEqual(flat(0, 0), .asking)
        XCTAssertEqual(flat(3, -5), .asking, "a thumb always rolls a little")
        XCTAssertEqual(flat(2, -9), .passing)
        XCTAssertEqual(flat(-4, 30), .passing)
        XCTAssertEqual(flat(-9, 2), .ours)
        XCTAssertEqual(flat(20, 22), .ours, "a slanted drag")
        XCTAssertEqual(flat(1, 9, 0.6), .ours, "held first")
        // Round the disc: along the ring is up and down at its left, sideways at its top.
        func ring(_ x: CGFloat, _ y: CGFloat, _ degrees: Double) -> TouchAim { TouchAim.of(CGSize(width: x, height: y), at: degrees, held: 0.05) }
        XCTAssertEqual(ring(0, -20, 180), .ours)
        XCTAssertEqual(ring(20, 0, 180), .passing)
        XCTAssertEqual(ring(0, 20, 270), .passing)
        XCTAssertEqual(ring(20, 0, 270), .ours)
    }

    func testWhatClosesAPage() {
        for (pulled, thrown, closes) in [(150.0, 150.0, true), (60, 420, true), (300, 900, true), (200, 190, true),
                                         // Too short, too slow, or on its way back up.
                                         (30, 900, false), (120, 160, false), (0, 0, false), (250, 60, false), (180, -200, false), (-90, -500, false)] {
            XCTAssertEqual(PullDown.closes(pulled: pulled, thrown: thrown), closes, "\(pulled), \(thrown)")
        }
        // Low on the smallest phone there are only some 110 points left.
        XCTAssertTrue(PullDown.closes(pulled: 90, thrown: 100, room: 112))
        XCTAssertFalse(PullDown.closes(pulled: 45, thrown: 60, room: 112))
        XCTAssertFalse(PullDown.closes(pulled: 90, thrown: 20, room: 112), "on its way back up")
        XCTAssertFalse(PullDown.closes(pulled: 120, thrown: 160, room: 500))
    }

    /// Where a touch began is asked once: a page a long pull scrolled back up isn't closed by it.
    func testATouchBeganWhereItBegan() {
        let page = PlayerPage(), low = CGPoint(x: 10, y: 20), other = CGPoint(x: 10, y: 21)
        XCTAssertFalse(page.beganAtTop(low, now: false))
        XCTAssertFalse(page.beganAtTop(low, now: true))
        XCTAssertTrue(page.beganAtTop(other, now: true))
        XCTAssertTrue(page.beganAtTop(other, now: false))
        XCTAssertFalse(page.moving)
    }
}
