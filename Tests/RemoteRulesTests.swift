import MediaPlayer
import XCTest
@testable import Spotifast

/// Lock screen, Control Center and CarPlay buttons always end in the state
/// they show, and the car's speed button always changes the speed.
final class RemoteRulesTests: XCTestCase {
    func testShuffleTurnsOffFromTheCar() {
        // CarPlay cycles songs → albums → off. Each press must move it on.
        XCTAssertTrue(RemoteRules.shuffle(requested: .items, isOn: false))
        XCTAssertFalse(RemoteRules.shuffle(requested: .collections, isOn: true), "the car's next press left shuffle on")
        XCTAssertFalse(RemoteRules.shuffle(requested: .off, isOn: true))
        XCTAssertFalse(RemoteRules.shuffle(requested: .off, isOn: false))
        XCTAssertTrue(RemoteRules.shuffle(requested: .collections, isOn: false))
        // The same request twice changes nothing.
        XCTAssertTrue(RemoteRules.shuffle(requested: .items, isOn: true))
        // No kind given: a plain toggle, both ways.
        XCTAssertTrue(RemoteRules.shuffle(requested: nil, isOn: false))
        XCTAssertFalse(RemoteRules.shuffle(requested: nil, isOn: true))
    }

    func testRepeatFollowsTheRequestAndCycles() {
        XCTAssertEqual(RemoteRules.repeatMode(requested: .all, current: 0), 1)
        XCTAssertEqual(RemoteRules.repeatMode(requested: .one, current: 1), 2)
        XCTAssertEqual(RemoteRules.repeatMode(requested: .off, current: 2), 0)
        XCTAssertEqual((0..<3).map { RemoteRules.repeatMode(requested: nil, current: $0) }, [1, 2, 0])
    }

    func testTheCarsSpeedListHoldsTheSpeedPlaying() {
        let rates = RemoteRules.rates(current: 0.85, presets: [0.8, 1.1])
        XCTAssertTrue(rates.contains(0.85), "the car can't step from a speed it doesn't know")
        XCTAssertTrue(rates.contains(0.8) && rates.contains(1.1), "presets missing: \(rates)")
        XCTAssertEqual(rates, rates.sorted())
        XCTAssertEqual(rates.count, Set(rates).count)
        XCTAssertTrue(rates.allSatisfy { $0 >= 0.25 && $0 <= 2 })
    }

    func testTheCarsSpeedButtonAlwaysChangesTheSpeed() {
        let rates = RemoteRules.rates(current: 1, presets: [0.85])
        // A real choice is used as it is.
        XCTAssertEqual(RemoteRules.speed(requested: 1.25, current: 1, rates: rates), 1.25)
        // The speed already playing means the next one up...
        XCTAssertEqual(RemoteRules.speed(requested: 1, current: 1, rates: rates), 1.25)
        XCTAssertEqual(RemoteRules.speed(requested: 0.85, current: 0.85, rates: rates), 1)
        // ...and round to the slowest from the fastest.
        XCTAssertEqual(RemoteRules.speed(requested: 2, current: 2, rates: rates), rates.first)
        // Every press from every speed moves.
        for r in rates { XCTAssertNotEqual(RemoteRules.speed(requested: r, current: r, rates: rates), r) }
    }
}
