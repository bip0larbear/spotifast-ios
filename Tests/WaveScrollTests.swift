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

/// The lyric marks on the waveform never touch, and the art never zooms so
/// far the cover stops being recognisable.
final class LyricBubbleTests: XCTestCase {
    func testMarksAreThinnedSoTheyNeverTouch() {
        let xs: [CGFloat] = [0, 4, 10, 16, 20, 40, 41, 70]
        let kept = LyricBubbles.spaced(xs)
        XCTAssertEqual(kept, [0, 3, 5, 7])
        for (a, b) in zip(kept, kept.dropFirst()) { XCTAssertGreaterThanOrEqual(xs[b] - xs[a], LyricBubbles.gap) }
    }

    func testArtZoomStaysGentle() {
        XCTAssertLessThanOrEqual(ArtDrift.maxZoom, 1.15)
        // The slide never shows past the edge of the zoomed picture.
        XCTAssertLessThanOrEqual(ArtDrift.maxShift * 2, CGFloat(ArtDrift.maxZoom - 1))
    }
}

/// Errors from the playback engine read as plain words, never raw.
final class PlainErrorTests: XCTestCase {
    func testEngineErrorsReadPlainly() {
        let raw = EngineError.Failed("Spotify Canvas: Invalid state { expected an entry to exist in data }")
        XCTAssertFalse(AppModel.plain(raw).contains("{"))
        XCTAssertFalse(AppModel.plain(raw).lowercased().contains("invalid state"))
        XCTAssertTrue(AppModel.plain(EngineError.Failed("Spotify lyrics timed out")).contains("too long"))
        XCTAssertFalse(AppModel.plain(EngineError.Failed("connect to 192.168.1.20:5000 refused")).contains("192.168"))
    }
}
