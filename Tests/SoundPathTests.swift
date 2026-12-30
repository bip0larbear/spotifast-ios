import AVFoundation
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
        // Chords without a singer.
        let chords: [Float] = (0..<500_000).map { i in
            let turn: Double = 2 * .pi * Double(i) / AudioOut.rate
            let low: Double = sin(110 * turn) + sin(165 * turn), high: Double = sin(220 * turn) + sin(277 * turn)
            return Float((low + high) * 0.08)
        }
        func music(_ n: Int) -> Float { chords.indices.contains(n) ? chords[n] : 0 }
        var n = 0
        let audio = AudioOut { buffer, frames in
            for i in 0..<Int(frames) { let x = music(n); buffer[2 * i] = x; buffer[2 * i + 1] = x; n += 1 }
        }
        guard VoiceCut.ready else {
            let done = await audio.cutVoice(true)
            XCTAssertFalse(done, "it says it works where iOS can't")
            XCTAssertEqual(audio.voiceDelay, 0)
            throw XCTSkip("this iOS can't turn a voice down")
        }
        let on = await audio.cutVoice(true)
        XCTAssertTrue(on, "it didn't start: \(audio.voiceWhy)")
        print("SING heard \(audio.voiceDelay * 1000) ms later")
        XCTAssertLessThan(audio.voiceDelay, 0.5)
        let late = Int((audio.voiceDelay * AudioOut.rate).rounded())
        /// How much of the chords is heard, and what else is.
        func heardOf(_ sound: [Float], from first: Int) -> (kept: Float, other: Float) {
            let span = 30_000..<min(sound.count, 80_000)
            // The rest of the way takes a few samples of its own.
            let near = 40_000..<44_000
            func like(_ more: Int) -> Float { near.reduce(Float(0)) { $0 + sound[$1] * music(first + $1 - late - more) } }
            let likes: [Float] = (0..<200).map { like($0 - 100) }
            let more = likes.firstIndex(of: likes.max()!)! - 100
            let whole = span.reduce(Float(0)) { let m = music(first + $1 - late - more); return $0 + m * m }
            let same = span.reduce(Float(0)) { $0 + sound[$1] * music(first + $1 - late - more) }
            let kept = same / whole
            let other = span.reduce(Float(0)) { let d = sound[$1] - kept * music(first + $1 - late - more); return $0 + d * d } / whole
            return (kept, other)
        }
        for level in [1.0, 0] {
            audio.voiceLevel = level
            let first = n
            let (kept, other) = heardOf(try audio.rendered(frames: 80_000), from: first)
            print("SING level \(level): \(kept) of the music, \(other) else")
            XCTAssertEqual(kept, 1, accuracy: level == 1 ? 0.03 : 0.35, "the music isn't whole at \(level)")
            XCTAssertLessThan(other, level == 1 ? 0.01 : 0.15, "something else is heard at \(level)")
        }
        // With another speed and the echo on it still sounds, and no louder than it may.
        for speed in [0.8, 1.5] {
            audio.setSpeed(speed); audio.setReverb(true)
            let sound = try audio.rendered(frames: 30_000).dropFirst(12_000)
            let peak = sound.reduce(Float(0)) { max($0, abs($1)) }
            XCTAssertTrue(sound.allSatisfy(\.isFinite) && peak > 0.05 && peak < 1, "at \(speed) with the echo: \(peak)")
        }
        audio.setSpeed(1); audio.setReverb(false)
        let ended = await audio.cutVoice(false)
        XCTAssertTrue(ended)
        XCTAssertEqual(audio.voiceDelay, 0)
        let first = n
        let heard = try audio.rendered(frames: 8_192)
        func apart(_ more: Int) -> Float { (6_000..<8_000).reduce(Float(0)) { max($0, abs(heard[$1] - music(first + $1 - more))) } }
        let offs: [Float] = (0..<200).map { apart($0 - 100) }
        XCTAssertLessThan(offs.min()!, 0.01, "the way of the sound isn't whole after Sing")
    }

    /// Someone talking, by the phone itself, at the app's own rate.
    static func someone() async throws -> [Float] {
        let to = AVAudioFormat(standardFormatWithSampleRate: AudioOut.rate, channels: 1)!
        final class Heard: @unchecked Sendable { var pieces: [AVAudioPCMBuffer] = []; var over = false }
        let heard = Heard(), speaker = AVSpeechSynthesizer()
        speaker.write(AVSpeechUtterance(string: "I will tell you a little story tonight, and you can come along with me until the morning light. Nobody knows where the road will end.")) { piece in
            guard let piece = piece as? AVAudioPCMBuffer else { return }
            if piece.frameLength == 0 { heard.over = true } else { heard.pieces.append(piece) }
        }
        for _ in 0..<200 where !heard.over { try await Task.sleep(for: .milliseconds(100)) }
        guard let first = heard.pieces.first, let turn = AVAudioConverter(from: first.format, to: to) else { throw XCTSkip("no voice on this machine") }
        let frames = heard.pieces.reduce(0) { $0 + Int($1.frameLength) }
        let all = AVAudioPCMBuffer(pcmFormat: to, frameCapacity: AVAudioFrameCount(Double(frames) * AudioOut.rate / first.format.sampleRate) + 4_096)!
        var next = 0
        turn.convert(to: all, error: nil) { _, status in
            guard next < heard.pieces.count else { status.pointee = .endOfStream; return nil }
            status.pointee = .haveData; next += 1
            return heard.pieces[next - 1]
        }
        let sound = Array(UnsafeBufferPointer(start: all.floatChannelData![0], count: Int(all.frameLength)))
        let loudest = sound.reduce(Float(0)) { max($0, abs($1)) }
        guard sound.count > 60_000, loudest > 0.01 else { throw XCTSkip("no voice on this machine") }
        return sound.map { $0 * 0.5 / loudest }
    }

    /// On isn't enough: a voice has to go down, and all of it is there with
    /// the slider up.
    func testAVoiceIsReallyTurnedDown() async throws {
        guard VoiceCut.ready else { throw XCTSkip("this iOS can't turn a voice down") }
        let voice = try await Self.someone()
        var loud: [Double] = []
        for level in [1.0, 0] {
            var n = 0
            let audio = AudioOut { buffer, frames in
                for i in 0..<Int(frames) { let x = n < voice.count ? voice[n] : 0; buffer[2 * i] = x; buffer[2 * i + 1] = x; n += 1 }
            }
            audio.voiceLevel = level
            let on = await audio.cutVoice(true)
            XCTAssertTrue(on, audio.voiceWhy)
            let sound = try audio.rendered(frames: voice.count)
            loud.append(sound.reduce(0) { $0 + Double($1) * Double($1) })
        }
        let left = loud[1] / loud[0]
        print("SING voice left: \(left) of its power")
        XCTAssertGreaterThan(loud[0], 1)
        XCTAssertLessThan(left, 0.35, "it's on, and the singer is as loud as ever")
    }

    /// The song remover is in the app, takes a voice out of music far better than
    /// iOS's filter, and leaves music alone as it is.
    func testTheSongRemoverTellsVoiceFromMusic() async throws {
        let file = try XCTUnwrap(SongCut.file, "the app was built without it (tools/get-voice-model.sh)")
        let cut = try await Task.detached { try SongCut(file) }.value
        let someone = try await Self.someone(), long = SongCut.window, middle = long / 4..<long * 3 / 4
        let voice = (0..<long).map { someone[$0 % someone.count] * 0.4 }
        let music = (0..<long).map { i -> Float in
            let t: Double = Double(i) / AudioOut.rate, turn: Double = 2 * Double.pi * t
            let beat: Double = t * 2 - (t * 2).rounded(.down)
            var sound = 0.0
            for note: Double in [110, 220, 277.2, 329.6] {
                sound += sin(turn * note) * 0.03
                sound += sin(turn * note * 2) * 0.009
            }
            let drum: Double = sin(Double.pi * 55 * beat) * exp(-beat * 9)
            return Float(sound + drum * 0.3)
        }
        func power(_ x: [Float]) -> Double { middle.reduce(0) { $0 + Double(x[$1]) * Double(x[$1]) } }
        let since = Date()
        // The left is louder, so the sides can't be mixed up.
        let left: [Float] = voice.indices.map { music[$0] + voice[$0] }
        let right: [Float] = voice.indices.map { music[$0] + voice[$0] * 0.5 }
        let found = try cut.voice(left, right)
        print("SING a window took \(Date().timeIntervalSince(since) * 1000) ms")
        let offLeft: [Float] = voice.indices.map { found.left[$0] - voice[$0] }
        let offRight: [Float] = voice.indices.map { found.right[$0] - voice[$0] * 0.5 }
        let sung: Double = power(voice)
        let wrongLeft: Double = power(offLeft) / sung, wrongRight: Double = power(offRight) * 4 / sung
        print("SING wrong by \(10 * log10(wrongLeft)) and \(10 * log10(wrongRight)) dB")
        XCTAssertLessThan(wrongLeft, 0.05)
        XCTAssertLessThan(wrongRight, 0.08)
        let none = try cut.voice(music, music)
        print("SING harm to music \(10 * log10(power(none.left) / power(music))) dB")
        XCTAssertLessThan(power(none.left) / power(music), 0.001)
    }

    /// Every step of the slider leaves less of the singer, faster and with the echo on too.
    func testTheVoiceGoesDownStepByStep() async throws {
        guard VoiceCut.ready else { throw XCTSkip("this iOS can't turn a voice down") }
        let voice = try await Self.someone()
        for (speed, echo) in [(1.0, false), (1.25, true)] {
            var loud: [Double] = []
            for level in [1.0, 0.75, 0.5, 0.25, 0] {
                var n = 0
                let audio = AudioOut { buffer, frames in
                    for i in 0..<Int(frames) { let x = n < voice.count ? voice[n] : 0; buffer[2 * i] = x; buffer[2 * i + 1] = x; n += 1 }
                }
                audio.setSpeed(speed)
                audio.setReverb(echo)
                audio.voiceLevel = level
                let on = await audio.cutVoice(true)
                XCTAssertTrue(on, audio.voiceWhy)
                let sound = try audio.rendered(frames: Int(Double(voice.count) / speed))
                XCTAssertTrue(sound.allSatisfy { $0.isFinite && abs($0) <= 1.01 })
                loud.append(sound.reduce(0) { $0 + Double($1) * Double($1) })
            }
            print("SING steps at \(speed), echo \(echo): \(loud.map { $0 / loud[0] })")
            for i in 1..<loud.count { XCTAssertLessThan(loud[i], loud[i - 1], "step \(i) at \(speed)") }
        }
    }

    /// Karaoke starts, ends and starts again while the sound goes on, and one
    /// made after the other is gone too (it once started on no phone at all).
    func testKaraokeStartsEveryTime() async throws {
        guard VoiceCut.ready else { throw XCTSkip("this iOS can't turn a voice down") }
        let audio = AudioOut { buffer, frames in for i in 0..<Int(frames) * 2 { buffer[i] = 0.1 } }
        // Where a test machine has no sound to play on, it starts all the same.
        try? audio.start()
        defer { audio.pause() }
        for turn in 1...4 {
            let on = await audio.cutVoice(true)
            XCTAssertTrue(on, "time \(turn): \(audio.voiceWhy)")
            try await Task.sleep(for: .milliseconds(200))
            let off = await audio.cutVoice(false)
            XCTAssertTrue(off)
        }
        XCTAssertEqual(audio.voiceWhy, "")
    }

    /// The button stays on only when the sound changed, and its reason is an
    /// error's kind and number, never a name.
    func testTheKaraokeButtonTellsTheTruth() async throws {
        guard VoiceCut.ready else { throw XCTSkip("this iOS can't turn a voice down") }
        let sing = Sing.shared, was = sing.audio, audio = AudioOut { buffer, frames in for i in 0..<Int(frames) * 2 { buffer[i] = 0 } }
        sing.audio = audio
        defer { sing.audio = was }
        sing.turn(true)
        await sing.started?.value
        XCTAssertTrue(sing.on, audio.voiceWhy)
        // Slid all the way up the singer is back: off. Then it starts where it was.
        let kept = UserDefaults.standard.object(forKey: "singLevel")
        defer { UserDefaults.standard.set(kept, forKey: "singLevel") }
        sing.set(0.4); sing.keep()
        XCTAssertTrue(sing.on)
        sing.set(0.97)
        XCTAssertTrue(sing.on, "off while the finger is still on it")
        sing.keep()
        await sing.started?.value
        XCTAssertFalse(sing.on, "all the way up it still says on")
        sing.turn(true)
        await sing.started?.value
        XCTAssertEqual(sing.level, 0.4, accuracy: 0.001)
        sing.turn(false)
        await sing.started?.value
        XCTAssertFalse(sing.on)
        sing.audio = nil
        sing.turn(true)
        XCTAssertFalse(sing.on, "on without any sound")
        XCTAssertEqual(VoiceCut.told(NSError(domain: "com.apple.coreaudio", code: -10868)), "com.apple.coreaudio -10868")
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
