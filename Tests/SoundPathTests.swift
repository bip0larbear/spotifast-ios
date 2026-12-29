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

    /// Sing: with the voice let through whole the song goes on as it was, a
    /// little later; off again, nothing is left in its way.
    func testSingLeavesTheMusicAlone() async throws {
        XCTAssertEqual(VoiceCut.mix(1), 0)
        XCTAssertEqual(VoiceCut.mix(0), -100)
        XCTAssertEqual(VoiceCut.mix(0.25), -75)
        XCTAssertEqual(VoiceCut.mix(7), 0)
        let audio = AudioOut { buffer, frames in for i in 0..<Int(frames) * 2 { buffer[i] = 0.2 } }
        guard VoiceCut.ready else {
            let done = await audio.cutVoice(true)
            XCTAssertFalse(done, "it says it works where iOS can't")
            XCTAssertEqual(audio.voiceDelay, 0)
            throw XCTSkip("this iOS can't turn a voice down")
        }
        let on = await audio.cutVoice(true)
        XCTAssertTrue(on)
        print("SING heard \(audio.voiceDelay * 1000) ms later")
        XCTAssertLessThan(audio.voiceDelay, 0.5)
        let off = await audio.cutVoice(false)
        XCTAssertTrue(off)
        XCTAssertEqual(audio.voiceDelay, 0)
        let heard = try audio.rendered(frames: 8_192)
        XCTAssertEqual(heard.last ?? 0, 0.2, accuracy: 0.01, "the way of the sound isn't whole after Sing")
    }

    /// A line of the words is a start and an end; an empty line ends the one before it.
    func testAPartCanBePickedByItsWords() {
        let lines = [LyricLine(id: 0, ms: 5000, text: "one"), LyricLine(id: 1, ms: 9000, text: "two"), LyricLine(id: 2, ms: 14_000, text: ""), LyricLine(id: 3, ms: 30_000, text: "three")]
        XCTAssertEqual(LyricPick.end(of: 0, in: lines, total: 60_000), 9000)
        XCTAssertEqual(LyricPick.end(of: 1, in: lines, total: 60_000), 14_000)
        XCTAssertEqual(LyricPick.end(of: 3, in: lines, total: 60_000), 60_000)
        XCTAssertEqual(LyricPick.line(at: 10_000, in: lines), 1)
        XCTAssertEqual(LyricPick.line(at: 0, in: lines), 0)
    }

    /// A short part is seen close up, never past the song's ends.
    func testTheCloseUpStaysInTheSong() {
        XCTAssertEqual(SpanWave.window(from: 100_000, to: 115_000, total: 200_000, close: true), 77_500...137_500)
        XCTAssertEqual(SpanWave.window(from: 0, to: 15_000, total: 200_000, close: true), 0...60_000)
        XCTAssertEqual(SpanWave.window(from: 190_000, to: 198_000, total: 200_000, close: true), 140_000...200_000)
        XCTAssertEqual(SpanWave.window(from: 0, to: 15_000, total: 200_000, close: false), 0...200_000)
        XCTAssertEqual(SpanWave.window(from: 0, to: 15_000, total: 40_000, close: true), 0...40_000)
        XCTAssertEqual(SpanWave.height(at: 0.5, bars: [0, 255]), 0.5, accuracy: 0.01)
    }

    /// Four minutes left at twice the speed is two.
    func testTheTimeLeftFollowsTheSpeed() {
        XCTAssertEqual(SpeedFinish.left(from: 60_000, to: 300_000, speed: 2), 120_000)
        XCTAssertEqual(SpeedFinish.left(from: 60_000, to: 300_000, speed: 0.5), 480_000)
        XCTAssertEqual(SpeedFinish.left(from: 310_000, to: 300_000, speed: 1), 0)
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
