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
    /// Catches what an equalizer boost or the echo pushes past full, so it
    /// can't crackle. Out of the way otherwise.
    private let limiter = AVAudioUnitEffect(audioComponentDescription: AudioComponentDescription(
        componentType: kAudioUnitType_Effect, componentSubType: kAudioUnitSubType_PeakLimiter,
        componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0))
    static let eqFrequencies: [Float] = [32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
    private static let chunk: UInt32 = 4096
    private let scratch = UnsafeMutablePointer<Float>.allocate(capacity: Int(AudioOut.chunk) * 2)

    /// `feed`: the tests' own sound in place of the engine's.
    init(feed: ((UnsafeMutablePointer<Float>, UInt32) -> Void)? = nil) {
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
                if let feed { feed(scratch, n) } else { _ = spotifast_render(scratch, n) }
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
        limiter.bypass = true
        engine.attach(limiter)
        engine.connect(source, to: varispeed, format: format)
        engine.connect(varispeed, to: eq, format: format)
        engine.connect(eq, to: reverb, format: format)
        engine.connect(reverb, to: limiter, format: format)
        engine.connect(limiter, to: engine.mainMixerNode, format: format)
        watchEngine()
    }

    private var wantRunning = false
    var isRunning: Bool { engine.isRunning }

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
        reverb.reset()
        guard wantRunning else { return }
        try? AVAudioSession.sharedInstance().setActive(true)
        if !engine.isRunning { try? engine.start() }
    }

    func start() throws {
        wantRunning = true
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default)
        // Spotify's own rate, where the output can: a wire or a car then gets
        // the sound as it is, not worked over to another rate.
        try? session.setPreferredSampleRate(AudioOut.rate)
        try session.setActive(true)
        if !engine.isRunning { try engine.start() }
    }

    func pause() {
        wantRunning = false
        engine.pause()
        // Nothing of the echo is left for when it plays again.
        reverb.reset()
        gate(1)
    }

    // MARK: The voice in the song (Sing)

    /// Between the song and its speed, only while Sing is on: off, the sound
    /// goes the way it always did.
    private var voice: AVAudioUnitEffect?
    private var voiceWanted = false
    /// How much of the voice is left, 0 to 1.
    var voiceLevel = 1.0 { didSet { if let voice { VoiceCut.set(voiceLevel, on: voice) } } }
    /// How much later the sound is heard for it, in seconds of the song.
    private(set) var voiceDelay = 0.0

    /// Puts it in the sound's way, or takes it out. False when iOS wouldn't.
    @MainActor @discardableResult
    func cutVoice(_ on: Bool) async -> Bool {
        voiceWanted = on
        var made: AVAudioUnitEffect?
        if on, voice == nil {
            made = await VoiceCut.make()
            guard made != nil else { return false }
        }
        // Tapped again meanwhile.
        guard voiceWanted == on, (voice != nil) != on else { return voiceWanted == on }
        // Changed in a moment of silence, or it's heard as a click.
        if engine.isRunning {
            engine.mainMixerNode.outputVolume = 0
            try? await Task.sleep(for: .milliseconds(40))
            guard voiceWanted == on, (voice != nil) != on else {
                engine.mainMixerNode.outputVolume = loudness * gateLevel * sleepLevel
                return voiceWanted == on
            }
        }
        let format = AVAudioFormat(standardFormatWithSampleRate: AudioOut.rate, channels: 2)!
        engine.pause()
        engine.disconnectNodeOutput(source)
        if let made {
            VoiceCut.set(voiceLevel, on: made)
            engine.attach(made)
            engine.connect(source, to: made, format: format)
            engine.connect(made, to: varispeed, format: format)
            voice = made
            voiceDelay = made.auAudioUnit.latency
        } else if let old = voice {
            engine.disconnectNodeOutput(old)
            engine.detach(old)
            engine.connect(source, to: varispeed, format: format)
            voice = nil
            voiceDelay = 0
        }
        if wantRunning { try? engine.start() }
        engine.mainMixerNode.outputVolume = loudness * gateLevel * sleepLevel
        return true
    }

    // MARK: The echo after the sound

    /// 1 lets the sound through, 0 is silence.
    private var gateLevel: Float = 1
    /// Goes down before the sleep timer stops the music (see `SleepFade`).
    var sleepLevel: Float = 1 {
        didSet { if sleepLevel != oldValue { engine.mainMixerNode.outputVolume = loudness * gateLevel * sleepLevel } }
    }
    private var loudness: Float = 1
    private var gateTimer: Timer?
    private var held = false
    private var unlessSound = false

    private func gate(_ level: Float) {
        gateTimer?.invalidate()
        gateTimer = nil
        gateLevel = level
        engine.mainMixerNode.outputVolume = loudness * level * sleepLevel
    }

    private func fade(over seconds: Double, then: @escaping () -> Void) {
        gateTimer?.invalidate()
        let from = gateLevel, steps = max(1, Int(seconds / 0.02))
        var step = 0
        let timer = Timer(timeInterval: 0.02, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            step += 1
            self.gateLevel = from * (1 - Float(step) / Float(steps))
            self.engine.mainMixerNode.outputVolume = self.loudness * self.gateLevel * self.sleepLevel
            if step >= steps { timer.invalidate(); self.gateTimer = nil; then() }
        }
        RunLoop.main.add(timer, forMode: .common)
        gateTimer = timer
    }

    /// Fades the reverb's echo out and clears it: the music stopped feeding
    /// it (a stall, another song, a seek), and alone it rings on eerily.
    /// `unlessSound`: a stall, which ends when the sound is back.
    func dropEcho(over seconds: Double, unlessSound: Bool = false) {
        guard !reverb.bypass, engine.isRunning, !held else { return }
        self.unlessSound = unlessSound
        fade(over: seconds) { [weak self] in
            self?.reverb.reset()
            self?.gate(1)
        }
    }

    /// The sound is back before the echo was gone.
    func keepSound() { if gateTimer != nil, unlessSound, !held { gate(1) } }

    /// Silence now, whatever still waits to be heard, until `letThrough`.
    /// The output stays on, so iOS lets the app go on in the background.
    func hold() {
        guard !held else { return }
        held = true
        fade(over: 0.12) { [weak self] in self?.reverb.reset() }
    }

    func letThrough() {
        guard held else { return }
        held = false
        gate(1)
    }

    /// Speed and pitch move together (slowed, nightcore): 0.25 to 2.
    func setSpeed(_ speed: Double) { varispeed.rate = Float(min(2, max(0.25, speed))) }

    func setReverb(_ on: Bool) {
        reverb.bypass = !on
        limiter.bypass = reverb.bypass && boost <= 0
        // The reverb takes some of the loudness; this puts a little back, eased in.
        ramp(to: on ? 1.12 : 1.0)
    }

    private var rampTimer: Timer?

    private func ramp(to target: Float) {
        rampTimer?.invalidate()
        let start = loudness
        var step = 0
        rampTimer = Timer.scheduledTimer(withTimeInterval: 0.03, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            step += 1
            self.loudness = start + (target - start) * Float(step) / 10
            self.engine.mainMixerNode.outputVolume = self.loudness * self.gateLevel * self.sleepLevel
            if step >= 10 { timer.invalidate() }
        }
    }

    /// Ten band gains in decibels, -12 to 12.
    func setEQ(_ gains: [Double], changedFrom old: [Double]? = nil) {
        for (band, gain) in gains.prefix(10).enumerated() where old == nil || band >= old!.count || old![band] != gain {
            eq.bands[band].gain = Float(min(12, max(-12, gain)))
        }
        boost = gains.prefix(10).max() ?? 0
        eq.globalGain = Self.room(for: boost)
        limiter.bypass = reverb.bypass && boost <= 0
    }

    private var boost = 0.0
    /// Songs come in close to full, so a boost needs room above them: half of
    /// it from turning down the whole, the rest from the limiter. All of it
    /// from turning down made boosts sound weak.
    static func room(for boost: Double) -> Float { Float(-min(6, max(0, boost) / 2)) }

    /// For the tests: the whole way of the sound, worked out without a speaker.
    func rendered(frames: Int) throws -> [Float] {
        let format = AVAudioFormat(standardFormatWithSampleRate: Self.rate, channels: 2)!
        engine.stop()
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 1024)
        try engine.start()
        defer { engine.stop() }
        guard let buffer = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: 1024) else { return [] }
        var out: [Float] = []
        while out.count < frames {
            guard try engine.renderOffline(1024, to: buffer) == .success, let left = buffer.floatChannelData?[0] else { break }
            out += UnsafeBufferPointer(start: left, count: Int(buffer.frameLength))
        }
        return out
    }
}
