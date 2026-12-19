import AVFoundation
import Foundation
import MediaPlayer
import SwiftUI

/// Hands the engine's events to the main thread.
final class EngineEvents: Listener, @unchecked Sendable {
    weak var model: AppModel?
    func onEvent(event: EngineEvent) {
        Task { @MainActor [weak self] in self?.model?.handle(event) }
    }
}

/// Phase 2: sign in from the PC, play one song with the phone locked.
@MainActor
final class AppModel: ObservableObject {
    @Published var status = "Not signed in"
    @Published var signedInAs: String?
    @Published var playing = false
    @Published var uri = ""
    @Published var busy = false
    @Published var title = ""
    @Published var artist = ""

    private let events = EngineEvents()
    private let audio = AudioOut()
    private var engine: Engine?
    private var resumeAfterInterruption = false
    private var album = ""
    private var durationMs: UInt32 = 0
    private var positionMs: UInt32 = 0
    private var artwork: MPMediaItemArtwork?
    private var coverUrl: String?

    init() {
        events.model = self
        do {
            let dir = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
                .appendingPathComponent("Spotifast", isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            // Songs cached ahead (up to 2 GB) stay off iCloud backups.
            var unbacked = dir
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? unbacked.setResourceValues(values)
            engine = try Engine(dataDir: dir.path, listener: events)
        } catch {
            status = "Engine didn't start: \(error)"
        }
        if engine?.hasSavedSignIn() == true {
            status = "Signing in…"
            try? engine?.signInSaved()
        } else if let saved = Keychain.load() {
            // Reinstalled: the app's folder is new, the Keychain kept the sign-in.
            status = "Signing in…"
            try? engine?.signInWithPairing(pairingJson: saved)
        }
        watchInterruptions()
        setUpLockScreen()
    }

    /// Opens the link from "Set up iPhone app" on the Spotifast page and signs in.
    func pair(link: String) async {
        guard let url = URL(string: link.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            status = "That isn't a link"
            return
        }
        busy = true
        defer { busy = false }
        status = "Getting the sign-in from the computer…"
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            try engine?.signInWithPairing(pairingJson: String(decoding: data, as: UTF8.self))
            status = "Signing in…"
        } catch {
            status = "Couldn't sign in: \(Self.describe(error))"
        }
    }

    func play(link: String) {
        do {
            try audio.start()
            try engine?.play(link: link, positionMs: 0)
        } catch {
            status = "Couldn't play: \(Self.describe(error))"
        }
    }

    func togglePause() {
        if playing { pause() } else { resume() }
    }

    func pause() {
        engine?.pause()
        audio.pause()
    }

    func resume() {
        try? audio.start()
        engine?.resume()
    }

    func handle(_ event: EngineEvent) {
        switch event {
        case .signedIn(let username):
            signedInAs = username
            status = "Signed in. Paste a song link and tap Play."
            if let saved = engine?.savedSignIn() { Keychain.save(saved) }
        case .signInFailed(let message):
            status = "Sign-in failed: \(message)"
        case .loading(let uri):
            self.uri = uri
            status = "Loading…"
        case .playing(let uri, let position):
            self.uri = uri
            positionMs = position
            playing = true
            status = "Playing"
        case .paused(let uri, let position):
            self.uri = uri
            positionMs = position
            playing = false
            status = "Paused"
        case .position(_, let position):
            positionMs = position
        case .track(_, let title, let artist, let album, let duration, let cover):
            self.title = title
            self.artist = artist
            self.album = album
            durationMs = duration
            positionMs = 0
            if cover != coverUrl {
                coverUrl = cover
                artwork = nil
                if let cover { loadCover(cover) }
            }
        case .ended:
            playing = false
            status = "Song ended"
        case .unavailable:
            playing = false
            status = "That song isn't available"
        case .stopped:
            playing = false
        }
        updateLockScreen()
    }

    // MARK: Calls and Siri

    private func watchInterruptions() {
        NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            guard let self,
                  let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
            MainActor.assumeIsolated {
                switch type {
                case .began:
                    self.resumeAfterInterruption = self.playing
                    self.pause()
                case .ended:
                    let options = (note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt).map(AVAudioSession.InterruptionOptions.init) ?? []
                    if self.resumeAfterInterruption && options.contains(.shouldResume) { self.resume() }
                    self.resumeAfterInterruption = false
                @unknown default: break
                }
            }
        }
    }

    // MARK: Lock screen

    private func setUpLockScreen() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in self?.resume(); return .success }
        center.pauseCommand.addTarget { [weak self] _ in self?.pause(); return .success }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in self?.togglePause(); return .success }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let self, let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            self.seek(toMs: UInt32(max(0, event.positionTime * 1000)))
            return .success
        }
        // Back starts the song again. Next waits for the queue (phase 3).
        center.previousTrackCommand.addTarget { [weak self] _ in self?.seek(toMs: 0); return .success }
        center.nextTrackCommand.isEnabled = false
    }

    func seek(toMs ms: UInt32) {
        positionMs = ms
        engine?.seek(positionMs: ms)
        updateLockScreen()
    }

    private func loadCover(_ link: String) {
        guard let url = URL(string: link) else { return }
        Task { [weak self] in
            guard let reply = try? await URLSession.shared.data(from: url),
                  let image = UIImage(data: reply.0) else { return }
            guard let self, self.coverUrl == link else { return }
            self.artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
            self.updateLockScreen()
        }
    }

    private func updateLockScreen() {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: title.isEmpty ? "Spotifast" : title,
            MPMediaItemPropertyArtist: artist,
            MPMediaItemPropertyAlbumTitle: album,
            MPMediaItemPropertyPlaybackDuration: Double(durationMs) / 1000,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: Double(positionMs) / 1000,
            MPNowPlayingInfoPropertyPlaybackRate: playing ? 1.0 : 0.0,
        ]
        if let artwork { info[MPMediaItemPropertyArtwork] = artwork }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    static func describe(_ error: Error) -> String {
        if case EngineError.Failed(let message) = error { return message }
        return error.localizedDescription
    }
}
