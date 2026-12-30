import AVFoundation
import spotifast_coreFFI

/// The voice in the song turned down, in two steps. iOS's own sound unit tells
/// a voice from the rest. Alone it leaves scraps of the singer that buzz and
/// pump; the engine's second step (`core/src/sing.rs`) lays a quiet, thin and
/// steady voice under them, from a small room far behind the band. Runs on iOS's
/// audio thread, as the song comes in.
///
/// The unit lives in a small sound engine of its own that is only ever asked
/// for sound here. Set up by hand (build 253 to 256) iOS refused to start it.
final class VoiceCut: @unchecked Sendable {
    private static let most = 4096
    private static let mixParameter: AudioUnitParameterID = 0, modelParameter: AudioUnitParameterID = 1
    private static let kind = AudioComponentDescription(
        componentType: kAudioUnitType_Effect, componentSubType: kAudioUnitSubType_AUSoundIsolation,
        componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0)

    /// Why it wouldn't start, for the log.
    struct Refused: Error { let why: String }

    /// How much of the voice stays, 0 to 1.
    var level: Float = 1
    /// How much later the sound is handed on, in seconds.
    let delay: Double

    /// The song for iOS's unit, which asks for it while it works.
    private final class Song: @unchecked Sendable {
        var left: UnsafeMutablePointer<Float>?, right: UnsafeMutablePointer<Float>?
        var asked = 0, given = 0

        func give(_ to: UnsafeMutableAudioBufferListPointer, _ frames: Int) {
            let there = left == nil ? 0 : min(frames, asked - given), bytes = MemoryLayout<Float>.size
            for n in 0..<to.count {
                guard let into = to[n].mData?.assumingMemoryBound(to: Float.self) else { continue }
                if there > 0, let from = n == 0 ? left : right { memcpy(into, from + given, there * bytes) }
                if there < frames { memset(into + there, 0, (frames - there) * bytes) }
            }
            given += there
        }
    }

    private let engine = AVAudioEngine()
    private let render: AVAudioEngineManualRenderingBlock
    private let softener: OpaquePointer
    private let song = Song()
    private let rest = (left: UnsafeMutablePointer<Float>.allocate(capacity: VoiceCut.most), right: UnsafeMutablePointer<Float>.allocate(capacity: VoiceCut.most))
    private let list = AudioBufferList.allocate(maximumBuffers: 2)

    /// This iOS has the unit, and it can take a voice away: its mix goes from
    /// only the voice (100) over the sound as it is (0) to all but the voice (-100).
    static let ready: Bool = {
        var wanted = kind, unit: AudioUnit?
        guard let found = AudioComponentFindNext(nil, &wanted), AudioComponentInstanceNew(found, &unit) == noErr, let unit else { return false }
        defer { AudioComponentInstanceDispose(unit) }
        return range(mixParameter, unit).map { $0.lowerBound <= -100 } ?? false
    }()

    private static func range(_ parameter: AudioUnitParameterID, _ unit: AudioUnit) -> ClosedRange<Float>? {
        var info = AudioUnitParameterInfo(), size = UInt32(MemoryLayout<AudioUnitParameterInfo>.size)
        guard AudioUnitGetProperty(unit, kAudioUnitProperty_ParameterInfo, kAudioUnitScope_Global, parameter, &info, &size) == noErr,
              info.minValue <= info.maxValue else { return nil }
        return info.minValue...info.maxValue
    }

    /// Made away from the main thread: it reads its model from the disk.
    static func make() async throws -> VoiceCut {
        guard ready else { throw Refused(why: "this iOS has no such filter") }
        return try await Task.detached(priority: .userInitiated) {
            // The finer model where iOS has it; where it won't start, the plain one.
            do { return try VoiceCut(fine: true) } catch let first {
                do { return try VoiceCut(fine: false) } catch { throw Refused(why: "\(told(first)); plain model: \(told(error))") }
            }
        }.value
    }

    /// An error as its kind and number: never a path or a name.
    static func told(_ error: Error) -> String {
        if let refused = error as? Refused { return refused.why }
        let it = error as NSError
        return "\(it.domain) \(it.code)"
    }

    private init(fine: Bool) throws {
        let format = AVAudioFormat(standardFormatWithSampleRate: AudioOut.rate, channels: 2)!
        let song = self.song
        let source = AVAudioSourceNode(format: format) { _, _, frames, buffers -> OSStatus in
            song.give(UnsafeMutableAudioBufferListPointer(buffers), Int(frames))
            return noErr
        }
        let effect = AVAudioUnitEffect(audioComponentDescription: Self.kind)
        // As far as iOS takes them: one it won't have is no reason to go without.
        if let models = Self.range(Self.modelParameter, effect.audioUnit) {
            let model: Float = fine && models.contains(0) ? 0 : 1
            if models.contains(model) { AudioUnitSetParameter(effect.audioUnit, Self.modelParameter, kAudioUnitScope_Global, 0, model, 0) }
        }
        try engine.enableManualRenderingMode(.realtime, format: format, maximumFrameCount: AVAudioFrameCount(Self.most))
        engine.attach(source)
        engine.attach(effect)
        engine.connect(source, to: effect, format: format)
        engine.connect(effect, to: engine.mainMixerNode, format: format)
        try engine.start()
        let mix = AudioUnitSetParameter(effect.audioUnit, Self.mixParameter, kAudioUnitScope_Global, 0, -100, 0)
        guard mix == noErr else { engine.stop(); throw Refused(why: "mix \(mix)") }
        let samples = UInt32(max(0, min(1, effect.auAudioUnit.latency)) * AudioOut.rate + 0.5)
        guard let softener = spotifast_sing_new(samples) else { engine.stop(); throw Refused(why: "no second step") }
        self.softener = softener
        render = engine.manualRenderingBlock
        delay = Double(samples) / AudioOut.rate
    }

    deinit {
        engine.stop()
        spotifast_sing_free(softener)
        rest.left.deallocate(); rest.right.deallocate()
        free(list.unsafeMutablePointer)
    }

    /// The song in, the song without its voice out, in the same place.
    func run(_ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, _ frames: Int) {
        guard frames > 0, frames <= Self.most else { return }
        song.left = left; song.right = right; song.asked = frames; song.given = 0
        let bytes = UInt32(frames * MemoryLayout<Float>.size)
        list[0] = AudioBuffer(mNumberChannels: 1, mDataByteSize: bytes, mData: rest.left)
        list[1] = AudioBuffer(mNumberChannels: 1, mDataByteSize: bytes, mData: rest.right)
        var said = noErr
        let done = render(AVAudioFrameCount(frames), list.unsafeMutablePointer, &said)
        song.left = nil; song.right = nil
        // Where iOS wouldn't, the song goes on as it is.
        guard done == .success, let a = list[0].mData?.assumingMemoryBound(to: Float.self), let b = list[1].mData?.assumingMemoryBound(to: Float.self) else { return }
        spotifast_sing_run(softener, left, right, a, b, UInt32(frames), level)
    }
}
