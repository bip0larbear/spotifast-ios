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

    /// At the edge of the Wi-Fi: back and forth changes nothing, one that lasts does.
    func testOnlyAConnectionThatLastsChangesTheQuality() {
        let now = Date()
        var c = SettledConnection()
        XCTAssertTrue(c.heard(pays: false, saves: false, now: now), "the first one counts at once")
        for i in 0..<5 {
            XCTAssertFalse(c.heard(pays: i % 2 == 0, saves: false, now: now.addingTimeInterval(Double(i) * 3)))
            XCTAssertFalse(c.settle(now: now.addingTimeInterval(Double(i) * 3 + 2)))
            XCTAssertFalse(c.pays)
        }
        XCTAssertFalse(c.settle(now: now.addingTimeInterval(21)))
        XCTAssertTrue(c.settle(now: now.addingTimeInterval(23)))
        XCTAssertTrue(c.pays)
        XCTAssertFalse(c.settle(now: now.addingTimeInterval(60)), "told once")
    }

    func testAPauseToldLateDoesNotStopTheMusic() {
        let now = Date()
        XCTAssertTrue(LatePause.ignore(userPaused: false, playAskedAt: now.addingTimeInterval(-0.3), now: now))
        XCTAssertFalse(LatePause.ignore(userPaused: true, playAskedAt: now.addingTimeInterval(-0.3), now: now), "a real pause")
        XCTAssertFalse(LatePause.ignore(userPaused: false, playAskedAt: now.addingTimeInterval(-30), now: now))
    }

    /// What Spotify never allows is asked for again a week later, not on every page.
    func testARefusalIsRemembered() {
        let store = UserDefaults(suiteName: "refused-test")!
        store.removePersistentDomain(forName: "refused-test")
        let now = Date()
        Refused.note("x", WebError.failed("Spotify is having trouble right now."), now: now, in: store)
        XCTAssertTrue(Refused.mayAsk("x", now: now, in: store), "a passing trouble isn't a no")
        Refused.note("x", WebError.failed(WebError.notAllowed + " Forbidden"), now: now, in: store)
        XCTAssertFalse(Refused.mayAsk("x", now: now.addingTimeInterval(3600), in: store))
        XCTAssertTrue(Refused.mayAsk("x", now: now.addingTimeInterval(8 * 86400), in: store))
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
