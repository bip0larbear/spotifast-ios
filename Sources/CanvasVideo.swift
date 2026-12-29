import AVFoundation
import SwiftUI

/// Canvas: the short looping video some songs have, behind Now Playing as in
/// Spotify's app. The link comes through the playback connection (one small
/// question per song), never the Web API, so it uses none of that budget.
/// Asked only while Now Playing is open and the song has stayed a moment;
/// the answer and the video are kept on the phone.
@MainActor final class CanvasStore: ObservableObject {
    static let shared = CanvasStore()
    static let onKey = "canvasOn", wifiKey = "canvasWifiOnly"

    private struct Video: Equatable { let uri: String; let file: URL }
    @Published private var video: Video?

    func file(for uri: String) -> URL? { video?.uri == uri ? video?.file : nil }

    nonisolated static var folder: URL { Storage.caches.appendingPathComponent("canvas", isDirectory: true) }
    /// About 60 videos; the ones not seen for longest go first.
    nonisolated static let room: Int64 = 200_000_000
    nonisolated static let biggest: Int64 = 30_000_000

    /// How fast the video runs: a touch quicker or slower with the song's
    /// speed, always by the same little. At the song's own 1.5× it raced.
    nonisolated static func rate(speed: Double) -> Float { speed > 1.001 ? 1.15 : speed < 0.999 ? 0.85 : 1 }

    /// The song's id, when its link is a song's.
    nonisolated static func id(_ uri: String) -> String? {
        let parts = uri.split(separator: ":")
        guard parts.count == 3, parts[1] == "track", let id = parts.last, id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else { return nil }
        return String(id)
    }

    /// Whether Spotify has said this song has no video.
    nonisolated static func hasNone(_ uri: String) -> Bool {
        guard let id = id(uri) else { return true }
        return FileManager.default.fileExists(atPath: folder.appendingPathComponent(id + ".none").path)
    }

    func load(model: AppModel) async {
        let uri = model.uri
        guard video?.uri != uri, let file = await find(model: model), uri == model.uri else { return }
        video = Video(uri: uri, file: file)
    }

    /// The song being looked for: Now Playing and the Lock Screen ask once between them.
    private var asking: String?

    /// The song's video on this phone, fetched the first time.
    func find(model: AppModel) async -> URL? {
        let uri = model.uri
        guard let id = Self.id(uri), uri != AppModel.sampleUri else { return nil }
        while asking == uri {
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled, uri == model.uri else { return nil }
        }
        asking = uri
        defer { if asking == uri { asking = nil } }
        if Demo.on {
            if ProcessInfo.processInfo.arguments.contains("-demoCanvas") { return await Demo.canvas() }
            return nil
        }
        let files = FileManager.default
        let kept = Self.folder.appendingPathComponent(id + ".mp4"), none = Self.folder.appendingPathComponent(id + ".none")
        if files.fileExists(atPath: kept.path) {
            // Seen now: the last to go when room runs short.
            try? files.setAttributes([.modificationDate: Date()], ofItemAtPath: kept.path)
            return kept
        }
        if files.fileExists(atPath: none.path) { return nil }
        // Skipping through songs asks nothing, and the song comes first: the
        // video waits until plenty of sound is ready.
        repeat {
            try? await Task.sleep(for: .seconds(1.2))
            guard !Task.isCancelled, uri == model.uri else { return nil }
        } while !model.soundIsAhead
        // A nearly full phone keeps no videos; the cover stays.
        if await Task.detached(operation: { Storage.isTight }).value { return nil }
        do {
            let link = try await model.canvasLink(uri)
            try? files.createDirectory(at: Self.folder, withIntermediateDirectories: true)
            guard let link, let url = URL(string: link), url.scheme == "https" else {
                try? Data().write(to: none)
                return nil
            }
            var request = URLRequest(url: url)
            // Not in Low Data Mode, nor on cellular when Settings says so.
            request.allowsConstrainedNetworkAccess = false
            // Gives way to the music and covers.
            request.networkServiceType = .background
            request.allowsExpensiveNetworkAccess = !UserDefaults.standard.bool(forKey: Self.wifiKey)
            let (temp, response) = try await URLSession.shared.download(for: request)
            defer { try? files.removeItem(at: temp) }
            let size = (try? files.attributesOfItem(atPath: temp.path)[.size] as? NSNumber)?.int64Value ?? 0
            guard (response as? HTTPURLResponse)?.statusCode == 200, size > 0, size <= Self.biggest else { return nil }
            try? files.removeItem(at: kept)
            try files.moveItem(at: temp, to: kept)
            Task.detached(priority: .background) { Self.trim() }
            return kept
        } catch {
            // The cover stays; asked again the next time this song shows.
            return nil
        }
    }

    /// Keeps the folder within its room, and forgets "no Canvas" after a week.
    nonisolated static func trim(_ folder: URL = CanvasStore.folder, room: Int64 = CanvasStore.room) {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey]
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys)) ?? []
        let known = files.map { url -> (url: URL, date: Date, size: Int64) in
            let values = try? url.resourceValues(forKeys: Set(keys))
            return (url, values?.contentModificationDate ?? .distantPast, Int64(values?.fileSize ?? 0))
        }
        for file in known where file.url.pathExtension == "none" && Date().timeIntervalSince(file.date) > 7 * 24 * 3600 {
            try? FileManager.default.removeItem(at: file.url)
        }
        var total: Int64 = 0
        for file in known.filter({ $0.url.pathExtension == "mp4" }).sorted(by: { $0.date > $1.date }) {
            total += file.size
            if total > room { try? FileManager.default.removeItem(at: file.url) }
        }
    }
}

extension AppModel {
    /// The song's Canvas link, or nil when it has none. Never logged.
    func canvasLink(_ uri: String) async throws -> String? {
        guard let engine, signedInAs != nil else { throw CancellationError() }
        return try await Task.detached { try engine.canvas(link: uri) }.value
    }
}

/// A silent, looping video that pauses with the song.
struct LoopingVideo: UIViewRepresentable {
    let file: URL
    /// 0 stands still.
    let rate: Float

    func makeUIView(context: Context) -> LoopingVideoView { LoopingVideoView() }
    func updateUIView(_ view: LoopingVideoView, context: Context) { view.show(file, rate: rate) }
    static func dismantleUIView(_ view: LoopingVideoView, coordinator: ()) { view.stop() }
}

final class LoopingVideoView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    private var player: AVQueuePlayer?
    private var looper: AVPlayerLooper?
    private var file: URL?

    func show(_ url: URL, rate: Float) {
        if url != file {
            stop()
            file = url
            MemoryWatch.shared.step("video on")
            ResourceUse.open.insert("video")
            let queue = AVQueuePlayer()
            // Only ever a picture: no sound, no AirPlay, and the phone may sleep.
            queue.isMuted = true
            queue.allowsExternalPlayback = false
            queue.preventsDisplaySleepDuringVideoPlayback = false
            looper = AVPlayerLooper(player: queue, templateItem: AVPlayerItem(url: url))
            player = queue
            (layer as? AVPlayerLayer)?.videoGravity = .resizeAspectFill
            (layer as? AVPlayerLayer)?.player = queue
        }
        guard let player, player.rate != rate else { return }
        if rate > 0 { player.defaultRate = rate; player.rate = rate } else { player.pause() }
    }

    func stop() {
        player?.pause()
        looper?.disableLooping()
        (layer as? AVPlayerLayer)?.player = nil
        if file != nil { MemoryWatch.shared.step("video off"); ResourceUse.open.remove("video") }
        looper = nil; player = nil; file = nil
    }
}

/// The video filling Now Playing, shaded in the theme's manner (`CanvasLook`).
/// On a wide screen it stands where the cover does instead (it's a tall video).
struct CanvasBackdrop: View {
    let file: URL
    let rate: Float
    @ObservedObject var clock: PlaybackClock
    /// Pan and zoom over the song, on themes whose art drifts.
    let drifts: Bool
    let durationMs: Double
    /// Left alone: dark only behind the one row at the very bottom.
    var idle = false
    var look = CanvasLook.spotify
    /// The theme's own dark.
    var base = Color.black

    static func isWide(_ size: CGSize) -> Bool { size.width > size.height && size.width >= 600 }

    var body: some View {
        GeometryReader { geo in
            if !Self.isWide(geo.size) {
                LoopingVideo(file: file, rate: rate)
                    .modifier(ArtDrift(progress: drifts ? clock.ms / max(1, durationMs) : nil))
                    .frame(width: geo.size.width, height: geo.size.height)
                    .mask {
                        // Melting into the blurred cover behind it, where the controls are.
                        ZStack {
                            LinearGradient(stops: [.init(color: .black, location: 0.42), .init(color: look == .melt ? .clear : .black, location: 0.62)],
                                           startPoint: .top, endPoint: .bottom)
                            Color.black.opacity(idle ? 1 : 0)
                        }
                    }
                    .overlay(CanvasShade(look: look, base: base, idle: idle))
                    .clipped()
            }
        }
        .accessibilityHidden(true)
    }
}

extension CanvasStore {
    /// The picture size of a song's kept video, like "720 × 1280".
    static func size(of uri: String) async -> String? {
        guard let id = id(uri) else { return nil }
        let file = folder.appendingPathComponent(id + ".mp4")
        guard FileManager.default.fileExists(atPath: file.path),
              let track = try? await AVURLAsset(url: file).loadTracks(withMediaType: .video).first,
              let size = try? await track.load(.naturalSize) else { return nil }
        return "\(Int(size.width)) × \(Int(size.height))"
    }
}

/// Settings > Canvas.
struct CanvasSection: View {
    @AppStorage(CanvasStore.onKey) private var on = true
    @AppStorage(CanvasStore.wifiKey) private var wifiOnly = false
    @AppStorage(LockCanvas.key) private var onLock = false
    @AppStorage(CanvasRest.key) private var rest = CanvasRest.usual
    @ObservedObject private var lock = LockCanvas.shared
    var body: some View {
        Section {
            Toggle("Canvas videos", isOn: $on).accessibilityIdentifier("canvasOn")
            if on {
                Toggle("Download only on Wi-Fi", isOn: $wifiOnly).accessibilityIdentifier("canvasWifiOnly")
                if LockCanvas.can {
                    Toggle("On the Lock Screen too", isOn: $onLock).accessibilityIdentifier("canvasOnLock")
                        .onChange(of: onLock) { LockCanvas.noteSettings() }
                    if onLock {
                        Text(LockCanvas.stillBecause.map { "\($0) on this device, so iOS won't play it there." } ?? lock.step.words)
                            .font(.footnote).foregroundStyle(.secondary).accessibilityIdentifier("canvasOnLockStep")
                    }
                }
                Picker("Hide the buttons", selection: $rest) {
                    ForEach(CanvasRest.choices, id: \.self) { Text(CanvasRest.name($0)).tag($0) }
                }
                .accessibilityIdentifier("canvasIdleAfter")
            }
        } header: { Text("Canvas") } footer: {
            Text("Some songs have a short looping video behind Now Playing. Tap the small cover by the title for the album cover instead. Left alone, the buttons make room for it and the line being sung stays; tap the video to do either yourself. Each video is a few MB the first time, then it's kept on this device."
                 + (LockCanvas.can ? "\n\nOn the Lock Screen it plays in place of the cover. iOS keeps it still in Low Power Mode, with Reduce Motion, or with Auto-Play Animated Images off." : ""))
        }
    }
}

extension Demo {
    /// Silence, played for real: iOS shows its player only for an app with sound on.
    private static var sound: AVAudioPlayer?
    static func startSound() -> Bool {
        guard on, ProcessInfo.processInfo.arguments.contains("-demoSound") else { return false }
        func bytes(_ n: UInt32) -> Data { withUnsafeBytes(of: n.littleEndian) { Data($0) } }
        // One second, 8000 samples of 16 bits, one channel.
        var wav = Data("RIFF".utf8) + bytes(36 + 16000) + Data("WAVEfmt ".utf8) + bytes(16)
        wav += Data([1, 0, 1, 0]) + bytes(8000) + bytes(16000) + Data([2, 0, 16, 0])
        wav += Data("data".utf8) + bytes(16000) + Data(count: 16000)
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        try? AVAudioSession.sharedInstance().setActive(true)
        sound = try? AVAudioPlayer(data: wav)
        sound?.numberOfLoops = -1
        return sound?.play() ?? false
    }

    /// Made once, however often it's asked for: two at a time spoiled the file.
    private static let making = Task { await makeCanvas() }
    static func canvas() async -> URL? { await making.value }

    /// A made-up video for tests: colours sliding down, one second.
    private static func makeCanvas() async -> URL? {
        await video(named: "demo-canvas.mp4", frames: 30) { _, y, n in
            ((y + n * 4) / 40) % 2 == 0 ? (40, 90, 200) : (220, 160, 60)
        }
    }

    /// Writes a small looping video, `color` giving red, green and blue at x, y, frame.
    static func video(named name: String, frames: Int, color: (Int, Int, Int) -> (UInt8, UInt8, UInt8)) async -> URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try? FileManager.default.removeItem(at: url)
        let w = 180, h = 320
        guard let writer = try? AVAssetWriter(outputURL: url, fileType: .mp4) else { return nil }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: w, AVVideoHeightKey: h])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        writer.add(input)
        guard writer.startWriting() else { return nil }
        writer.startSession(atSourceTime: .zero)
        for n in 0..<frames {
            while !input.isReadyForMoreMediaData { try? await Task.sleep(for: .milliseconds(10)) }
            var buffer: CVPixelBuffer?
            CVPixelBufferCreate(nil, w, h, kCVPixelFormatType_32BGRA, nil, &buffer)
            guard let buffer else { return nil }
            CVPixelBufferLockBaseAddress(buffer, [])
            if let base = CVPixelBufferGetBaseAddress(buffer)?.assumingMemoryBound(to: UInt8.self) {
                let row = CVPixelBufferGetBytesPerRow(buffer)
                for y in 0..<h {
                    for x in 0..<w {
                        let p = y * row + x * 4, c = color(x, y, n)
                        base[p] = c.2; base[p + 1] = c.1; base[p + 2] = c.0; base[p + 3] = 255
                    }
                }
            }
            CVPixelBufferUnlockBaseAddress(buffer, [])
            adaptor.append(buffer, withPresentationTime: CMTime(value: Int64(n), timescale: 30))
        }
        input.markAsFinished()
        await writer.finishWriting()
        return writer.status == .completed ? url : nil
    }
}
