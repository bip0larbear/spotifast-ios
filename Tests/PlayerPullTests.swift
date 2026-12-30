import XCTest
@testable import Spotifast

/// What counts as a pull that closes a page.
@MainActor final class PlayerPullTests: XCTestCase {
    func testAShortFlickIsNoTap() {
        let from = CGPoint(x: 100, y: 200)
        XCTAssertFalse(TouchWatch.isMove(from: from, to: CGPoint(x: 104, y: 207)), "a thumb always rolls a little")
        XCTAssertTrue(TouchWatch.isMove(from: from, to: CGPoint(x: 106, y: 234)))
    }

    func testWhatClosesAPage() {
        for (pulled, thrown, closes) in [(150.0, 150.0, true), (60, 420, true), (300, 900, true), (200, 190, true),
                                         // Too short, too slow, or on its way back up.
                                         (30, 900, false), (120, 160, false), (0, 0, false), (250, 60, false), (180, -200, false), (-90, -500, false)] {
            XCTAssertEqual(PullDown.closes(pulled: pulled, thrown: thrown), closes, "\(pulled), \(thrown)")
        }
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
