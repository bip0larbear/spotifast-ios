import AVFoundation
import spotifast_coreFFI

/// Plays the engine's sound: AVAudioEngine pulls it from Rust's ring buffer
/// through `spotifast_render`, on the audio thread.
final class AudioOut {
    static let rate = 44_100.0
    private let engine = AVAudioEngine()
    private let source: AVAudioSourceNode
    private let varispeed = AVAudioUnitVarispeed()
    private let reverb = AVAudioUnitReverb()
    private static let chunk: UInt32 = 4096
    private let scratch = UnsafeMutablePointer<Float>.allocate(capacity: Int(AudioOut.chunk) * 2)

    init() {
        let format = AVAudioFormat(standardFormatWithSampleRate: AudioOut.rate, channels: 2)!
        let scratch = self.scratch
        source = AVAudioSourceNode(format: format) { _, _, frameCount, audioBufferList -> OSStatus in
            let buffers = UnsafeMutableAudioBufferListPointer(audioBufferList)
            guard buffers.count >= 2,
                  let left = buffers[0].mData?.assumingMemoryBound(to: Float.self),
                  let right = buffers[1].mData?.assumingMemoryBound(to: Float.self) else { return noErr }
            var done: UInt32 = 0
            while done < frameCount {
                let n = min(frameCount - done, AudioOut.chunk)
                _ = spotifast_render(scratch, n)
                for i in 0..<Int(n) {
                    left[Int(done) + i] = scratch[2 * i]
                    right[Int(done) + i] = scratch[2 * i + 1]
                }
                done += n
            }
            return noErr
        }
        engine.attach(source)
        reverb.loadFactoryPreset(.largeHall)
        reverb.wetDryMix = 35
        reverb.bypass = true
        engine.attach(varispeed)
        engine.attach(reverb)
        engine.connect(source, to: varispeed, format: format)
        engine.connect(varispeed, to: reverb, format: format)
        engine.connect(reverb, to: engine.mainMixerNode, format: format)
    }

    func start() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default)
        try session.setActive(true)
        if !engine.isRunning { try engine.start() }
    }

    func pause() { engine.pause() }

    /// Speed and pitch move together (slowed, nightcore): 0.25 to 2.
    func setSpeed(_ speed: Double) { varispeed.rate = Float(min(2, max(0.25, speed))) }

    func setReverb(_ on: Bool) { reverb.bypass = !on }
}
