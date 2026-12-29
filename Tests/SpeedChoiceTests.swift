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

    func testYourOwnTakesTheirPlace() throws {
        let six = SpeedChoice.usual(talk: false)
        XCTAssertEqual(SpeedChoice.placing(1.35, over: 1.5, in: six), [0.8, 0.9, 1, 1.1, 1.25, 1.35])
        XCTAssertEqual(SpeedChoice.placing(0.7, over: 1.5, in: six).first, 0.7, "not in order")
        XCTAssertEqual(SpeedChoice.placing(1.35, over: 1, in: six), six, "1 went away")
        XCTAssertEqual(SpeedChoice.placing(1.1, over: 1.5, in: six), six, "the same one twice")
        let store = try XCTUnwrap(UserDefaults(suiteName: "speedSpotsTest"))
        defer { store.removePersistentDomain(forName: "speedSpotsTest") }
        XCTAssertEqual(SpeedChoice.spots(talk: false, in: store), six)
        store.set([0.5, 1.0, 9.0], forKey: SpeedChoice.key(talk: false))
        XCTAssertEqual(SpeedChoice.spots(talk: false, in: store), six, "a broken list is used")
        store.set([1.5, 0.7, 1, 1.1, 1.25, 0.9], forKey: SpeedChoice.key(talk: false))
        XCTAssertEqual(SpeedChoice.spots(talk: false, in: store), [0.7, 0.9, 1, 1.1, 1.25, 1.5])
        XCTAssertEqual(SpeedChoice.spots(talk: true, in: store), SpeedChoice.usual(talk: true), "talk has its own")
    }

    func testTheUsualSpeeds() {
        for talk in [true, false] {
            let speeds = SpeedChoice.usual(talk: talk)
            XCTAssertTrue(speeds.contains(1)); XCTAssertEqual(speeds, speeds.sorted()); XCTAssertEqual(speeds.count, 6)
        }
    }
}
