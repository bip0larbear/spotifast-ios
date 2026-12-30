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

    /// iOS moves its bar by itself from what it was told: right at any speed,
    /// and told again as soon as it's wrong.
    func testAppleBarKeepsTheSongsTimeAtAnySpeed() {
        let start = Date(), later = start.addingTimeInterval(60)
        for speed in [0.5, 0.85, 1, 1.25, 2] {
            let told = SystemClock(uri: "a", ms: 10_000, rate: speed, at: start)
            let heard = 10_000 + 60_000 * speed
            XCTAssertEqual(told.shown(later), heard, accuracy: 1)
            XCTAssertFalse(told.isOff(uri: "a", ms: heard, rate: speed, now: later), "told again for nothing at \(speed)")
            XCTAssertTrue(told.isOff(uri: "a", ms: heard - 1500, rate: speed, now: later), "a stall left the bar ahead at \(speed)")
            XCTAssertTrue(told.isOff(uri: "b", ms: heard, rate: speed, now: later), "still the song before")
        }
        let playing = SystemClock(uri: "a", ms: 0, rate: 1, at: start)
        XCTAssertTrue(playing.isOff(uri: "a", ms: 0, rate: 0, now: start), "a song still loading must not run on")
        XCTAssertTrue(playing.isOff(uri: "a", ms: 0, rate: 1.5, now: start), "the bar kept the old speed")
        let paused = SystemClock(uri: "a", ms: 5000, rate: 0, at: start)
        XCTAssertFalse(paused.isOff(uri: "a", ms: 5000, rate: 0, now: later))
    }

    func testRepeatFollowsTheRequestAndCycles() {
        XCTAssertEqual(RemoteRules.repeatMode(requested: .all, current: 0), 1)
        XCTAssertEqual(RemoteRules.repeatMode(requested: .one, current: 1), 2)
        XCTAssertEqual(RemoteRules.repeatMode(requested: .off, current: 2), 0)
        XCTAssertEqual((0..<3).map { RemoteRules.repeatMode(requested: nil, current: $0) }, [1, 2, 0])
    }

    private func sound(_ speed: Double, _ reverb: Bool = false) -> SpeedPreset { SpeedPreset(name: "\(speed)\(reverb)", speed: speed, reverb: reverb) }

    func testTheCarHasYourPresetsAndNoOthers() {
        let row = RemoteRules.row([sound(1.1), sound(0.8), sound(1), sound(0.9)])
        XCTAssertEqual(RemoteRules.rates(current: 1, row: row), [0.8, 0.9, 1, 1.1])
        // Between two of them, the car still has to know where it is.
        XCTAssertEqual(RemoteRules.rates(current: 0.85, row: row), [0.8, 0.85, 0.9, 1, 1.1])
    }

    /// One preset or none: the button still does something.
    func testTheCarAlwaysHasSomewhereToGo() {
        XCTAssertEqual(RemoteRules.row([]).map(\.speed), SpeedChoice.usual)
        XCTAssertEqual(RemoteRules.row([sound(0.85, true)]).map(\.speed), [0.85, 1])
        XCTAssertEqual(RemoteRules.row([sound(1)]).map(\.speed), SpeedChoice.usual)
        XCTAssertEqual(RemoteRules.row([sound(1), sound(1, true)]).filter { $0.speed == 1 }.count, 2)
    }

    /// Pressed as the car does, from the list it was told: each of yours once
    /// round, with its reverb, whatever the car knows of it.
    func testTheCarsButtonGoesRoundYourPresets() {
        let sets: [[SpeedPreset]] = [[sound(0.8), sound(0.9), sound(1), sound(1.1)], [sound(0.85, true), sound(1), sound(1.25)],
                    [sound(1), sound(1, true), sound(1.25)], [sound(0.8), sound(0.8, true), sound(2, true)], [sound(1.3), sound(0.7, true)]]
        for presets in sets {
            let row = RemoteRules.row(presets)
            for stuck in [false, true] {
                var button = RateButton(), heard: [String] = []
                var speed: Double = row[0].speed, reverb: Bool = row[0].reverb, asks: Double = row[0].speed
                for _ in 0..<row.count {
                    let rates = RemoteRules.rates(current: speed, row: row), at = rates.firstIndex { abs($0 - speed) < 0.001 }!
                    // One that missed the change goes on asking for the same.
                    if !stuck || heard.isEmpty { asks = rates[(at + 1) % rates.count] }
                    (speed, reverb) = button.press(requested: RemoteRules.told(asks), speed: speed, reverb: reverb, row: row)
                    heard.append(SpeedChoice.name(speed, reverb: reverb))
                }
                let names: [String] = row.map { SpeedChoice.name($0.speed, reverb: $0.reverb) }
                let wanted: [String] = Array(names.dropFirst()) + [names[0]]
                XCTAssertEqual(heard, wanted, "stuck: \(stuck)")
            }
        }
    }

    func testAskedForASpeedOfItsOwnTheCarGetsIt() {
        let row = RemoteRules.row([sound(0.8), sound(1), sound(1.25), sound(1.5, true)])
        XCTAssertEqual(RemoteRules.pick(requested: 0.8, speed: 1, reverb: false, row: row).speed, 0.8)
        XCTAssertTrue(RemoteRules.pick(requested: 1.5, speed: 1, reverb: false, row: row).reverb)
        XCTAssertEqual(RemoteRules.pick(requested: 0.7, speed: 1, reverb: false, row: row).speed, 0.7)
        // Reverb turned on by hand stays; off a preset with reverb it goes.
        XCTAssertTrue(RemoteRules.pick(requested: 1.25, speed: 1, reverb: true, row: row).reverb)
        XCTAssertFalse(RemoteRules.pick(requested: 0.8, speed: 1.5, reverb: true, row: row).reverb)
        // From a speed that isn't a preset, the next one up.
        XCTAssertEqual(RemoteRules.pick(requested: 1, speed: 0.95, reverb: false, row: row).speed, 1)
    }
}
