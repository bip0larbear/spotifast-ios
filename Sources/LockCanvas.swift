import AVFoundation
import MediaPlayer
import SwiftUI

/// The song's Canvas in place of the still cover in Apple's own player on the
/// Lock Screen (iOS 26), for those who switch it on. iOS takes a 3:4 video only
/// and a Canvas is taller, so a copy is cut from its middle and kept beside it.
@MainActor
final class LockCanvas {
    static let shared = LockCanvas()
    nonisolated static let key = "canvasOnLock"
    static var on: Bool { UserDefaults.standard.bool(forKey: key) && (UserDefaults.standard.object(forKey: CanvasStore.onKey) as? Bool ?? true) }

    /// Whether this iOS shows such videos at all.
    static let can: Bool = {
        #if compiler(>=6.2)
        if #available(iOS 26, *) { return MPNowPlayingInfoCenter.supportedAnimatedArtworkKeys.contains(MPNowPlayingInfoProperty3x4AnimatedArtwork) }
        #endif
        return false
    }()

    private var ready: (uri: String, info: [String: Any])?
    private var working: (uri: String, task: Task<Void, Never>)?
    /// Cutting can be refused while the app is away: tried again once it's open.
    private var failed: String?

    /// What Apple's player is told besides the song; nothing without a video.
    func info(for uri: String) -> [String: Any] { Self.on && ready?.uri == uri ? ready?.info ?? [:] : [:] }

    /// From the player's ticker: does nothing unless switched on.
    func tick(_ model: AppModel) {
        guard Self.can else { return }
        let uri = model.uri
        guard Self.on, model.playing, !model.mirroring, !uri.isEmpty else {
            if !Self.on, ready != nil { ready = nil; model.tellSystemAgain() }
            return
        }
        if working?.uri != uri { working?.task.cancel(); working = nil }
        guard ready?.uri != uri, working == nil else { return }
        if failed == uri { guard UIApplication.shared.applicationState == .active else { return }; failed = nil }
        working = (uri, Task { [weak model] in
            guard let model, let file = await CanvasStore.shared.find(model: model), !Task.isCancelled else { return }
            let start = Date()
            do {
                let video = try await Self.cut(file)
                let still = try await Self.still(video)
                guard !Task.isCancelled, model.uri == uri else { return }
                self.ready = (uri, Self.artwork(id: uri, video: video, still: still))
                model.tellSystemAgain()
                DayLog.note("Lock Screen video", String(format: "ready in %.1f s", Date().timeIntervalSince(start)))
            } catch {
                self.failed = uri
                self.working = nil
                DayLog.note("Lock Screen video", "not cut: \((error as NSError).domain) \((error as NSError).code), app \(UIApplication.shared.applicationState == .active ? "open" : "away")")
            }
        })
    }

    /// iOS asks for these on a thread of its own, so nothing here belongs to the main one.
    nonisolated static func artwork(id: String, video: URL, still: UIImage) -> [String: Any] {
        #if compiler(>=6.2)
        if #available(iOS 26, *) {
            return [MPNowPlayingInfoProperty3x4AnimatedArtwork: MPMediaItemAnimatedArtwork(
                artworkID: id, previewImageRequestHandler: { _, done in done(still) }, videoAssetFileURLRequestHandler: { _, done in done(video) })]
        }
        #endif
        return [:]
    }

    /// The biggest 3:4 piece from the middle, in even numbers as video needs.
    nonisolated static func piece(of size: CGSize) -> CGRect {
        let w = (min(size.width, size.height * 3 / 4) / 6).rounded(.down) * 6, h = w * 4 / 3
        return CGRect(x: ((size.width - w) / 2).rounded(), y: ((size.height - h) / 2).rounded(), width: w, height: h)
    }

    struct Unreadable: Error {}

    /// The 3:4 copy, made once and kept with the Canvas.
    nonisolated static func cut(_ file: URL) async throws -> URL {
        let out = file.deletingPathExtension().appendingPathExtension("lock.mp4"), files = FileManager.default
        if files.fileExists(atPath: out.path) {
            try? files.setAttributes([.modificationDate: Date()], ofItemAtPath: out.path)
            return out
        }
        let asset = AVURLAsset(url: file)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw Unreadable() }
        let (size, range, fps) = try await track.load(.naturalSize, .timeRange, .nominalFrameRate)
        let piece = piece(of: size)
        guard piece.width > 0 else { throw Unreadable() }
        // Only the picture: whatever sound a file has stays out.
        let only = AVMutableComposition()
        guard let kept = only.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else { throw Unreadable() }
        try kept.insertTimeRange(range, of: track, at: .zero)
        let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: kept)
        layer.setTransform(CGAffineTransform(translationX: -piece.minX, y: -piece.minY), at: .zero)
        let whole = AVMutableVideoCompositionInstruction()
        whole.timeRange = CMTimeRange(start: .zero, duration: range.duration)
        whole.layerInstructions = [layer]
        let cut = AVMutableVideoComposition()
        cut.renderSize = piece.size
        cut.frameDuration = CMTime(value: 1, timescale: CMTimeScale(min(60, max(10, fps.rounded()))))
        cut.instructions = [whole]
        guard let export = AVAssetExportSession(asset: only, presetName: AVAssetExportPresetHighestQuality) else { throw Unreadable() }
        // Half a file must never be taken for a whole one.
        let half = out.deletingLastPathComponent().appendingPathComponent(UUID().uuidString + ".part")
        defer { try? files.removeItem(at: half) }
        export.outputURL = half
        export.outputFileType = .mp4
        export.videoComposition = cut
        await export.export()
        guard export.status == .completed else { throw export.error ?? Unreadable() }
        try? files.removeItem(at: out)
        try files.moveItem(at: half, to: out)
        return out
    }

    nonisolated static func still(_ video: URL) async throws -> UIImage {
        let maker = AVAssetImageGenerator(asset: AVURLAsset(url: video))
        return UIImage(cgImage: try await maker.image(at: .zero).image)
    }
}
