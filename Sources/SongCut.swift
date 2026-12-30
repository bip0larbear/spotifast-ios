import Accelerate
import CoreML
import spotifast_coreFFI

/// Karaoke's own song remover: a small model that was taught with songs (UVR-MDX-NET
/// Voc FT by Kimberley Jensen, MIT) tells the voice from the music far better than
/// iOS's filter (`VoiceCut`), which was made for talking. Too slow for the audio
/// thread, it works on the seconds of song that wait to be played, on a thread of
/// its own; the engine (`core/src/remover.rs`) takes the voice out as they are heard.
///
/// The model isn't in the repo: tools/get-voice-model.sh puts it in the app.
final class SongCut: @unchecked Sendable {
    static let file = Bundle.main.url(forResource: "VoiceRemover", withExtension: "mlmodelc")
    static let hop = 1024, frames = 256, bins = 3072, window = hop * (frames - 1), size = 7680
    /// The voice comes out a touch too soft.
    private static let gain: Float = 1.021

    private let model: MLModel
    private let input: MLMultiArray
    private let ahead: vDSP_DFT_Setup, back: vDSP_DFT_Setup
    private let hann: [Float], whole: [Float]
    // Room to work in, made once.
    private var re = [Float](repeating: 0, count: size), im = [Float](repeating: 0, count: size)
    private var a = [Float](repeating: 0, count: size), b = [Float](repeating: 0, count: size)
    private var wide = [[Float]](repeating: [Float](repeating: 0, count: window + size), count: 2)

    private let lock = NSLock()
    private var working = false
    /// How long a window takes, in milliseconds: the last, the longest, all, and how many.
    private var last = 0.0, longest = 0.0, all = 0.0, count = 0

    /// Slow the first time ever: iOS fits the model to the phone. Off the main thread.
    init(_ file: URL) throws {
        let how = MLModelConfiguration()
        // Never the graphics chip: with the phone locked iOS keeps apps off it.
        how.computeUnits = .cpuAndNeuralEngine
        model = try MLModel(contentsOf: file, configuration: how)
        input = try MLMultiArray(shape: [1, 4, Self.bins as NSNumber, Self.frames as NSNumber], dataType: .float16)
        guard let ahead = vDSP_DFT_zop_CreateSetup(nil, vDSP_Length(Self.size), .FORWARD),
              let back = vDSP_DFT_zop_CreateSetup(nil, vDSP_Length(Self.size), .INVERSE) else { throw VoiceCut.Refused(why: "no room to work in") }
        self.ahead = ahead
        self.back = back
        let hann = (0..<Self.size).map { Float(0.5 - 0.5 * cos(2 * Double.pi * Double($0) / Double(Self.size))) }
        var whole = [Float](repeating: 0, count: Self.window + Self.size)
        for f in 0..<Self.frames { for i in 0..<Self.size where f * Self.hop + i < whole.count { whole[f * Self.hop + i] += hann[i] * hann[i] } }
        self.hann = hann
        self.whole = whole.map { Self.gain / (max($0, 1e-6) * Float(Self.size)) }
    }

    deinit {
        vDSP_DFT_DestroySetup(ahead)
        vDSP_DFT_DestroySetup(back)
    }

    /// The voice in a window of song, left and right.
    func voice(_ left: [Float], _ right: [Float]) throws -> (left: [Float], right: [Float]) {
        let hop = Self.hop, frames = Self.frames, bins = Self.bins, long = Self.window, size = Self.size, half = size / 2
        for (side, x) in [left, right].enumerated() {
            for i in 0..<half { wide[side][i] = x[half - i]; wide[side][half + long + i] = x[long - 2 - i] }
            wide[side].replaceSubrange(half..<half + long, with: x)
        }
        let into = input.dataPointer.assumingMemoryBound(to: Float16.self), room = input.strides.map(\.intValue)
        for f in 0..<frames {
            // Left and right in one go, as a number's two halves; told apart after.
            let there = min(size, long + size - f * hop)
            for i in there..<size { re[i] = 0; im[i] = 0 }
            wide[0].withUnsafeBufferPointer { vDSP_vmul($0.baseAddress! + f * hop, 1, hann, 1, &re, 1, vDSP_Length(there)) }
            wide[1].withUnsafeBufferPointer { vDSP_vmul($0.baseAddress! + f * hop, 1, hann, 1, &im, 1, vDSP_Length(there)) }
            vDSP_DFT_Execute(ahead, re, im, &a, &b)
            for k in 0..<bins {
                let m = k == 0 ? 0 : size - k, at = k * room[2] + f * room[3]
                into[at] = Float16((a[k] + a[m]) * 0.5)
                into[room[1] + at] = Float16((b[k] - b[m]) * 0.5)
                into[2 * room[1] + at] = Float16((b[k] + b[m]) * 0.5)
                into[3 * room[1] + at] = Float16((a[m] - a[k]) * 0.5)
            }
        }
        let said = try model.prediction(from: MLDictionaryFeatureProvider(dictionary: ["input": input]))
        guard let out = said.featureValue(for: "output")?.multiArrayValue, out.dataType == .float16 else { throw VoiceCut.Refused(why: "no answer") }
        let from = out.dataPointer.assumingMemoryBound(to: Float16.self), steps = out.strides.map(\.intValue)
        for side in 0..<2 { wide[side].withUnsafeMutableBufferPointer { vDSP_vclr($0.baseAddress!, 1, vDSP_Length($0.count)) } }
        for f in 0..<frames {
            for i in bins...(size - bins) { a[i] = 0; b[i] = 0 }
            for k in 0..<bins {
                let at = k * steps[2] + f * steps[3]
                let lr = Float(from[at]), li = k == 0 ? 0 : Float(from[steps[1] + at])
                let rr = Float(from[2 * steps[1] + at]), ri = k == 0 ? 0 : Float(from[3 * steps[1] + at])
                a[k] = lr - ri; b[k] = li + rr
                if k > 0 { a[size - k] = lr + ri; b[size - k] = rr - li }
            }
            vDSP_DFT_Execute(back, a, b, &re, &im)
            let there = min(size, long + size - f * hop)
            wide[0].withUnsafeMutableBufferPointer { let p = $0.baseAddress! + f * hop; vDSP_vma(re, 1, hann, 1, p, 1, p, 1, vDSP_Length(there)) }
            wide[1].withUnsafeMutableBufferPointer { let p = $0.baseAddress! + f * hop; vDSP_vma(im, 1, hann, 1, p, 1, p, 1, vDSP_Length(there)) }
        }
        var l = [Float](repeating: 0, count: long), r = l
        whole.withUnsafeBufferPointer { by in
            vDSP_vmul(Array(wide[0][half..<half + long]), 1, by.baseAddress! + half, 1, &l, 1, vDSP_Length(long))
            vDSP_vmul(Array(wide[1][half..<half + long]), 1, by.baseAddress! + half, 1, &r, 1, vDSP_Length(long))
        }
        return (l, r)
    }

    // MARK: Along with the song

    /// Works on what waits to be heard until `stop`. `tired`: the phone can't keep up, or it failed.
    func start(tired: @escaping @Sendable (String) -> Void) {
        lock.withLock { working = true }
        let thread = Thread { [weak self] in
            var left = [Float](repeating: 0, count: Self.window), right = left, piece = SongPiece(), slow = 0
            while let self, self.isWorking {
                guard spotifast_voice_next(&left, &right, UInt32(Self.window), &piece) else {
                    Thread.sleep(forTimeInterval: 0.05)
                    continue
                }
                let since = DispatchTime.now().uptimeNanoseconds
                do {
                    let voice = try autoreleasepool { try self.voice(left, right) }
                    spotifast_voice_done(piece, voice.left, voice.right, UInt32(Self.window))
                } catch {
                    tired(VoiceCut.told(error))
                    return
                }
                let ms = Double(DispatchTime.now().uptimeNanoseconds - since) / 1e6
                self.lock.withLock { self.last = ms; self.longest = max(self.longest, ms); self.all += ms; self.count += 1 }
                // Even at double speed three seconds of song last one and a half.
                slow = ms > 1300 ? slow + 1 : 0
                if slow >= 3 { tired(String(format: "too slow: %.0f ms", ms)); return }
            }
        }
        thread.name = "Karaoke"
        thread.qualityOfService = .userInitiated
        thread.stackSize = 1 << 20
        thread.start()
    }

    private var isWorking: Bool { lock.withLock { working } }
    func stop() { lock.withLock { working = false } }

    /// For the log: how hard it worked.
    var told: String {
        lock.withLock { count == 0 ? "nothing worked out" : String(format: "%d pieces, %.0f ms each, longest %.0f", count, all / Double(count), longest) }
    }
}
