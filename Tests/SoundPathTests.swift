import XCTest
@testable import Spotifast

/// What the app does to the sound on its way out, worked out sample by sample.
@MainActor final class SoundPathTests: XCTestCase {
    /// A low and a high tone, as loud as asked.
    private func out(loud: Float, eq: [Double]? = nil) throws -> (given: [Float], heard: [Float]) {
        var n = 0, given: [Float] = []
        let audio = AudioOut { buffer, frames in
            for i in 0..<Int(frames) {
                let t = Double(n) / AudioOut.rate
                let x = loud * Float(0.6 * sin(2 * .pi * 80 * t) + 0.4 * sin(2 * .pi * 9_000 * t))
                buffer[2 * i] = x; buffer[2 * i + 1] = x
                given.append(x); n += 1
            }
        }
        if let eq { audio.setEQ(eq) }
        let heard = try audio.rendered(frames: 44_100)
        return (given, heard)
    }

    /// Four minutes left at twice the speed is two.
    func testTheTimeLeftFollowsTheSpeed() {
        XCTAssertEqual(SpeedFinish.left(from: 60_000, to: 300_000, speed: 2), 120_000)
        XCTAssertEqual(SpeedFinish.left(from: 60_000, to: 300_000, speed: 0.5), 480_000)
        XCTAssertEqual(SpeedFinish.left(from: 310_000, to: 300_000, speed: 1), 0)
        XCTAssertEqual(SpeedPicks.speeds.map(SpeedPicks.name), ["0.75", "0.85", "1", "1.15", "1.25", "1.5"])
    }

    /// At normal speed with the equalizer flat, what Spotify sent is what is heard.
    func testNothingIsLostAtNormalSpeed() throws {
        let (given, heard) = try out(loud: 0.9)
        XCTAssertGreaterThan(heard.count, 40_000)
        // The way through may take a few samples: found first, then compared.
        let from = 10_000, span = 4_000
        func off(_ late: Int) -> Float { (0..<span).reduce(0) { max($0, abs(heard[from + $1] - given[from + $1 - late])) } }
        let best = (0..<2_000).map { ($0, off($0)) }.min { $0.1 < $1.1 }!
        print("SOUND late \(best.0) samples, furthest off \(20 * log10(max(best.1, 1e-9))) dB")
        XCTAssertLessThan(best.1, 0.001, "the sound is changed on its way")
    }

    /// The biggest boosts on a song that is already full.
    func testBoostsDontGoPastFull() throws {
        for gains in [[12.0, 12, 10, 6, 0, 0, 0, 0, 0, 0], Array(repeating: 12.0, count: 10)] {
            let heard = try out(loud: 1, eq: gains).heard.dropFirst(8_000)
            let peak = heard.reduce(0) { max($0, abs($1)) }
            print("SOUND peak with boosts \(peak)")
            XCTAssertLessThanOrEqual(peak, 1.02)
            XCTAssertGreaterThan(peak, 0.5, "it went quiet instead")
        }
        XCTAssertEqual(AudioOut.room(for: -3), 0); XCTAssertEqual(AudioOut.room(for: 4), -2); XCTAssertEqual(AudioOut.room(for: 12), -6)
    }
}
