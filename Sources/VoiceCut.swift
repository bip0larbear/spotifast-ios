import AVFoundation

/// What is known of iOS's sound unit that tells a voice from the rest: its
/// mix goes from only the voice (100) over the sound as it is (0) to all but
/// the voice (-100).
enum VoiceCut {
    static let description = AudioComponentDescription(
        componentType: kAudioUnitType_Effect, componentSubType: kAudioUnitSubType_AUSoundIsolation,
        componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0)
    private static let mixParameter: AudioUnitParameterID = 0, modelParameter: AudioUnitParameterID = 1

    /// The mix for how much of the voice is left (1 all, 0 none).
    static func mix(_ level: Double) -> Float { Float(-100 * (1 - min(1, max(0, level)))) }

    /// This iOS has it, and it can take a voice away.
    static let ready: Bool = {
        var wanted = description
        guard let found = AudioComponentFindNext(nil, &wanted) else { return false }
        var unit: AudioUnit?
        guard AudioComponentInstanceNew(found, &unit) == noErr, let unit else { return false }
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
    static func make() async -> AVAudioUnitEffect? {
        guard ready else { return nil }
        return await Task.detached(priority: .userInitiated) {
            let effect = AVAudioUnitEffect(audioComponentDescription: description)
            // The finer model where iOS has it (18 and later).
            let fine = range(modelParameter, effect.audioUnit)?.contains(0) == true
            AudioUnitSetParameter(effect.audioUnit, modelParameter, kAudioUnitScope_Global, 0, fine ? 0 : 1, 0)
            return effect
        }.value
    }

    static func set(_ level: Double, on effect: AVAudioUnitEffect) {
        AudioUnitSetParameter(effect.audioUnit, mixParameter, kAudioUnitScope_Global, 0, mix(level), 0)
    }
}
