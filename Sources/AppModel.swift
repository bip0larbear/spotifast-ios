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

/// A speed the user can pick again: a number and whether reverb is on.
struct SpeedPreset: Codable, Identifiable, Hashable {
    var name: String
    var speed: Double
    var reverb: Bool
    var id: String { name }

    static let builtIn = [
        SpeedPreset(name: "Slowed + reverb", speed: 0.85, reverb: true),
        SpeedPreset(name: "Normal", speed: 1.0, reverb: false),
        SpeedPreset(name: "Nightcore", speed: 1.25, reverb: false),
    ]
}

/// Sign-in, the queue, playback, speed and the lock screen.
@MainActor
final class AppModel: ObservableObject {
    // Sign-in and status
    @Published var status = "Not signed in"
    @Published var signedInAs: String?
    @Published var busy = false

    // What is playing
    @Published var playing = false
    @Published var uri = ""
    @Published var title = ""
    @Published var artist = ""
    @Published var albumName = ""
    @Published var coverUrl: String?
    @Published var durationMs: Double = 0
    /// The position lives in its own object, so a four-times-a-second change
    /// redraws only the bars that show it, not every list.
    let clock = PlaybackClock()
    var positionMs: Double {
        get { clock.ms }
        set { clock.ms = newValue }
    }
    @Published var tint: Color?

    // The queue
    @Published var queue: [Track] = []
    @Published var index = 0
    @Published var shuffle = false
    /// 0 off, 1 repeat the queue, 2 repeat this song.
    @Published var repeatMode = 0
    var repeatAll: Bool { repeatMode == 1 }
    /// A page to show over everything: set by Go to album and Go to artist.
    @Published var openItem: MusicItem?
    @Published var sleepAt: Date?
    @Published var sleepAtEnd = false
    /// A song waiting for "Add to playlist".
    @Published var addTarget: Track?
    @Published var playingFrom = ""
    @Published var toast: String?
    @Published var toastIcon: String?
    /// The page the queue came from is still loading; its later songs join the queue as they arrive.
    var expectsMore = false
    var sourceCount = 0
    /// The playlist, album or artist the queue came from, so its name can open it.
    @Published var playingSource: MusicItem?
    @Published var eqGains: [Double] = Array(repeating: 0, count: 10)
    /// A song was asked for and has not started making sound yet.
    @Published var loading = false
    /// Set while a row is being swiped, so the tap that ends the swipe does not also play it.
    var swipeUntil = Date.distantPast
    var perSongSpeed: Bool { UserDefaults.standard.bool(forKey: "perSongSpeed") }

    // Speed
    @Published var speed: Double = 1.0
    @Published var reverb = false
    @Published var customPresets: [SpeedPreset] = []

    var hasTrack: Bool { !uri.isEmpty }
    var canNext: Bool { index + 1 < queue.count || (repeatAll && !queue.isEmpty) }
    var canPrevious: Bool { hasTrack }
    @Published var presetList: [SpeedPreset] = SpeedPreset.builtIn
    var presets: [SpeedPreset] { presetList }

    private let events = EngineEvents()
    private let audio = AudioOut()
    private var engine: Engine?

    /// Spotify's own lyrics JSON for a song, or nil when it has none or the engine is not ready.
    func spotifyLyrics(uri: String, cover: String?) async -> String? {
        guard let engine, signedInAs != nil else { return nil }
        let id = cover.flatMap { URL(string: $0)?.lastPathComponent } ?? ""
        return await Task.detached { (try? engine.lyrics(link: uri, cover: id)) ?? nil }.value
    }
    private var resumeAfterInterruption = false
    private var artwork: MPMediaItemArtwork?
    /// Where the song stood when iOS started hearing it (0, or the seek target).
    /// The position heard is this plus the frames iOS has played since: the
    /// engine decodes about two seconds ahead, so its own position runs early.
    private var heardBaseMs: Double = 0
    @Published private var songSpeeds: [String: SpeedPreset] = [:]

    /// This song keeps its own speed, whatever the global setting.
    var songKeepsSpeed: Bool { songSpeeds[uri] != nil }

    func setSongKeepsSpeed(_ on: Bool) {
        guard !uri.isEmpty else { return }
        if on { songSpeeds[uri] = SpeedPreset(name: "", speed: speed, reverb: reverb) } else { songSpeeds[uri] = nil }
        saveSongSpeeds()
    }
    private var originalOrder: [Track] = []
    private var ticker: Task<Void, Never>?
    private var endWait: Task<Void, Never>?
    private var needsLoad = false
    private var interruptedAt = Date.distantPast
    var holdTimer: Timer?

    private static let songSpeedsKey = "songSpeeds"
    private static let lastSpeedKey = "lastSpeed"
    private static let presetsKey = "customPresets"

    /// Siri and Shortcuts reach the running app through this.
    static weak var current: AppModel?

    init() {
        Self.current = self
        events.model = self
        loadSpeedMemory()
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
        watchHeadphones()
        loadEQ()
        restoreSession()
        setUpLockScreen()
        startTicker()
    }

    // MARK: Sign-in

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

    // MARK: Playing

    /// Plays `tracks` from `start`. With `shuffled`, the rest are mixed so
    /// songs by one artist don't come together.
    func play(tracks: [Track], start: Int = 0, shuffled: Bool = false, from name: String = "", source: MusicItem? = nil, more: Bool = false) {
        expectsMore = more
        sourceCount = tracks.count
        playingSource = source
        guard tracks.indices.contains(start), Date() >= swipeUntil else { return }
        originalOrder = tracks
        playingFrom = name
        shuffle = shuffled
        if shuffled {
            var rest = tracks
            let first = rest.remove(at: start)
            queue = [first] + Self.spreadByArtist(rest.shuffled())
            index = 0
        } else {
            queue = tracks
            index = start
        }
        playCurrent()
    }

    /// Plays one song from a pasted Spotify link.
    func play(link: String) {
        queue = []
        index = 0
        originalOrder = []
        playingFrom = ""
        startEngine(link: link)
    }

    /// Adds to the end of the queue (swipe right on a song).
    func addToQueue(_ track: Track) {
        if queue.isEmpty { play(tracks: [track]); return }
        queue.append(track)
        say("Added to queue", icon: "text.badge.plus")
        preloadNext()
    }

    func say(_ text: String, icon: String? = nil) {
        toastIcon = icon
        toast = text
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            if self?.toast == text { self?.toast = nil }
        }
    }

    func playNext(_ track: Track) {
        if queue.isEmpty { play(tracks: [track]); return }
        queue.insert(track, at: min(index + 1, queue.count))
        say("Will play next", icon: "text.line.first.and.arrowtriangle.forward")
        preloadNext()
    }

    func cycleRepeat() { repeatMode = (repeatMode + 1) % 3 }

    /// Stops the music after `minutes`, or when the song ends. Nil cancels.
    func setSleep(minutes: Int?, atEndOfSong: Bool = false) {
        sleepAt = minutes.map { Date().addingTimeInterval(Double($0) * 60) }
        sleepAtEnd = atEndOfSong
        if minutes != nil || atEndOfSong { say("Sleep timer set") }
    }

    func clearUpcoming() {
        guard queue.indices.contains(index) else { return }
        queue = Array(queue[0...index])
    }

    func toggleShuffle() {
        shuffle.toggle()
        guard queue.indices.contains(index) else { return }
        let current = queue[index]
        if shuffle {
            let rest = queue.enumerated().filter { $0.offset > index }.map(\.element)
            queue = Array(queue[0...index]) + Self.spreadByArtist(rest.shuffled())
        } else if !originalOrder.isEmpty, let at = originalOrder.firstIndex(of: current) {
            queue = originalOrder
            index = at
        }
        preloadNext()
    }

    func next() {
        if index + 1 < queue.count {
            index += 1
            playCurrent()
        } else if repeatAll, !queue.isEmpty {
            index = 0
            playCurrent()
        }
    }

    func previous() {
        if positionMs > 3000 || index == 0 {
            seek(toMs: 0)
        } else {
            index -= 1
            playCurrent()
        }
    }

    func jump(to newIndex: Int) {
        guard queue.indices.contains(newIndex) else { return }
        index = newIndex
        playCurrent()
    }

    func moveQueue(from: IndexSet, to: Int) {
        let current = queue.indices.contains(index) ? queue[index] : nil
        queue.move(fromOffsets: from, toOffset: to)
        if let current, let at = queue.firstIndex(of: current) { index = at }
        Haptics.success()
        say("Queue reordered", icon: "arrow.up.arrow.down")
        preloadNext()
    }

    func removeFromQueue(at offsets: IndexSet) {
        let current = queue.indices.contains(index) ? queue[index] : nil
        queue.remove(atOffsets: offsets)
        if let current, let at = queue.firstIndex(of: current) { index = at }
        Haptics.success()
        say("Removed from queue", icon: "minus.circle")
        preloadNext()
    }

    private func playCurrent() {
        guard queue.indices.contains(index) else { return }
        let track = queue[index]
        // Show the song at once; the engine's own details follow.
        title = track.name
        artist = track.artists
        albumName = track.album
        durationMs = Double(track.durationMs)
        positionMs = 0
        if track.cover != coverUrl { setCover(track.cover) }
        startEngine(link: track.uri)
        saveSession()
    }

    /// The song that should be playing: the queue's, or the pasted link's.
    var currentUri: String {
        queue.indices.contains(index) ? queue[index].uri : uri
    }


    private var pendingPlay: (link: String, ms: Double)?
    private var reconnecting = false

    /// Signs in again with the saved sign-in, after Spotify dropped the connection.
    private func reconnect() {
        guard !reconnecting else { return }
        reconnecting = true
        if engine?.hasSavedSignIn() == true {
            try? engine?.signInSaved()
        } else if let saved = Keychain.load() {
            try? engine?.signInWithPairing(pairingJson: saved)
        } else {
            reconnecting = false
            status = "Signed out. Sign in again in Settings."
        }
    }

    private func startEngine(link: String, from ms: Double = 0) {
        loading = true
        if signedInAs != nil, engine?.isConnected() == false {
            // The connection died while the app sat idle: sign in, then play.
            pendingPlay = (link, ms)
            status = "Reconnecting…"
            reconnect()
            return
        }
        heardBaseMs = ms
        endWait?.cancel()
        do {
            try audio.start()
            applySpeed(for: link)
            try engine?.play(link: link, positionMs: UInt32(max(0, ms)))
            needsLoad = false
        } catch {
            status = "Couldn't play: \(Self.describe(error))"
            loading = false
            say(status, icon: "exclamationmark.circle")
        }
    }

    private func preloadNext() {
        if index + 1 < queue.count { engine?.preload(link: queue[index + 1].uri) }
    }

    func togglePause() {
        if playing { pause() } else { resume() }
    }

    func pause() {
        engine?.pause()
        audio.pause()
    }

    func resume() {
        if needsLoad {
            // Reopened: load the song where it was left.
            startEngine(link: uri, from: positionMs)
            return
        }
        try? audio.start()
        engine?.resume()
    }

    func seek(toMs ms: Double) {
        let clamped = max(0, min(ms, durationMs > 0 ? durationMs : ms))
        positionMs = clamped
        heardBaseMs = clamped
        engine?.seek(positionMs: UInt32(clamped))
        updateLockScreen()
    }

    // MARK: Engine events

    func handle(_ event: EngineEvent) {
        switch event {
        case .signedIn(let username):
            signedInAs = username
            status = "Signed in"
            reconnecting = false
            if let pending = pendingPlay {
                pendingPlay = nil
                startEngine(link: pending.link, from: pending.ms)
            }
            if let saved = engine?.savedSignIn() { Keychain.save(saved) }
        case .signInFailed(let message):
            status = "Sign-in failed: \(message)"
            reconnecting = false
            pendingPlay = nil
        case .loading(let uri):
            self.uri = uri
            status = "Loading…"
        case .playing(let uri, _):
            self.uri = uri
            positionMs = heardNow()
            playing = true
            loading = false
            status = "Playing"
        case .paused(let uri, _):
            self.uri = uri
            positionMs = heardNow()
            playing = false
            loading = false
            status = "Paused"
            saveSession()
        case .position:
            break // the heard position comes from the frames iOS played
        case .track(let uri, let title, let artist, let album, let duration, let cover):
            self.uri = uri
            self.title = title
            self.artist = artist
            self.albumName = album
            durationMs = Double(duration)
            if cover != coverUrl { setCover(cover) }
            applySpeed(for: uri)
            preloadNext()
        case .ended:
            finishWhenHeard()
        case .unavailable:
            status = "That song isn't available"
            loading = false
            say(status, icon: "exclamationmark.circle")
            if canNext { next() } else { playing = false }
        case .disconnected:
            // Resume this song where it was once the connection is back.
            if playing || loading, !currentUri.isEmpty { pendingPlay = (currentUri, heardNow()) }
            status = "Reconnecting…"
            reconnect()
        case .stopped:
            playing = false
        }
        updateLockScreen()
    }


    /// The engine says a song ended when it finished decoding, about two seconds
    /// before it is heard to end. Wait for the last of it, then go on.
    private func finishWhenHeard() {
        endWait?.cancel()
        endWait = Task { [weak self] in
            while let self, !Task.isCancelled, (self.engine?.queuedFrames() ?? 0) > 2000 {
                try? await Task.sleep(nanoseconds: 80_000_000)
            }
            guard let self, !Task.isCancelled else { return }
            if self.sleepAtEnd {
                self.sleepAtEnd = false
                self.playing = false
                self.say("Sleep timer: stopped")
            } else if self.repeatMode == 2, !self.queue.isEmpty {
                self.playCurrent()
            } else if self.canNext {
                self.next()
            } else {
                self.playing = false; self.status = "Song ended"; self.positionMs = self.durationMs; self.updateLockScreen()
            }
        }
    }

    /// The position being heard: where iOS started plus frames it has played.
    private func heardNow() -> Double {
        let played = Double(engine?.playedFrames() ?? 0) / AudioOut.rate * 1000
        let now = heardBaseMs + played
        return durationMs > 0 ? min(now, durationMs) : now
    }

    /// Moves the bar about eight times a second while a song plays.
    private func startTicker() {
        ticker = Task { [weak self] in
            var ticks = 0
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 120_000_000)
                guard let self, self.playing else { continue }
                if let at = self.sleepAt, Date() >= at {
                    self.sleepAt = nil
                    self.pause()
                    self.say("Sleep timer: paused")
                }
                let now = self.heardNow()
                ticks += 1
                if ticks % 40 == 0 { self.saveSession() }
                self.positionMs = now
            }
        }
    }

    // MARK: Speed

    /// Sets the speed for the song playing now; it keeps it from here on.
    func setSpeed(_ value: Double, reverb on: Bool? = nil) {
        speed = (value * 100).rounded() / 100
        if let on { reverb = on }
        audio.setSpeed(speed)
        audio.setReverb(reverb)
        if !uri.isEmpty, perSongSpeed || songSpeeds[uri] != nil {
            songSpeeds[uri] = SpeedPreset(name: "", speed: speed, reverb: reverb)
        }
        UserDefaults.standard.set(speed, forKey: Self.lastSpeedKey)
        UserDefaults.standard.set(reverb, forKey: Self.lastSpeedKey + "Reverb")
        saveSongSpeeds()
        // The lock screen's clock runs at the new speed.

        updateLockScreen()
    }

    func setReverb(_ on: Bool) {
        setSpeed(speed, reverb: on)
    }

    func apply(_ preset: SpeedPreset) {
        setSpeed(preset.speed, reverb: preset.reverb)
    }

    private func savePresets() {
        if let data = try? JSONEncoder().encode(presetList) { UserDefaults.standard.set(data, forKey: "presetOrder") }
    }

    func saveCurrentAsPreset(named name: String) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, !presetList.contains(where: { $0.name == clean }) else { return }
        presetList.append(SpeedPreset(name: clean, speed: speed, reverb: reverb))
        savePresets()
        say("Saved preset \(clean)", icon: "checkmark.circle")
    }

    func deleteCustomPreset(_ preset: SpeedPreset) {
        guard !SpeedPreset.builtIn.contains(preset) else { return }
        presetList.removeAll { $0 == preset }
        savePresets()
    }

    func movePreset(from: IndexSet, to: Int) {
        presetList.move(fromOffsets: from, toOffset: to)
        savePresets()
        Haptics.tick()
    }

    /// A preset by name, ignoring case and spaces, for Siri.
    func preset(named name: String) -> SpeedPreset? {
        let wanted = name.lowercased().filter { $0.isLetter || $0.isNumber }
        return presetList.first { $0.name.lowercased().filter { $0.isLetter || $0.isNumber } == wanted }
    }

    /// A song set once keeps its speed; any other song uses the last speed picked.
    private func applySpeed(for uri: String) {
        let defaults = UserDefaults.standard
        let chosen = songSpeeds[uri]
            ?? SpeedPreset(name: "", speed: defaults.object(forKey: Self.lastSpeedKey) as? Double ?? 1.0,
                           reverb: defaults.bool(forKey: Self.lastSpeedKey + "Reverb"))
        speed = chosen.speed
        reverb = chosen.reverb
        audio.setSpeed(speed)
        audio.setReverb(reverb)
    }

    private func loadSpeedMemory() {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: Self.songSpeedsKey),
           let saved = try? JSONDecoder().decode([String: SpeedPreset].self, from: data) {
            songSpeeds = saved
        }
        if let data = defaults.data(forKey: Self.presetsKey),
           let saved = try? JSONDecoder().decode([SpeedPreset].self, from: data) {
            customPresets = saved
        }
        if let data = defaults.data(forKey: "presetOrder"), let saved = try? JSONDecoder().decode([SpeedPreset].self, from: data), !saved.isEmpty {
            presetList = saved
        } else {
            presetList = SpeedPreset.builtIn + customPresets
        }
        speed = defaults.object(forKey: Self.lastSpeedKey) as? Double ?? 1.0
        reverb = defaults.bool(forKey: Self.lastSpeedKey + "Reverb")
        audio.setSpeed(speed)
        audio.setReverb(reverb)
    }

    private func saveSongSpeeds() {
        if let data = try? JSONEncoder().encode(songSpeeds) {
            UserDefaults.standard.set(data, forKey: Self.songSpeedsKey)
        }
    }

    // MARK: Shuffle

    /// Reorders so the same artist rarely plays twice in a row.
    static func spreadByArtist(_ tracks: [Track]) -> [Track] {
        var pool = tracks
        var out: [Track] = []
        while !pool.isEmpty {
            let last = out.last?.artists
            if let at = pool.firstIndex(where: { $0.artists != last }) {
                out.append(pool.remove(at: at))
            } else {
                out.append(pool.removeFirst())
            }
        }
        return out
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
                    // iOS also reports "began" when the app was merely suspended; that is not a pause.
                    if (note.userInfo?[AVAudioSessionInterruptionWasSuspendedKey] as? Bool) == true { return }
                    self.interruptedAt = Date()
                    self.resumeAfterInterruption = self.playing
                    self.pause()
                case .ended:
                    let options = (note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt).map(AVAudioSession.InterruptionOptions.init) ?? []
                    // Spotify resumes after a short interruption even when iOS does not say so.
                    let brief = Date().timeIntervalSince(self.interruptedAt) < 90
                    if self.resumeAfterInterruption && (options.contains(.shouldResume) || brief) { self.resume() }
                    self.resumeAfterInterruption = false
                @unknown default: break
                }
            }
        }
    }

    /// Unplugging headphones pauses, as every music app does.
    private func watchHeadphones() {
        NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            guard let self,
                  let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  AVAudioSession.RouteChangeReason(rawValue: raw) == .oldDeviceUnavailable else { return }
            MainActor.assumeIsolated { if self.playing { self.pause() } }
        }
    }

    // MARK: Remembering where you were

    private struct SavedSession: Codable {
        var tracks: [Track]
        var index: Int
        var positionMs: Double
        var from: String
        var shuffle: Bool
    }

    private static let sessionKey = "lastSession"

    func saveSession() {
        guard queue.indices.contains(index) else { return }
        let start = max(0, index - 20)
        let window = Array(queue[start..<min(queue.count, start + 300)])
        let saved = SavedSession(tracks: window, index: index - start, positionMs: positionMs, from: playingFrom, shuffle: shuffle)
        if let data = try? JSONEncoder().encode(saved) {
            UserDefaults.standard.set(data, forKey: Self.sessionKey)
        }
    }

    /// Reopening the app shows the last song, paused where it stopped.
    private func restoreSession() {
        guard let data = UserDefaults.standard.data(forKey: Self.sessionKey),
              let saved = try? JSONDecoder().decode(SavedSession.self, from: data),
              saved.tracks.indices.contains(saved.index) else { return }
        let track = saved.tracks[saved.index]
        queue = saved.tracks
        originalOrder = saved.tracks
        index = saved.index
        playingFrom = saved.from
        shuffle = saved.shuffle
        uri = track.uri
        title = track.name
        artist = track.artists
        albumName = track.album
        durationMs = Double(track.durationMs)
        positionMs = saved.positionMs
        heardBaseMs = saved.positionMs
        setCover(track.cover)
        applySpeed(for: track.uri)
        needsLoad = true
    }

    // MARK: Lock screen

    private func setUpLockScreen() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in self?.resume(); return .success }
        center.pauseCommand.addTarget { [weak self] _ in self?.pause(); return .success }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in self?.togglePause(); return .success }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let self, let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            self.seek(toMs: max(0, event.positionTime * 1000))
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in self?.previous(); return .success }
        center.nextTrackCommand.addTarget { [weak self] _ in self?.next(); return .success }
        setUpExtraRemoteCommands()
    }

    private func setCover(_ link: String?) {
        coverUrl = link
        artwork = nil
        tint = nil
        guard let link, let url = URL(string: link) else { return }
        Task { [weak self] in
            guard let reply = try? await URLSession.shared.data(from: url),
                  let image = UIImage(data: reply.0) else { return }
            guard let self, self.coverUrl == link else { return }
            self.artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
            self.tint = image.averageColor.map { Color(uiColor: $0.darkened()) }
            self.updateLockScreen()
        }
    }

    private func updateLockScreen() {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: lockTitle,
            MPMediaItemPropertyArtist: artist,
            MPMediaItemPropertyAlbumTitle: reverb ? "\(albumName) · reverb" : albumName,
            MPMediaItemPropertyPlaybackDuration: durationMs / 1000,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: positionMs / 1000,
            MPNowPlayingInfoPropertyPlaybackRate: playing ? speed : 0.0,
        ]
        if let artwork { info[MPMediaItemPropertyArtwork] = artwork }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        let center = MPRemoteCommandCenter.shared()
        center.nextTrackCommand.isEnabled = canNext
    }

    /// The song name with its speed beside it, like the old web player: "Phlegm · 0.85×".
    private var lockTitle: String {
        let name = title.isEmpty ? "Spotifast" : title
        guard abs(speed - 1) > 0.001 else { return name }
        let number = String(format: "%.2f", speed).replacingOccurrences(of: #"0$"#, with: "", options: .regularExpression)
        return "\(name) · \(number)×"
    }

    static func describe(_ error: Error) -> String {
        if case EngineError.Failed(let message) = error { return message }
        return error.localizedDescription
    }
}

extension UIImage {
    /// The cover's average color: the picture squeezed into one pixel.
    var averageColor: UIColor? {
        guard let cg = cgImage else { return nil }
        var pixel = [UInt8](repeating: 0, count: 4)
        let space = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .medium
        context.draw(cg, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return UIColor(red: CGFloat(pixel[0]) / 255, green: CGFloat(pixel[1]) / 255, blue: CGFloat(pixel[2]) / 255, alpha: 1)
    }
}

extension UIColor {
    /// Dark enough for white text on top.
    func darkened() -> UIColor {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return UIColor(hue: h, saturation: min(s, 0.7), brightness: min(b, 0.32), alpha: 1)
    }
}

/// Where the song is, in milliseconds.
final class PlaybackClock: ObservableObject {
    @Published var ms: Double = 0
}

extension AppModel {
    func goToAlbum(_ track: Track) {
        guard let id = track.albumId else { return }
        let by = track.artists.components(separatedBy: ", ").first ?? ""
        openItem = MusicItem(id: id, kind: .album, name: track.album, subtitle: by.isEmpty ? "Album" : "Album · \(by)", cover: track.cover)
    }

    func goToArtist(_ track: Track) {
        guard let id = track.artistId else { return }
        let name = track.artists.components(separatedBy: ", ").first ?? track.artists
        openItem = MusicItem(id: id, kind: .artist, name: name, subtitle: "Artist", cover: nil)
    }
}

extension AppModel {
    static let eqPresets: [(name: String, gains: [Double])] = [
        ("Flat", [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
        ("Bass boost", [6, 5, 4, 2, 0, 0, 0, 0, 0, 0]),
        ("Treble boost", [0, 0, 0, 0, 0, 1, 2, 4, 5, 6]),
        ("Vocal", [-2, -2, -1, 1, 3, 3, 2, 0, -1, -2]),
        ("Loudness", [5, 3, 0, 0, -1, 0, 0, 2, 4, 5]),
        ("Late night", [-3, -2, 0, 1, 2, 2, 1, 0, -2, -3]),
    ]

    func setEQ(_ gains: [Double]) {
        eqGains = gains
        audio.setEQ(gains)
        UserDefaults.standard.set(gains, forKey: "eqGains")
    }

    func loadEQ() {
        if let saved = UserDefaults.standard.array(forKey: "eqGains") as? [Double], saved.count == 10 {
            eqGains = saved
            audio.setEQ(saved)
        }
    }
}

extension AppModel {
    /// Puts a song first in an empty queue without starting it, ready to play from the app.
    func stageWithoutPlaying(_ track: Track) {
        queue = [track]
        originalOrder = [track]
        index = 0
        playingFrom = ""
        uri = track.uri
        title = track.name
        artist = track.artists
        albumName = track.album
        durationMs = Double(track.durationMs)
        positionMs = 0
        heardBaseMs = 0
        playing = false
        setCover(track.cover)
        applySpeed(for: track.uri)
        needsLoad = true
    }

    /// Gives one song its own speed and reverb, used when it plays.
    func pinSpeed(for song: String, speed: Double?, reverb on: Bool?) {
        guard speed != nil || on != nil else { return }
        let base = songSpeeds[song]
        let pinned = SpeedPreset(name: "", speed: min(2, max(0.25, speed ?? base?.speed ?? self.speed)), reverb: on ?? base?.reverb ?? reverb)
        songSpeeds[song] = pinned
        saveSongSpeeds()
    }
}

extension AppModel {
    /// More songs of the page being played arrived: add the new ones to the queue.
    func appendLoaded(_ all: [Track], source: MusicItem) {
        guard expectsMore, playingSource?.id == source.id, all.count > sourceCount else { return }
        let fresh = Array(all[sourceCount...])
        sourceCount = all.count
        originalOrder += fresh
        queue += shuffle ? fresh.shuffled() : fresh
        preloadNext()
    }

    func finishLoading(source: MusicItem) {
        if playingSource?.id == source.id { expectsMore = false }
    }
}

extension AppModel {
    /// Lock screen, headphones and CarPlay's standard Now Playing screen.
    /// Tap keeps skipping; hold on next/previous (the seek commands) changes the speed.
    func setUpExtraRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()

        func holdSpeed(_ delta: Double) -> (MPRemoteCommandEvent) -> MPRemoteCommandHandlerStatus {
            return { [weak self] event in
                guard let self, let e = event as? MPSeekCommandEvent else { return .commandFailed }
                self.holdTimer?.invalidate()
                if e.type == .beginSeeking {
                    self.holdTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
                        MainActor.assumeIsolated {
                            guard let self else { return }
                            let next = (min(2, max(0.25, self.speed + delta)) * 100).rounded() / 100
                            self.setSpeed(next)
                            self.say(String(format: "Speed %.2f×", next), icon: "speedometer")
                        }
                    }
                }
                return .success
            }
        }
        center.seekForwardCommand.isEnabled = true
        center.seekBackwardCommand.isEnabled = true
        center.seekForwardCommand.addTarget(handler: holdSpeed(0.05))
        center.seekBackwardCommand.addTarget(handler: holdSpeed(-0.05))

        // CarPlay shows a speed button when this is on.
        center.changePlaybackRateCommand.isEnabled = true
        center.changePlaybackRateCommand.supportedPlaybackRates = [0.5, 0.75, 0.85, 1, 1.1, 1.25, 1.5, 2]
        center.changePlaybackRateCommand.addTarget { [weak self] event in
            guard let self, let e = event as? MPChangePlaybackRateCommandEvent else { return .commandFailed }
            self.setSpeed(Double(e.playbackRate))
            return .success
        }

        center.changeShuffleModeCommand.isEnabled = true
        center.changeShuffleModeCommand.addTarget { [weak self] _ in self?.toggleShuffle(); return .success }
        center.changeRepeatModeCommand.isEnabled = true
        center.changeRepeatModeCommand.addTarget { [weak self] _ in self?.cycleRepeat(); return .success }

        // The heart on the lock screen and in the car.
        center.likeCommand.isEnabled = true
        center.likeCommand.localizedTitle = "Like"
        center.likeCommand.addTarget { [weak self] _ in
            guard let self, let api = SpotifyAPI.current, !self.uri.isEmpty else { return .commandFailed }
            let song = self.uri
            Task { @MainActor in
                let was = (try? await api.isLiked(song)) ?? false
                do {
                    try await api.setLiked(song, !was)
                    self.say(was ? "Removed from Liked Songs" : "Liked", icon: was ? "heart.slash" : "heart.fill")
                } catch { self.say("Couldn't change the like", icon: "exclamationmark.circle") }
            }
            return .success
        }
    }
}
