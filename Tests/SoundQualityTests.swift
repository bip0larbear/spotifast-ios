import XCTest
@testable import Spotifast

/// The sound quality picked in Settings, and what Automatic makes of a weak signal.
final class SoundQualityTests: XCTestCase {
    func testAPickedQualityIsKeptWhateverTheSignal() {
        let sizes: [SoundQuality: UInt32] = [.veryHigh: 320, .high: 160, .normal: 96]
        for (quality, kbps) in sizes {
            XCTAssertEqual(quality.kbps(weak: false, savesData: false), kbps)
            XCTAssertEqual(quality.kbps(weak: true, savesData: true), kbps)
        }
    }

    func testAutomaticStepsDownOnlyWhenItHelps() {
        XCTAssertEqual(SoundQuality.automatic.kbps(weak: false, savesData: false), 320)
        XCTAssertEqual(SoundQuality.automatic.kbps(weak: true, savesData: false), 160)
        XCTAssertEqual(SoundQuality.automatic.kbps(weak: false, savesData: true), 160)
    }

    func testNothingPickedIsTheBest() {
        let store = UserDefaults(suiteName: "quality-\(UUID().uuidString)")!
        XCTAssertEqual(SoundQuality.saved(SoundQuality.wifiKey, in: store), .veryHigh)
        store.set("160", forKey: SoundQuality.cellularKey)
        XCTAssertEqual(SoundQuality.saved(SoundQuality.cellularKey, in: store), .high)
        XCTAssertEqual(SoundQuality.saved(SoundQuality.wifiKey, in: store), .veryHigh)
    }

    func testAWeakSignalIsForgottenInTime() {
        let now = Date()
        var signal = SignalNote()
        signal.started(after: 1, now: now)
        XCTAssertFalse(signal.isWeak(now: now))
        signal.started(after: 8, now: now)
        XCTAssertTrue(signal.isWeak(now: now.addingTimeInterval(60)))
        XCTAssertFalse(signal.isWeak(now: now.addingTimeInterval(3600)))
        signal.ranDry(now: now)
        XCTAssertTrue(signal.isWeak(now: now))
        signal.connectionChanged()
        XCTAssertFalse(signal.isWeak(now: now))
    }
}
