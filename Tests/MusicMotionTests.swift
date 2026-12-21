import XCTest
@testable import Spotifast

/// Everything that moves with the music follows the playback speed: the Disc
/// spin, and the song position that drives the seek bars, waveform, arc,
/// playhead and lyrics.
final class MusicMotionTests: XCTestCase {
    func testPositionRunsAtThePlaybackSpeed() {
        for speed in [0.25, 0.5, 1, 1.5, 2] {
            let after = PlaybackClock.position(from: 10_000, since: 0.2, playing: true, speed: speed)
            XCTAssertEqual(after - 10_000, 200 * speed, accuracy: 0.001, "position at \(speed)×")
        }
    }

    func testPausedPositionStands() {
        XCTAssertEqual(PlaybackClock.position(from: 10_000, since: 0.2, playing: false, speed: 1.5), 10_000)
    }

    func testDiscSpinFollowsTheSpeed() {
        // One second of real time at each speed: the disc turns speed × 18°.
        for speed in [0.5, 1, 1.5, 2] {
            let start = 30_000.0
            let later = PlaybackClock.position(from: start, since: 0.25, playing: true, speed: speed)
            let turned = MusicMotion.discAngle(atMs: later) - MusicMotion.discAngle(atMs: start)
            XCTAssertEqual(turned, 0.25 * 18 * speed, accuracy: 0.001, "disc at \(speed)×")
        }
    }

    func testDiscStopsWhenPaused() {
        let start = 30_000.0
        let later = PlaybackClock.position(from: start, since: 0.25, playing: false, speed: 2)
        XCTAssertEqual(MusicMotion.discAngle(atMs: later), MusicMotion.discAngle(atMs: start))
    }

    func testDiscFollowsAScrub() {
        // Scrubbing ten seconds ahead turns the disc as ten seconds of song would.
        // The angle wraps at a full turn, so compare it as a turn.
        let turned = MusicMotion.discAngle(atMs: 40_000) - MusicMotion.discAngle(atMs: 30_000)
        XCTAssertEqual((turned.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360), 180, accuracy: 0.001)
    }
}
