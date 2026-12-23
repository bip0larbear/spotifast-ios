import XCTest
@testable import Spotifast

/// Everything that moves with the music goes by the song really moving on:
/// it follows the speed, stands still while loading, and stops on pause.
final class MusicMotionTests: XCTestCase {
    /// Turns the disc at 60 frames a second for `seconds`; the angle at each frame.
    private func run(_ spin: DiscSpin, from start: Date, seconds: Double, moving: Bool, speed: Double = 1) -> [Double] {
        (0...Int(seconds * 60)).map { spin.turn(to: start.addingTimeInterval(Double($0) / 60), moving: moving, speed: speed) }
    }

    /// The owner: a video at the song's own 1.5× was jarring.
    func testCanvasOnlyLeansTowardsTheSpeed() {
        for speed in [1.05, 1.25, 1.5, 2] { XCTAssertEqual(CanvasStore.rate(speed: speed), 1.15, "\(speed)×") }
        for speed in [0.5, 0.75, 0.95] { XCTAssertEqual(CanvasStore.rate(speed: speed), 0.85, "\(speed)×") }
        XCTAssertEqual(CanvasStore.rate(speed: 1), 1)
    }

    func testTheDiscTurnsAtTheSongsSpeed() {
        for speed in [0.5, 1, 1.5, 2] {
            let spin = DiscSpin(), t = Date()
            _ = run(spin, from: t, seconds: 3, moving: true, speed: speed)
            let turned = run(spin, from: t.addingTimeInterval(3), seconds: 1, moving: true, speed: speed)
            XCTAssertEqual(turned.last! - turned.first!, 18 * speed, accuracy: 0.1, "disc at \(speed)×")
        }
    }

    /// The owner: the disc twitched while a song marked as playing wasn't
    /// moving yet.
    func testTheDiscStandsStillUntilTheSongMoves() {
        let clock = PlaybackClock()
        clock.ms = 0
        for _ in 0..<5 { clock.ms = 0 }
        XCTAssertFalse(clock.moving(Date()), "the same position again isn't moving")
        let angles = run(DiscSpin(), from: Date(), seconds: 3, moving: clock.moving(Date()))
        XCTAssertEqual(Set(angles), [0])
        clock.ms = 120
        XCTAssertTrue(clock.moving(Date()))
        XCTAssertFalse(clock.moving(Date().addingTimeInterval(1)), "stuck mid-song (buffering) isn't moving")
    }

    func testSeeksAndNewSongsAreNotMovement() {
        XCTAssertTrue(PlaybackClock.isStep(from: 1000, to: 1240))
        XCTAssertFalse(PlaybackClock.isStep(from: 1000, to: 1000))
        XCTAssertFalse(PlaybackClock.isStep(from: 90_000, to: 0))
        XCTAssertFalse(PlaybackClock.isStep(from: 1000, to: 60_000))
    }

    func testTheDiscSlowsToAStopAndNeverTurnsBack() {
        let spin = DiscSpin(), t = Date()
        var angles = run(spin, from: t, seconds: 2, moving: true)
        angles += run(spin, from: t.addingTimeInterval(2), seconds: 2, moving: false)
        // Buffering that comes and goes.
        for i in 0..<10 { angles += run(spin, from: t.addingTimeInterval(4 + Double(i) * 0.3), seconds: 0.3, moving: i % 2 == 0) }
        for (a, b) in zip(angles, angles.dropFirst()) {
            XCTAssertGreaterThanOrEqual(b, a, "turned back")
            XCTAssertLessThan(b - a, 1, "jumped")
        }
        _ = run(spin, from: t.addingTimeInterval(8), seconds: 2, moving: false)
        XCTAssertEqual(spin.rate, 0)
    }

    func testTheDiscGoesAlongWithAScrub() {
        let spin = DiscSpin(), t = Date()
        let start = spin.turn(to: t, moving: false, speed: 1, draggedMs: 30_000)
        XCTAssertEqual(spin.turn(to: t, moving: false, speed: 1, draggedMs: 40_000) - start, 180, accuracy: 0.001)
        XCTAssertEqual(spin.turn(to: t, moving: false, speed: 1, draggedMs: 30_000), start, accuracy: 0.001)
        // Letting go carries on from there.
        XCTAssertEqual(spin.turn(to: t, moving: false, speed: 1), start, accuracy: 0.001)
    }
}
