import MediaPlayer
import XCTest
@testable import Spotifast

/// Every button outside the app (lock screen, CarPlay, steering wheel,
/// Bluetooth) works again and again, not once: each press changes something,
/// and the system is told, as the car makes its next press from that.
@MainActor final class OutsideButtonTests: XCTestCase {
    private let center = MPNowPlayingInfoCenter.default(), commands = MPRemoteCommandCenter.shared()
    private var before: [String: Any]?
    private var model: AppModel!
    private var clock = Date()

    override func setUp() async throws {
        before = center.nowPlayingInfo
        model = AppModel(sample: ())
        model.presetList = SpeedPreset.builtIn
        model.speed = 1
    }
    override func tearDown() async throws { center.nowPlayingInfo = before; model = nil }

    private func told(_ key: String) -> Double? { center.nowPlayingInfo?[key] as? Double }
    private func press(_ button: OutsideButton) { clock += 1; model.press(button, now: clock) }
    private func there(playing: Bool = true) {
        model.elsewhere = Elsewhere(device: "Demo PC", uri: "spotify:track:x", positionMs: 60_000, durationMs: 200_000, playing: playing, at: Date(), track: nil)
    }

    /// The car's own way: the speed after the one it was told, from the list it was told.
    func testSpeedWorksEveryTime() {
        model.playing = true
        model.tellSystemAgain()
        var heard: [Double] = []
        for _ in 0..<20 {
            let list = commands.changePlaybackRateCommand.supportedPlaybackRates
            let now = NSNumber(value: Float(told(MPNowPlayingInfoPropertyDefaultPlaybackRate) ?? 0))
            guard let at = list.firstIndex(of: now) else { return XCTFail("the car can't find \(now) in \(list)") }
            let was = model.speed
            press(.speed(Double(list[(at + 1) % list.count].floatValue)))
            XCTAssertNotEqual(model.speed, was, "the press did nothing")
            heard.append(model.speed)
        }
        XCTAssertEqual(Set(heard), Set(model.presetList.map(\.speed)), "not your presets: \(heard)")
        // One more, while the car is on: it's in the round at once.
        let kept = UserDefaults.standard.object(forKey: "presetOrder")
        defer { UserDefaults.standard.set(kept, forKey: "presetOrder") }
        model.setSpeed(0.6, reverb: false); model.keepSound()
        XCTAssertTrue(commands.changePlaybackRateCommand.supportedPlaybackRates.contains(NSNumber(value: Float(0.6))), "the car doesn't know the new preset")
    }

    func testSpeedWorksFromACarThatAsksForTheSameAgain() {
        var heard: [Double] = []
        for _ in 0..<7 { press(.speed(1.25)); heard.append(model.speed) }
        XCTAssertEqual(heard, [1.25, 0.85, 1, 1.25, 0.85, 1, 1.25])
    }

    /// Another speed told as "normal" makes iOS take the song for winding forward.
    func testTheSpeedIsTheSongsNormalOne() {
        for speed in [0.85, 1, 1.15, 2] {
            model.playing = true
            model.setSpeed(speed); model.tellSystemAgain()
            XCTAssertEqual(told(MPNowPlayingInfoPropertyDefaultPlaybackRate) ?? 0, speed, accuracy: 0.0001)
            model.playing = false
            model.tellSystemAgain()
            XCTAssertEqual(told(MPNowPlayingInfoPropertyDefaultPlaybackRate) ?? 0, speed, accuracy: 0.0001, "paused, the car forgets the speed")
        }
    }

    func testHoldingWorksEveryTimeBothWays() {
        for next in [true, false] {
            for n in 0..<7 {
                let was = model.speed
                press(.hold(next: next, down: true)); press(.hold(next: next, down: false))
                XCTAssertNotEqual(model.speed, was, "hold \(n) did nothing")
            }
        }
        // From a speed that isn't a preset, past the last one.
        model.setSpeed(1.9)
        press(.hold(next: true, down: true))
        XCTAssertEqual(model.speed, 0.85)
    }

    func testShuffleWorksEveryTime() {
        let start = model.shuffle
        for n in 1...8 {
            // CarPlay goes from the kind it was told to the next.
            let shown = commands.changeShuffleModeCommand.currentShuffleType
            press(.shuffle(shown == .off ? .items : shown == .items ? .collections : .off))
            XCTAssertEqual(model.shuffle, start != (n % 2 == 1))
            XCTAssertEqual(commands.changeShuffleModeCommand.currentShuffleType, model.shuffle ? .items : .off)
        }
    }

    func testRepeatWorksEveryTime() {
        var heard: [Int] = []
        for _ in 0..<6 {
            let shown = commands.changeRepeatModeCommand.currentRepeatType
            press(.repeats(shown == .off ? .all : shown == .all ? .one : .off))
            heard.append(model.repeatMode)
            XCTAssertEqual(commands.changeRepeatModeCommand.currentRepeatType, RemoteRules.repeatType(model.repeatMode))
        }
        XCTAssertEqual(heard, [1, 2, 0, 1, 2, 0])
    }

    /// Working another device, the car was never told shuffle had changed.
    func testShuffleAndRepeatWorkEveryTimeOnAnotherDevice() {
        there()
        XCTAssertTrue(model.controlsElsewhere)
        testShuffleWorksEveryTime()
        testRepeatWorksEveryTime()
        XCTAssertEqual(model.elsewhere?.repeatMode, 0)
        press(.repeats(.one))
        XCTAssertEqual(model.elsewhere?.repeatMode, 2, "it went to this phone, not the device")
    }

    func testPlayAndPauseWorkEveryTime() {
        for _ in 0..<4 {
            model.playing = true
            press(.pause)
            XCTAssertFalse(model.playing)
            XCTAssertEqual(told(MPNowPlayingInfoPropertyPlaybackRate), 0)
        }
        there()
        for n in 1...6 {
            press(.playPause)
            XCTAssertEqual(model.elsewhere?.playing, n % 2 == 0)
            XCTAssertEqual(told(MPNowPlayingInfoPropertyPlaybackRate), n % 2 == 0 ? 1 : 0)
        }
        for on in [false, true, false, true] {
            press(on ? .play : .pause)
            XCTAssertEqual(model.elsewhere?.playing, on)
        }
    }

    func testNextAndPreviousWorkEveryTime() {
        XCTAssertGreaterThan(model.queue.count, 2)
        model.index = 0
        for n in 1..<min(5, model.queue.count) { press(.next); XCTAssertEqual(model.index, n) }
        let end = model.index
        for n in 1...end { model.positionMs = 0; press(.previous); XCTAssertEqual(model.index, end - n) }
        XCTAssertEqual(commands.nextTrackCommand.isEnabled, model.canNext)
    }

    /// One name for a song however often its title changes (lyrics), another for the next.
    func testASongKeepsItsNameForIOS() {
        func id() -> String? { center.nowPlayingInfo?[MPNowPlayingInfoPropertyExternalContentIdentifier] as? String }
        model.tellSystemAgain()
        let first = id()
        XCTAssertFalse(first?.isEmpty ?? true)
        model.title = "A line being sung"
        model.tellSystemAgain()
        XCTAssertEqual(id(), first)
        there()
        model.tellSystemAgain()
        XCTAssertEqual(id(), "spotify:track:x")
    }

    func testMovingInTheSongWorksEveryTime() {
        for ms in [10_000.0, 40_000, 5000, 40_000] {
            press(.move(ms: ms))
            XCTAssertEqual(model.positionMs, ms, accuracy: 1)
            XCTAssertEqual(told(MPNowPlayingInfoPropertyElapsedPlaybackTime) ?? 0, ms / 1000, accuracy: 0.01)
        }
    }
}
