import AVFoundation
import AudioToolbox
import CoreML

// How well and how fast iOS's own sound unit turns voices down.
// Usage: sing VOICE.wav (mono or stereo). The music is made here.
let rate = 44_100.0
func out(_ s: String) { print(s); fflush(stdout) }

func voice(_ path: String) throws -> [Float] {
    let file = try AVAudioFile(forReading: URL(fileURLWithPath: path))
    let to = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!
    let source = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
    try file.read(into: source)
    let converter = AVAudioConverter(from: file.processingFormat, to: to)!
    let room = AVAudioFrameCount(Double(file.length) * rate / file.processingFormat.sampleRate) + 4096
    let result = AVAudioPCMBuffer(pcmFormat: to, frameCapacity: room)!
    var given = false
    converter.convert(to: result, error: nil) { _, status in
        if given { status.pointee = .endOfStream; return nil }
        given = true; status.pointee = .haveData; return source
    }
    return Array(UnsafeBufferPointer(start: result.floatChannelData![0], count: Int(result.frameLength)))
}

func music(_ n: Int) -> ([Float], [Float]) {
    var l = [Float](repeating: 0, count: n), r = l
    let chords: [[Double]] = [[110, 220, 277.2, 329.6], [146.8, 220, 293.7, 370], [164.8, 247, 329.6, 415.3], [110, 220, 277.2, 440]]
    var seed: UInt64 = 7
    for i in 0..<n {
        let t = Double(i) / rate, beat = t * 2, into = beat - beat.rounded(.down)
        var a = 0.0, b = 0.0
        for (k, f) in chords[Int(t / 2) % 4].enumerated() {
            for h in 1...5 {
                let s = sin(2 * .pi * f * Double(h) * t) / Double(h * h) * 0.06
                a += s * (k % 2 == 0 ? 1.2 : 0.7); b += s * (k % 2 == 0 ? 0.7 : 1.2)
            }
        }
        seed = seed &* 6364136223846793005 &+ 1442695040888963407
        let noise = Double(Int64(bitPattern: seed)) / Double(Int64.max)
        let hat = noise * exp(-into * 25) * 0.12, kick = sin(2 * .pi * 55 * into / 2) * exp(-into * 9) * 0.35
        l[i] = Float(a + hat + kick); r[i] = Float(b + hat * 0.7 + kick)
    }
    return (l, r)
}

func power(_ x: [Float]) -> Double { x.reduce(0) { $0 + Double($1) * Double($1) } / Double(max(1, x.count)) }
func db(_ x: Double) -> String { String(format: "%.1f dB", 10 * log10(max(x, 1e-12))) }

func run(_ name: String, _ inL: [Float], _ inR: [Float], mix: Float, model: Float, block: AVAudioFrameCount) throws -> ([Float], [Float])? {
    let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!
    let engine = AVAudioEngine()
    let unit = AVAudioUnitEffect(audioComponentDescription: AudioComponentDescription(
        componentType: kAudioUnitType_Effect, componentSubType: kAudioUnitSubType_AUSoundIsolation,
        componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0))
    var at = 0
    let source = AVAudioSourceNode(format: format) { _, _, frames, list -> OSStatus in
        let b = UnsafeMutableAudioBufferListPointer(list)
        let l = b[0].mData!.assumingMemoryBound(to: Float.self), r = b[1].mData!.assumingMemoryBound(to: Float.self)
        for i in 0..<Int(frames) { l[i] = at < inL.count ? inL[at] : 0; r[i] = at < inR.count ? inR[at] : 0; at += 1 }
        return noErr
    }
    engine.attach(source); engine.attach(unit)
    engine.connect(source, to: unit, format: format); engine.connect(unit, to: engine.mainMixerNode, format: format)
    try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: block)
    let au = unit.audioUnit
    let a = AudioUnitSetParameter(au, 1, kAudioUnitScope_Global, 0, model, 0)
    let b = AudioUnitSetParameter(au, 0, kAudioUnitScope_Global, 0, mix, 0)
    try engine.start()
    let latency = unit.auAudioUnit.latency
    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: block)!
    var l: [Float] = [], r: [Float] = [], times: [Double] = []
    let want = inL.count + Int(latency * rate)
    while l.count < want {
        let t = DispatchTime.now().uptimeNanoseconds
        guard try engine.renderOffline(block, to: buffer) == .success else { out("\(name): render refused"); return nil }
        times.append(Double(DispatchTime.now().uptimeNanoseconds - t) / 1e6)
        l += UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength))
        r += UnsafeBufferPointer(start: buffer.floatChannelData![1], count: Int(buffer.frameLength))
    }
    engine.stop()
    let skip = Int((latency * rate).rounded()), length = Double(block) / rate * 1000
    let sorted = times.dropFirst(3).sorted()
    out(String(format: "%@: set %d %d, latency %.1f ms, block %.1f ms: middle %.2f, 99%% %.2f, worst %.2f ms, first %.1f ms, load %.1f%%",
               name, a, b, latency * 1000, length, sorted[sorted.count / 2], sorted[sorted.count * 99 / 100], sorted.last!, times[0], times.reduce(0, +) / (Double(times.count) * length) * 100))
    return (Array(l[skip..<min(l.count, skip + inL.count)]), Array(r[skip..<min(r.count, skip + inL.count)]))
}

func save(_ path: String, _ l: [Float], _ r: [Float]) throws {
    let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!
    let file = try AVAudioFile(forWriting: URL(fileURLWithPath: path), settings: format.settings)
    let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(l.count))!
    b.frameLength = AVAudioFrameCount(l.count)
    for i in 0..<l.count { b.floatChannelData![0][i] = l[i]; b.floatChannelData![1][i] = r[i] }
    try file.write(from: b)
}

func minus(_ a: [Float], _ b: [Float]) -> [Float] { zip(a, b).map { $0 - $1 } }

out(ProcessInfo.processInfo.operatingSystemVersionString)
var wanted = AudioComponentDescription(componentType: kAudioUnitType_Effect, componentSubType: kAudioUnitSubType_AUSoundIsolation,
                                       componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0)
guard let component = AudioComponentFindNext(nil, &wanted) else { out("NOT HERE"); exit(0) }
var probe: AudioUnit?
AudioComponentInstanceNew(component, &probe)
var ids = [AudioUnitParameterID](repeating: 0, count: 64), idSize = UInt32(64 * 4)
AudioUnitGetProperty(probe!, kAudioUnitProperty_ParameterList, kAudioUnitScope_Global, 0, &ids, &idSize)
for id in ids.prefix(Int(idSize) / 4) {
    var info = AudioUnitParameterInfo(), size = UInt32(MemoryLayout<AudioUnitParameterInfo>.size)
    AudioUnitGetProperty(probe!, kAudioUnitProperty_ParameterInfo, kAudioUnitScope_Global, id, &info, &size)
    out("parameter \(id) \(info.cfNameString?.takeUnretainedValue() as String? ?? "?"): \(info.minValue) to \(info.maxValue), default \(info.defaultValue)")
}

/// How the remover did, all in one line: `music` is the right answer.
func judge(_ name: String, _ ol: [Float], _ or: [Float], _ ml: [Float], _ mr: [Float], _ v: [Float]) {
    let n = min(ol.count, ml.count), left = (0..<n).map { ol[$0] - ml[$0] }, right = (0..<n).map { or[$0] - mr[$0] }
    var dot = 0.0, all = 0.0
    for i in 0..<n { dot += Double(left[i]) * Double(v[i]); all += Double(v[i]) * Double(v[i]) }
    // What's wrong in each twentieth of a second, next to how loud the voice was there.
    let piece = 2_205, whole = power(v)
    var each: [Double] = [], quiet: [Double] = []
    for p in 0..<(n / piece) {
        let at = p * piece..<(p + 1) * piece, sung = power(Array(v[at])), wrong = power(Array(left[at]))
        if sung > whole * 0.05 { each.append(10 * log10(max(wrong, 1e-12) / sung)) } else { quiet.append(10 * log10(max(wrong, 1e-12) / whole)) }
    }
    each.sort(); quiet.sort()
    func part(_ x: [Double], _ s: Double) -> Double { x.isEmpty ? 0 : x[min(x.count - 1, Int(Double(x.count) * s))] }
    out(String(format: "RESULT %@: music right by %.1f / %.1f dB, voice left %@, while sung: middle %.1f, worst tenth %.1f dB, swing %.1f dB, between words %.1f dB",
               name, -10 * log10(power(left) / power(ml)), -10 * log10(power(right) / power(mr)), db(pow(dot / all, 2)),
               part(each, 0.5), part(each, 0.9), part(each, 0.9) - part(each, 0.1), part(quiet, 0.5)))
}

let model = try MLModel.compileModel(at: URL(fileURLWithPath: CommandLine.arguments[1]))
for path in CommandLine.arguments.dropFirst(2) {
    var v = try voice(path)
    let (ml, mr) = music(min(v.count, Int(rate) * 14))
    v = Array(v.prefix(ml.count))
    let gain = Float((power(ml) / max(power(v), 1e-9)).squareRoot())
    v = v.map { $0 * gain }
    let l = zip(ml, v).map { $0 + $1 }, r = zip(mr, v).map { $0 + $1 }
    let base = path.replacingOccurrences(of: ".wav", with: "")
    out("== \((path as NSString).lastPathComponent), \(Double(v.count) / rate) s")
    judge("untouched", l, r, ml, mr, v)
    for (kind, called) in [(Float(1), "iOS standard"), (Float(0), "iOS high")] {
        if let (a, b) = try run(called, l, r, mix: -100, model: kind, block: 1024) { judge(called, a, b, ml, mr, v); try save(base + "-\(called).wav", a, b) }
        if let (a, _) = try run(called + ", music alone", ml, mr, mix: -100, model: kind, block: 1024) { out("RESULT \(called): harm to music alone \(db(power(minus(a, ml)) / power(ml)))") }
    }
    func mine(_ name: String, _ it: Mdx, _ step: Double, _ future: Double) throws {
        let x = try it.song(l, r, step: step, future: future)
        judge(name, minus(l, x[0]), minus(r, x[1]), ml, mr, v)
        if future == 1 { try save(base + "-song remover.wav", minus(l, x[0]), minus(r, x[1])) }
    }
    for n in [7_680, 6_144] {
        let it = try Mdx(model, n: n, units: .all)
        try mine("song remover \(n), knows 2 s ahead", it, 1.9, 2)
        let alone = try it.song(ml, mr, step: 1.9, future: 2)
        out("RESULT song remover \(n): harm to music alone \(db(power(alone[0]) / power(ml)))")
    }
    let it = try Mdx(model, n: 7_680, units: .all)
    for future in [1, 0.5, 0.25, 0.1] { try mine("song remover, knows \(future) s ahead", it, 1, future) }
}
let silent = [Float](repeating: 0.01, count: Mdx.window)
for (units, called) in [(MLComputeUnits.all, "all"), (.cpuAndNeuralEngine, "neural engine"), (.cpuAndGPU, "graphics"), (.cpuOnly, "processor")] {
    let it = try Mdx(model, n: 7_680, units: units), since = Date()
    for _ in 0..<4 { _ = try it.voice([silent, silent]) }
    out(String(format: "SPEED %@: first %.0f, then %.0f ms for a window of 5.9 s; all of it %.0f ms", called, it.took[0], it.took[1...].min()!, Date().timeIntervalSince(since) * 250))
}
