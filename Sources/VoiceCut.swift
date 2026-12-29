import AVFoundation
import spotifast_coreFFI

/// The voice in the song turned down, in two steps. iOS's own sound unit tells
/// a voice from the rest. Alone it leaves scraps of the singer that buzz and
/// pump; the engine's second step (`core/src/sing.rs`) lays a quiet, dull and
/// steady voice under them, like someone behind a door. Runs on iOS's audio thread, as
/// the song comes in.
final class VoiceCut: @unchecked Sendable {
    private static let most = 4096
    private static let mixParameter: AudioUnitParameterID = 0, modelParameter: AudioUnitParameterID = 1

    /// How much of the voice stays, 0 to 1.
    var level: Float = 1
    /// How much later the sound is handed on, in seconds.
    let delay: Double

    private let unit: AudioUnit
    private let softener: OpaquePointer
    private let rest = (left: UnsafeMutablePointer<Float>.allocate(capacity: VoiceCut.most), right: UnsafeMutablePointer<Float>.allocate(capacity: VoiceCut.most))
    private let list = AudioBufferList.allocate(maximumBuffers: 2)
    /// The song for iOS's unit, which asks for it while it works.
    private var song: (left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>)?
    private var asked = 0, given = 0
    private var time = AudioTimeStamp()

    /// This iOS has the unit, and it can take a voice away: its mix goes from
    /// only the voice (100) over the sound as it is (0) to all but the voice (-100).
    static let ready: Bool = {
        guard let unit = instance() else { return false }
        defer { AudioComponentInstanceDispose(unit) }
        return range(mixParameter, unit).map { $0.lowerBound <= -100 } ?? false
    }()

    private static func instance() -> AudioUnit? {
        var wanted = AudioComponentDescription(
            componentType: kAudioUnitType_Effect, componentSubType: kAudioUnitSubType_AUSoundIsolation,
            componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0)
        var unit: AudioUnit?
        guard let found = AudioComponentFindNext(nil, &wanted), AudioComponentInstanceNew(found, &unit) == noErr else { return nil }
        return unit
    }

    private static func range(_ parameter: AudioUnitParameterID, _ unit: AudioUnit) -> ClosedRange<Float>? {
        var info = AudioUnitParameterInfo(), size = UInt32(MemoryLayout<AudioUnitParameterInfo>.size)
        guard AudioUnitGetProperty(unit, kAudioUnitProperty_ParameterInfo, kAudioUnitScope_Global, parameter, &info, &size) == noErr,
              info.minValue <= info.maxValue else { return nil }
        return info.minValue...info.maxValue
    }

    /// Made away from the main thread: it reads its model from the disk.
    static func make() async -> VoiceCut? {
        guard ready else { return nil }
        if let made = await Task.detached(priority: .userInitiated, operation: { VoiceCut() }).value { return made }
        // iOS now and then refuses the first time; a moment later it's willing.
        try? await Task.sleep(for: .milliseconds(250))
        return await Task.detached(priority: .userInitiated) { VoiceCut() }.value
    }

    private init?() {
        guard let unit = Self.instance() else { return nil }
        var format = AVAudioFormat(standardFormatWithSampleRate: AudioOut.rate, channels: 2)!.streamDescription.pointee
        let size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var most = UInt32(Self.most)
        // The finer model where iOS has it.
        let fine = Self.range(Self.modelParameter, unit)?.contains(0) == true
        // Which step was refused, for the log.
        var step = 0, said = noErr
        func accepted(_ status: OSStatus) -> Bool { step += 1; said = status; return status == noErr }
        guard accepted(AudioUnitSetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, &format, size)),
              accepted(AudioUnitSetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, 0, &format, size)),
              accepted(AudioUnitSetProperty(unit, kAudioUnitProperty_MaximumFramesPerSlice, kAudioUnitScope_Global, 0, &most, 4)),
              accepted(AudioUnitSetParameter(unit, Self.modelParameter, kAudioUnitScope_Global, 0, fine ? 0 : 1, 0)),
              accepted(AudioUnitSetParameter(unit, Self.mixParameter, kAudioUnitScope_Global, 0, -100, 0)),
              accepted(AudioUnitInitialize(unit))
        else {
            AudioComponentInstanceDispose(unit)
            let told = "step \(step) refused (\(said))"
            Task { @MainActor in DayLog.note("Karaoke", told) }
            return nil
        }
        var late = 0.0, lateSize = UInt32(MemoryLayout<Double>.size)
        AudioUnitGetProperty(unit, kAudioUnitProperty_Latency, kAudioUnitScope_Global, 0, &late, &lateSize)
        let samples = UInt32(max(0, min(1, late)) * AudioOut.rate + 0.5)
        guard let softener = spotifast_sing_new(samples) else { AudioUnitUninitialize(unit); AudioComponentInstanceDispose(unit); return nil }
        self.unit = unit
        self.softener = softener
        delay = Double(samples) / AudioOut.rate
        time.mFlags = .sampleTimeValid
        var ask = AURenderCallbackStruct(inputProc: { me, _, _, _, frames, list in
            guard let list else { return noErr }
            Unmanaged<VoiceCut>.fromOpaque(me).takeUnretainedValue().give(UnsafeMutableAudioBufferListPointer(list), Int(frames))
            return noErr
        }, inputProcRefCon: Unmanaged.passUnretained(self).toOpaque())
        AudioUnitSetProperty(unit, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0, &ask, UInt32(MemoryLayout<AURenderCallbackStruct>.size))
    }

    deinit {
        AudioUnitUninitialize(unit)
        AudioComponentInstanceDispose(unit)
        spotifast_sing_free(softener)
        rest.left.deallocate(); rest.right.deallocate()
        free(list.unsafeMutablePointer)
    }

    private func give(_ to: UnsafeMutableAudioBufferListPointer, _ frames: Int) {
        guard let song, to.count >= 2 else { return }
        let there = min(frames, asked - given), bytes = MemoryLayout<Float>.size
        for n in 0..<2 {
            guard let into = to[n].mData?.assumingMemoryBound(to: Float.self) else { continue }
            memcpy(into, (n == 0 ? song.left : song.right) + given, there * bytes)
            if there < frames { memset(into + there, 0, (frames - there) * bytes) }
        }
        given += there
    }

    /// The song in, the song without its voice out, in the same place.
    func run(_ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>, _ frames: Int) {
        guard frames > 0, frames <= Self.most else { return }
        song = (left, right); asked = frames; given = 0
        let bytes = UInt32(frames * MemoryLayout<Float>.size)
        list[0] = AudioBuffer(mNumberChannels: 1, mDataByteSize: bytes, mData: rest.left)
        list[1] = AudioBuffer(mNumberChannels: 1, mDataByteSize: bytes, mData: rest.right)
        var flags = AudioUnitRenderActionFlags()
        let done = AudioUnitRender(unit, &flags, &time, 0, UInt32(frames), list.unsafeMutablePointer)
        time.mSampleTime += Double(frames)
        song = nil
        // Where iOS wouldn't, the song goes on as it is.
        guard done == noErr, let a = list[0].mData?.assumingMemoryBound(to: Float.self), let b = list[1].mData?.assumingMemoryBound(to: Float.self) else { return }
        spotifast_sing_run(softener, left, right, a, b, UInt32(frames), level)
    }
}
