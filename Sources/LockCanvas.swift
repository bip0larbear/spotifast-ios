import Accessibility
import AVFoundation
import MediaPlayer
import SwiftUI

/// The song's Canvas in place of the still cover in Apple's own player on the
/// Lock Screen (iOS 26), for those who switch it on. iOS takes a 3:4 video only
/// and a Canvas is taller, so a copy is cut from its middle and kept beside it.
@MainActor
final class LockCanvas: ObservableObject {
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
    /// A song that came to nothing: when to try again, and how often it was.
    private var again: (uri: String, at: Date, tries: Int)?

    /// How it stands with the song playing now, for Settings and the log.
    enum Step: Equatable {
        case waiting, working, none, failed, given, taken
        var words: String {
            switch self {
            case .waiting: "Play a song that has a Canvas to see it there."
            case .working: "Getting this song's video ready…"
            case .none: "This song has no Canvas."
            case .failed: "This song's video couldn't be made ready. It's tried again while the song plays."
            case .given: "This song's video is ready. iOS takes it once the Lock Screen shows."
            case .taken: "iOS has taken this song's video for the Lock Screen."
            }
        }
    }
    @Published private(set) var step = Step.waiting

    /// What on this phone makes iOS keep the picture still, in Settings' own words.
    static var stillBecause: String? {
        if ProcessInfo.processInfo.isLowPowerModeEnabled { return "Low Power Mode is on" }
        if UIAccessibility.isReduceMotionEnabled { return "Reduce Motion is on" }
        if #available(iOS 18, *), !AccessibilitySettings.animatedImagesEnabled { return "Auto-Play Animated Images is off" }
        return nil
    }

    /// After a try that failed: soon at first, then seldom, and at last not at all.
    nonisolated static func wait(after tries: Int) -> TimeInterval? { tries <= 5 ? 5 * pow(2, Double(tries - 1)) : nil }

    /// For the log: whether it's wanted here, and what would keep it still.
    static func noteSettings() {
        DayLog.note("Lock Screen video", !can ? "not on this iOS" : !on ? "off" : "on" + (stillBecause.map { ", stays still: \($0)" } ?? ""))
    }

    private func show(_ new: Step) { if step != new { step = new } }

    /// What Apple's player is told besides the song; nothing without a video.
    func info(for uri: String) -> [String: Any] { Self.on && ready?.uri == uri ? ready?.info ?? [:] : [:] }

    /// From the player's ticker: does nothing unless switched on.
    func tick(_ model: AppModel) {
        guard Self.can else { return }
        let uri = model.uri
        guard Self.on, model.playing, !model.mirroring, !uri.isEmpty else {
            if !Self.on {
                // Forgotten altogether, so switching it on again starts afresh.
                working?.task.cancel(); working = nil; again = nil
                show(.waiting)
                if ready != nil { ready = nil; model.tellSystemAgain() }
            }
            return
        }
        if working?.uri != uri { working?.task.cancel(); working = nil }
        guard ready?.uri != uri, working == nil else { return }
        if let again, again.uri == uri, Date() < again.at { return }
        show(.working)
        working = (uri, Task { [weak model] in
            guard let model else { return }
            let found = await CanvasStore.shared.find(model: model)
            guard !Task.isCancelled, model.uri == uri else { return }
            guard let file = found else {
                if CanvasStore.hasNone(uri) { self.show(.none) } else { self.missed(uri, "no video yet") }
                return
            }
            let start = Date()
            DayLog.note("Lock Screen video", "being made, app \(UIApplication.shared.applicationState == .active ? "open" : "away")")
            do {
                let video = try await Self.cut(file)
                let still = try await Self.still(video)
                guard !Task.isCancelled, model.uri == uri else { return }
                self.ready = (uri, Self.artwork(id: uri, video: video, still: still))
                self.again = nil
                model.tellSystemAgain()
                self.show(.given)
                let size = "\(Int(still.size.width))×\(Int(still.size.height))"
                DayLog.note("Lock Screen video", String(format: "ready in %.1f s, ", Date().timeIntervalSince(start)) + size
                            + (Self.stillBecause.map { ", stays still: \($0)" } ?? ""))
            } catch {
                guard !Task.isCancelled else { return }
                self.missed(uri, "not cut: \((error as NSError).domain) \((error as NSError).code)")
            }
        })
    }

    private func taken(_ id: String) { if ready?.uri == id { show(.taken) } }

    private func missed(_ uri: String, _ why: String) {
        let tries = (again?.uri == uri ? again?.tries ?? 0 : 0) + 1
        again = (uri, Self.wait(after: tries).map { Date().addingTimeInterval($0) } ?? .distantFuture, tries)
        working = nil
        show(.failed)
        DayLog.note("Lock Screen video", "\(why), try \(tries), app \(UIApplication.shared.applicationState == .active ? "open" : "away")")
    }

    /// Notes the first time iOS asks for each, per song: whether it ever does.
    private final class Asked: @unchecked Sendable {
        private let lock = NSLock()
        private var seen: Set<String> = []
        func note(_ what: String, _ size: CGSize) {
            lock.lock(); let new = seen.insert(what).inserted; lock.unlock()
            if new { DayLog.note("Lock Screen video", "iOS asked for the \(what), \(Int(size.width))×\(Int(size.height))") }
        }
    }

    /// iOS asks for these on a thread of its own, so nothing here belongs to the main one.
    nonisolated static func artwork(id: String, video: URL, still: UIImage) -> [String: Any] {
        #if compiler(>=6.2)
        if #available(iOS 26, *) {
            let asked = Asked()
            return [MPNowPlayingInfoProperty3x4AnimatedArtwork: MPMediaItemAnimatedArtwork(
                artworkID: id, previewImageRequestHandler: { size, done in
                    asked.note("picture", size)
                    done(still)
                }, videoAssetFileURLRequestHandler: { size, done in
                    asked.note("video", size)
                    Task { @MainActor in shared.taken(id) }
                    done(FileManager.default.fileExists(atPath: video.path) ? video : nil)
                })]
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
        // As long as what was really put in: a hair's difference and iOS refuses it.
        whole.timeRange = CMTimeRange(start: .zero, duration: try await only.load(.duration))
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
