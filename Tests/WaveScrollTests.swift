import XCTest
@testable import Spotifast

/// SoundCloud's sliding waveform and drifting art.
final class WaveScrollTests: XCTestCase {
    func testDraggingTheWaveformLeftMovesOnAndRightGoesBack() {
        // 300 pt wide: the waveform is 900 pt for a 180 s song, so 5 pt a second.
        XCTAssertEqual(ScrubBar.scrolledTo(from: 60_000, drag: -50, width: 300, total: 180_000), 70_000, accuracy: 1)
        XCTAssertEqual(ScrubBar.scrolledTo(from: 60_000, drag: 50, width: 300, total: 180_000), 50_000, accuracy: 1)
    }

    func testDraggingNeverPassesEitherEnd() {
        XCTAssertEqual(ScrubBar.scrolledTo(from: 1_000, drag: 5_000, width: 300, total: 180_000), 0)
        XCTAssertEqual(ScrubBar.scrolledTo(from: 179_000, drag: -5_000, width: 300, total: 180_000), 180_000)
    }

    func testOnlyEmberSlidesAndDrifts() {
        for theme in Theme.builtIn {
            let ember = theme.id.hasPrefix("ember")
            XCTAssertEqual(theme.waveScroll, ember, theme.name)
            XCTAssertEqual(theme.artDrift, ember, theme.name)
            XCTAssertEqual(theme.waveBubbles, ember, theme.name)
        }
    }

    /// The plain waveform stays a choice of its own: sliding is an extra.
    func testTheFixedWaveformIsStillThere() {
        XCTAssertTrue(SeekBarStyle.allCases.contains(.mirror))
        XCTAssertTrue(Theme.builtIn.contains { $0.seekBar == .wave && !$0.waveScroll } || Theme.builtIn.contains { $0.seekBar == .mirror && !$0.waveScroll }
                      || !Theme.midnight.waveScroll)
    }
}
