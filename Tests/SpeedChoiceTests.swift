import XCTest
@testable import Spotifast

final class SpeedChoiceTests: XCTestCase {
    func testTheDialFollowsTheFingerAndStopsAtItsEnds() {
        XCTAssertEqual(SpeedChoice.dragged(from: 1, by: -SpeedChoice.gap * 4), 1.2, accuracy: 0.0001)
        XCTAssertEqual(SpeedChoice.dragged(from: 1, by: 2000), 0.25)
        XCTAssertEqual(SpeedChoice.dragged(from: 1, by: -2000), 2)
        XCTAssertEqual(SpeedChoice.nearest(1.234), 1.25, accuracy: 0.0001)
    }

    func testNames() {
        XCTAssertEqual([1, 1.1, 1.25, 2, 0.8].map(SpeedChoice.text), ["1", "1.1", "1.25", "2", "0.8"])
    }

    func testTheUsualSpeeds() {
        for talk in [true, false] {
            let speeds = SpeedChoice.usual(talk: talk)
            XCTAssertTrue(speeds.contains(1)); XCTAssertEqual(speeds, speeds.sorted()); XCTAssertEqual(speeds.count, 6)
        }
    }
}
