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

/// The lyric lane follows the lines, and the art never zooms so
/// far the cover stops being recognisable.
final class LyricLaneTests: XCTestCase {
    func testLinesBecomeSpansThatLastUntilTheNextAndLeaveGaps() {
        let lines = [LyricLine(id: 0, ms: 10_000, text: "one"), LyricLine(id: 1, ms: 13_000, text: "two"),
                     LyricLine(id: 2, ms: 30_000, text: ""), LyricLine(id: 3, ms: 50_000, text: "three")]
        let spans = LyricSpan.from(lines, totalMs: 100_000)
        XCTAssertEqual(spans.map(\.text), ["one", "two", "three"])
        XCTAssertEqual(spans[0].end, 0.13, accuracy: 0.0001, "a line lasts until the next starts")
        XCTAssertEqual(spans[1].end, 0.21, accuracy: 0.0001, "never longer than 8 s, leaving a gap")
        XCTAssertEqual(spans[2].end, 0.58, accuracy: 0.0001)
        for (a, b) in zip(spans, spans.dropFirst()) { XCTAssertLessThanOrEqual(a.end, b.start, "spans overlap") }
        XCTAssertTrue(LyricSpan.from([LyricLine(id: 0, ms: nil, text: "plain")], totalMs: 1000).isEmpty, "unsynced lyrics show no lane")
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

final class LikedBatchTests: XCTestCase {
    func testLongListsAreCheckedFortyAtATimeWithoutRepeats() {
        let uris = (1...95).map { "spotify:track:t\($0)" } + ["spotify:track:t1"]
        let chunks = LikedCache.chunks(uris)
        XCTAssertEqual(chunks.count, 3)
        XCTAssertTrue(chunks.allSatisfy { $0.count <= 40 })
        XCTAssertEqual(chunks.flatMap { $0 }.count, 95, "a song was asked about twice")
    }
}

final class GapCauseTests: XCTestCase {
    func testGapsAreNamedByTheirLikelyCause() {
        let now = Date()
        XCTAssertEqual(GapCause.name(now: now, outputChanged: now.addingTimeInterval(-2), offlineSince: nil, reconnecting: false),
                       "headphones or audio output changed")
        XCTAssertEqual(GapCause.name(now: now, outputChanged: now.addingTimeInterval(-60), offlineSince: now, reconnecting: false),
                       "lost the connection")
        XCTAssertEqual(GapCause.name(now: now, outputChanged: nil, offlineSince: nil, reconnecting: false),
                       "the song downloaded too slowly")
    }
}

final class OutputIconTests: XCTestCase {
    func testBluetoothDevicesShowWhatTheyAre() {
        XCTAssertEqual(OutputDevice.bluetoothIcon("WH-1000XM5"), "headphones")
        XCTAssertEqual(OutputDevice.bluetoothIcon("My AirPods Pro"), "airpodspro")
        XCTAssertEqual(OutputDevice.bluetoothIcon("JBL Flip 6"), "hifispeaker.fill")
        XCTAssertEqual(OutputDevice.bluetoothIcon("Galaxy Buds2"), "headphones")
    }
}
