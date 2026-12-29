import XCTest
@testable import Spotifast

/// Which lines of the lyrics are drawn: those near the screen, never a whole song.
final class LyricsNearTests: XCTestCase {
    private func near(_ sung: Int, pulled: CGFloat = 0, room: CGFloat = 600, count: Int = 150) -> ClosedRange<Int> {
        GlideLyrics.near(sung: sung, pulled: pulled, step: 60, room: room, count: count) { _ in nil }
    }

    func testAScreenfulEachWay() {
        let drawn = near(70)
        XCTAssertTrue(drawn.contains(60) && drawn.contains(80), "\(drawn)")
        XCTAssertLessThan(drawn.count, 30, "far more than fits")
    }

    func testTheEndsOfTheSong() {
        XCTAssertEqual(near(0).lowerBound, 0)
        XCTAssertTrue(near(149).contains(149))
        XCTAssertTrue(near(0, count: 1).contains(0))
        XCTAssertEqual(near(0, count: 0), 0...0)
    }

    /// Looking around: the lines under the finger, and the sung one to come back to.
    func testWhereYouLook() {
        XCTAssertTrue(near(70, pulled: 1800).contains(35))
        XCTAssertTrue(near(70, pulled: -1800).contains(105))
        XCTAssertTrue(near(70, pulled: 1800).contains(70))
        XCTAssertTrue(near(70, pulled: 90_000).contains(0))
    }

    func testAnOddSizeAsksForNoWonders() {
        XCTAssertLessThan(near(70, room: .greatestFiniteMagnitude).count, 151)
        XCTAssertTrue(near(70, room: 0).contains(70))
    }
}
