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
    private let eq = AVAudioUnitEQ(numberOfBands: 10)
    static let eqFrequencies: [Float] = [32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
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
        for (band, frequency) in AudioOut.eqFrequencies.enumerated() {
            let parameters = eq.bands[band]
            parameters.filterType = band == 0 ? .lowShelf : (band == 9 ? .highShelf : .parametric)
            parameters.frequency = frequency
            parameters.bandwidth = 1.0
            parameters.gain = 0
            parameters.bypass = false
        }
        engine.attach(eq)
        engine.attach(varispeed)
        engine.attach(reverb)
        engine.connect(source, to: varispeed, format: format)
        engine.connect(varispeed, to: eq, format: format)
        engine.connect(eq, to: reverb, format: format)
        engine.connect(reverb, to: engine.mainMixerNode, format: format)
        watchEngine()
    }

    private var wantRunning = false

    /// iOS stops the engine when the output changes (Bluetooth, sample rate, a call). Start it again.
    private func watchEngine() {
        let center = NotificationCenter.default
        center.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in self?.restart() }
        center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [weak self] _ in self?.restart() }
    }

    /// When iOS last stopped and restarted the sound output (headphones
    /// connecting or switching codec, a call), to name the cause of a gap.
    private(set) var lastOutputChange: Date?

    private func restart() {
        lastOutputChange = Date()
        guard wantRunning else { return }
        try? AVAudioSession.sharedInstance().setActive(true)
        if !engine.isRunning { try? engine.start() }
    }

    func start() throws {
        wantRunning = true
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default)
        try session.setActive(true)
        if !engine.isRunning { try engine.start() }
    }

    func pause() {
        wantRunning = false
        engine.pause()
    }

    /// Speed and pitch move together (slowed, nightcore): 0.25 to 2.
    func setSpeed(_ speed: Double) { varispeed.rate = Float(min(2, max(0.25, speed))) }

    func setReverb(_ on: Bool) {
        reverb.bypass = !on
        // The reverb takes some of the loudness; this puts a little back, eased in.
        ramp(to: on ? 1.12 : 1.0)
    }

    private var rampTimer: Timer?

    private func ramp(to target: Float) {
        rampTimer?.invalidate()
        let mixer = engine.mainMixerNode
        let start = mixer.outputVolume
        var step = 0
        rampTimer = Timer.scheduledTimer(withTimeInterval: 0.03, repeats: true) { timer in
            step += 1
            mixer.outputVolume = start + (target - start) * Float(step) / 10
            if step >= 10 { timer.invalidate() }
        }
    }

    /// Ten band gains in decibels, -12 to 12.
    func setEQ(_ gains: [Double], changedFrom old: [Double]? = nil) {
        for (band, gain) in gains.prefix(10).enumerated() where old == nil || band >= old!.count || old![band] != gain {
            eq.bands[band].gain = Float(min(12, max(-12, gain)))
        }
    }
}
