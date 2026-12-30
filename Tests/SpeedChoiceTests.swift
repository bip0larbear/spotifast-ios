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

    private func own(_ speed: Double, _ reverb: Bool = false, _ name: String = "Mine") -> SpeedPreset { SpeedPreset(name: name, speed: speed, reverb: reverb) }

    /// One row: yours and the usual ones, nothing in it twice.
    func testTheRowHoldsYoursAndNothingTwice() {
        XCTAssertEqual(SpeedChoice.row([], talk: false).map(\.speed), SpeedChoice.usual(talk: false))
        XCTAssertEqual(SpeedChoice.row([], talk: true).map(\.speed), SpeedChoice.usual(talk: true))
        let row = SpeedChoice.row([own(1.25, false, "Nightcore"), own(0.85, true, "Slowed"), own(1.25, false, "Again")], talk: false)
        XCTAssertEqual(row.map(\.id), ["0.8", "0.85-reverb", "0.9", "1", "1.1", "1.25"])
        XCTAssertEqual(row.last?.preset?.name, "Nightcore")
        XCTAssertEqual(Set(row.map(\.id)).count, row.count)
        XCTAssertFalse(SpeedChoice.row([own(0.85, true)], talk: true).contains { $0.reverb }, "talk with an echo")
        let many = (0..<12).map { own(0.3 + Double($0) * 0.05, false, "\($0)") }
        let full = SpeedChoice.row(many, talk: false)
        XCTAssertEqual(full.count, SpeedChoice.room)
        XCTAssertTrue(full.contains { $0.speed == 1 }, "no way back to 1")
    }

    func testTheOneThatPlaysIsLit() {
        let row = SpeedChoice.row([own(1.25, true), own(0.7, true)], talk: false)
        XCTAssertEqual(SpeedChoice.picked(row, speed: 1.25, reverb: true)?.id, "1.25-reverb")
        XCTAssertEqual(SpeedChoice.picked(row, speed: 1.1, reverb: true)?.id, "1.1", "the speed is the same")
        XCTAssertNil(SpeedChoice.picked(row, speed: 0.7, reverb: false), "it has no echo now")
    }

    /// The numbers put in the row up to build 256 stay in it.
    func testNumbersOfYourOwnBecomePresets() throws {
        let store = try XCTUnwrap(UserDefaults(suiteName: "speedSpotsTest"))
        defer { store.removePersistentDomain(forName: "speedSpotsTest") }
        store.set([0.7, 0.9, 1, 1.1, 1.35, 9], forKey: "speedSpots")
        let all = SpeedChoice.moved(from: store, into: [own(0.7)])
        XCTAssertEqual(all.map(\.speed), [0.7, 1.35])
        XCTAssertEqual(all.last?.name, "1.35×")
        XCTAssertEqual(SpeedChoice.moved(from: store, into: all), all, "moved twice")
    }

    func testTheUsualSpeeds() {
        for talk in [true, false] {
            let speeds = SpeedChoice.usual(talk: talk)
            XCTAssertTrue(speeds.contains(1)); XCTAssertEqual(speeds, speeds.sorted()); XCTAssertEqual(speeds.count, 6)
        }
    }
}
