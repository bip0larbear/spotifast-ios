import AVFoundation
import XCTest
@testable import Spotifast

/// The log of a day's use: survives closing the app, stays small, names nobody.
final class DayLogTests: XCTestCase {
    private var file: URL!
    override func setUp() { file = FileManager.default.temporaryDirectory.appendingPathComponent("log-\(UUID().uuidString).txt") }
    override func tearDown() { try? FileManager.default.removeItem(at: file) }

    func testLinesSurviveANewStart() {
        let first = DayLog(file: file)
        first.note("Skip", "0.40 s")
        XCTAssertFalse(first.text().isEmpty)
        let next = DayLog(file: file)
        next.note("Offline")
        let lines = next.text().split(separator: "\n")
        guard lines.count == 2 else { return XCTFail("\(lines)") }
        XCTAssertTrue(lines[0].hasSuffix("Skip: 0.40 s"), "\(lines)")
        XCTAssertTrue(lines[1].hasSuffix("Offline"), "\(lines)")
    }

    /// As over a day: opened many times, never losing a line.
    func testManyStartsKeepEveryLine() {
        for n in 0..<50 {
            let log = DayLog(file: file)
            log.forget()
            log.note("Start", "\(n)")
            XCTAssertEqual(log.text().filter { $0 == "\n" }.count, n + 1)
        }
    }

    func testLinksKeysAndAddressesStayOut() {
        let log = DayLog(file: file)
        log.note("Request failed", "http://10.0.0.7:8080/x?key=abcdefghijklmnopqrstuvwxyz0123\nspotify:track:4uLU6hMCjMI75M1A2tKUQC")
        let text = log.text()
        for secret in ["10.0.0.7", "abcdefghij", "4uLU6hMCjMI75M1A2tKUQC"] { XCTAssertFalse(text.contains(secret), text) }
        XCTAssertEqual(text.filter { $0 == "\n" }.count, 1, "one thing, one line")
    }

    func testAFullLogDropsTheOldest() {
        let log = DayLog(file: file, most: 4000)
        for n in 0..<400 { log.note("Line", "\(n)") }
        let text = log.text()
        XCTAssertLessThan(text.utf8.count, 4200)
        XCTAssertTrue(text.hasSuffix("Line: 399\n"))
        XCTAssertFalse(text.contains("Line: 0\n"))
    }

    func testLinesOlderThanAWeekGo() {
        let log = DayLog(file: file), now = Date()
        log.note("Old", at: now.addingTimeInterval(-10 * 86_400))
        log.note("New", at: now)
        log.forget(now: now)
        XCTAssertFalse(log.text().contains("Old"))
        XCTAssertTrue(log.text().hasSuffix("New\n"))
    }

    func testDetailNamesKindsOfDeviceOnly() {
        XCTAssertEqual(DeviceNotes.kind(.carAudio), "CarPlay")
        XCTAssertEqual(DeviceNotes.kind(.bluetoothA2DP), "Bluetooth")
        XCTAssertEqual(DeviceNotes.kind(AVAudioSession.Port(rawValue: "New kind")), "something else")
        XCTAssertEqual(DeviceNotes.reason(.oldDeviceUnavailable), "disconnected")
        XCTAssertEqual(DeviceNotes.reason(nil), "changed")
    }

    func testInterruptionsSayWhetherMusicMayGoOn() {
        let ended = AVAudioSession.InterruptionType.ended.rawValue
        XCTAssertEqual(DeviceNotes.interruption([AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.began.rawValue]), "began")
        XCTAssertEqual(DeviceNotes.interruption([AVAudioSessionInterruptionTypeKey: ended,
                                                 AVAudioSessionInterruptionOptionKey: AVAudioSession.InterruptionOptions.shouldResume.rawValue]), "over, music may go on")
        XCTAssertEqual(DeviceNotes.interruption([AVAudioSessionInterruptionTypeKey: ended]), "over, iOS says stay paused")
    }

    func testAHoleInTheBeatIsSleep() {
        let now = Date()
        XCTAssertNil(DeviceNotes.sleep(from: now, to: now.addingTimeInterval(2)))
        XCTAssertEqual(DeviceNotes.sleep(from: now, to: now.addingTimeInterval(90)), 90)
    }

    func testOffMeansNothingIsWritten() {
        let log = DayLog(file: file, on: false)
        log.note("Skip")
        XCTAssertEqual(log.text(), "")
    }

    func testAFreezeIsTimedAndAPauseIsNot() {
        var rule = FreezeRule()
        XCTAssertTrue(rule.tick())
        XCTAssertNil(rule.answered(), "answered at once")
        XCTAssertTrue(rule.tick())
        for _ in 0..<6 { XCTAssertFalse(rule.tick()) }
        XCTAssertEqual(rule.answered(), 3)
        // iOS paused the app after asking: no ticks went by.
        XCTAssertTrue(rule.tick())
        XCTAssertNil(rule.answered())
    }

    func testTheSharedFileHoldsTheSummaryAndTheLog() {
        let whole = DayReport(summary: "Skip: 0.4 s").whole(log: "a line")
        XCTAssertTrue(whole.hasPrefix("SUMMARY\nSkip: 0.4 s"))
        XCTAssertTrue(whole.contains("LOG\na line"))
    }
}
