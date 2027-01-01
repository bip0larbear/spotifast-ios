import AVFoundation
import CallKit
import Foundation
import MediaPlayer
import Network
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
    /// The sign-in's own state, for Settings: not the song's "Loading…".
    var signInStatus: String {
        if Demo.on || signedInAs == nil || reconnecting || retryTask != nil { return status }
        return engine?.isConnected() == true ? "Signed in" : "Not connected. Reconnects when you play."
    }
    @Published var busy = false
    /// The code to approve at Spotify's pairing page, while signing in on the phone.
    @Published var phoneSignIn: PhoneSignIn?
    @Published var phoneSignInMessage = ""
    /// What another device is playing, live, while Spotifast isn't.
    @Published var elsewhere: Elsewhere? { didSet { mirrorElsewhere() } }
    /// This phone's own song, kept while the screens show another device's.
    private var localShown: LocalShown?
    private struct LocalShown {
        var uri, title, artist, albumName: String
        var coverUrl: String?
        var durationMs, positionMs: Double
        var waveform: [UInt8]?
        var shuffle: Bool
        var repeatMode: Int
    }
    /// Now Playing, the mini player and the lock screen show the other
    /// device's song (and work it), as Spotify's remote does.
    var mirroring: Bool { localShown != nil }
    /// Whether the music shown is playing: here, or on the device shown.
    var audible: Bool { playing || (mirroring && elsewhere?.playing == true) }
    /// Setting shuffle and repeat to show the other device's: no side effects.
    private var showingModes = false
    /// Another device is playing and this phone isn't: the controls (mini
    /// bar, Now Playing, lock screen) work that device, like Spotify's.
    var controlsElsewhere: Bool { elsewhere != nil && !playing }
    /// No sign-in to play with on this phone (Home offers one).
    @Published var needsSignIn = false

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
    @Published var queue: [Track] = [] { didSet { spots = nil } }
    private var spots: [QueueSpot]?
    /// The queue for a list on the screen; worked out once for each queue.
    var queueSpots: [QueueSpot] {
        if let spots { return spots }
        let new = QueueSpot.all(queue)
        spots = new
        return new
    }
    /// What you queued, or what the playlist plays after that.
    func coming(yours: Bool) -> ArraySlice<QueueSpot> {
        let after = queueSpots.dropFirst(index + 1)
        return yours ? after.prefix(userQueued) : after.dropFirst(userQueued)
    }
    /// One place up or down, among its own.
    func nudgeQueue(at: Int, by step: Int) {
        let first = index + 1, split = min(queue.count, first + userQueued)
        guard first <= split else { return }
        let block = at < split ? first..<split : split..<queue.count
        guard block.contains(at), block.contains(at + step) else { return }
        moveQueue(from: IndexSet(integer: at), to: step > 0 ? at + step + 1 : at + step)
    }
    @Published var index = 0
    /// How many songs right after the one playing were added by you (swipe,
    /// Add to queue, Play next, Siri). They play before the rest of the
    /// playlist, as in Spotify, and survive starting another playlist.
    @Published var userQueued = 0
    /// The song playing is one you queued: it plays once and isn't history.
    var nowQueued = false

    private var queueState: QueueState {
        get { QueueState(tracks: queue, index: index, userQueued: userQueued, nowQueued: nowQueued) }
        set {
            if newValue.tracks != queue { queue = newValue.tracks }
            index = newValue.index
            userQueued = newValue.userQueued
            nowQueued = newValue.nowQueued
        }
    }
    // Every change, from any button, a new play or a restored session, is
    // shown on the lock screen and in the car straight away.
    @Published var shuffle = false { didSet { if shuffle != oldValue, !showingModes { showModes(); tellConnectModes() } } }
    /// 0 off, 1 repeat the queue, 2 repeat this song.
    @Published var repeatMode = 0 { didSet { if repeatMode != oldValue, !showingModes { showModes(); tellConnectModes() } } }
    var repeatAll: Bool { repeatMode == 1 }
    /// A page to show over everything: set by Go to album and Go to artist.
    @Published var openItem: MusicItem?
    /// A song with several artists: which one to open.
    @Published var artistChoice: [ArtistRef]?
    @Published var sleepAt: Date?
    /// The part of this song played over and over ("Repeat a part").
    @Published var part: SongPart?
    /// Songs that start or end where you picked ("Start and end").
    @Published private var trims: [String: SongTrim] = SongTrim.saved()
    var trim: SongTrim? { trims[uri] }

    /// Nil, or the whole song: nothing is kept.
    func setTrim(_ trim: SongTrim?) {
        guard !uri.isEmpty else { return }
        trims[uri] = trim?.isWhole == false ? trim : nil
        // Picked "ends here": not cut off under your finger, but next time.
        playsPastTrim = trim?.to.map { $0 < positionMs + 3000 } ?? false
        settle("trims") { [weak self] in if let self { SongTrim.save(self.trims) } }
    }

    private var playsPastTrim = false
    private func firstMs(of link: String) -> Double { trims[link]?.from ?? 0 }
    private var partAt = Date.distantPast
    /// Off: songs Spotify marks as explicit are greyed out and skipped.
    @Published var playsExplicit = ExplicitRule.saved { didSet { UserDefaults.standard.set(playsExplicit, forKey: ExplicitRule.key) } }
    @Published var sleepAtEnd = false
    /// A song waiting for "Add to playlist".
    @Published var addTarget: Track?
    /// The song whose credits are shown.
    @Published var creditsOf: Track?
    @Published var playingFrom = ""
    /// Where the sound goes when it isn't the phone's own speaker, like
    /// Spotify's green device line: AirPods, a Bluetooth speaker, the car, AirPlay.
    @Published var outputDevice: OutputDevice?
    @Published var toast: String?
    @Published var toastIcon: String?
    @Published var toastHasUndo = false
    private var undoAction: (() -> Void)?
    /// Counts the messages, so one's clock never takes away the next one, with its Undo.
    private var toastNumber = 0
    /// The page the queue came from is still loading; its later songs join the queue as they arrive.
    var expectsMore = false
    var sourceCount = 0
    /// The playlist, album or artist the queue came from, so its name can open it.
    @Published var playingSource: MusicItem?
    @Published var eqGains: [Double] = Array(repeating: 0, count: 10)
    /// The equalizer settings you saved (see `OwnSounds`).
    /// Songs that lists skip for a month.
    @Published private(set) var aside = SongsAside.saved() { didSet { if aside != oldValue { aside.keep() } } }
    /// Songs that played here, for History over the queue.
    @Published private(set) var heard = HeardSongs.saved() { didSet { if heard != oldValue { heard.keep() } } }
    @Published var ownSounds = OwnSounds.saved() { didSet { if ownSounds != oldValue { ownSounds.keep() } } }
    /// A song was asked for and has not started making sound yet.
    @Published var loading = false
    /// The song's real loudness shape, 100 bars of 0–255, once the engine has
    /// measured it (a few seconds into a new song, at once for one heard before).
    @Published var waveform: [UInt8]?
    /// Set while a row is being swiped, so the tap that ends the swipe does not also play it.
    var swipeUntil = Date.distantPast
    var perSongSpeed: Bool { UserDefaults.standard.bool(forKey: "perSongSpeed") }

    // Speed
    @Published var speed: Double = 1.0
    @Published var reverb = false
    @Published var customPresets: [SpeedPreset] = []

    /// The song last loaded here, as Spotify describes it.
    private var described: Track?

    var hasTrack: Bool { !uri.isEmpty }
    var canNext: Bool { index + 1 < queue.count || (repeatAll && !queue.isEmpty) }
    var canPrevious: Bool { hasTrack }
    /// The song a swipe left would play (shown while the cover is dragged).
    var upNext: Track? {
        if queue.indices.contains(index + 1) { return queue[index + 1] }
        return repeatAll ? queue.first : nil
    }
    /// The song a swipe right would play; a queued song playing isn't kept,
    /// so it's the playlist's song before, as `previous()` plays.
    var upPrevious: Track? { queue.indices.contains(index - 1) ? queue[index - 1] : nil }
    /// What a swipe would bring. Another device's queue isn't known here.
    func beside(next: Bool) -> Track? { controlsElsewhere ? nil : next ? upNext : upPrevious }
    /// A swipe goes to the song it showed. Back used to start this one over
    /// after its first seconds, as the button does, whatever came into view.
    func swiped(next: Bool) {
        if next { self.next() } else { previous(always: true) }
    }
    @Published var presetList: [SpeedPreset] = []
    var presets: [SpeedPreset] { presetList }

    private let events = EngineEvents()
    private let audio = AudioOut()
    private(set) var engine: Engine?

    /// Developer test: does Spotify have a Canvas video for the song playing?
    /// Says only yes or no (and why not), never the link or any key.
    func canvasCheck() async -> String {
        guard let engine, signedInAs != nil, !uri.isEmpty else { return "Sign in and play a song first" }
        let link = uri
        let result = await Task.detached { () -> Result<String?, Error> in
            do { return .success(try engine.canvas(link: link)) } catch { return .failure(error) }
        }.value
        switch result {
        case .success(let url?): 
            let size = await CanvasStore.size(of: link).map { ", \($0)" } ?? ""
            return url.hasPrefix("https://") ? "Yes: this song has a Canvas video\(size)" : "Got an answer, but not a video link"
        case .success(nil): return "No Canvas for this song (try another)"
        case .failure(let error): return "Couldn't check: " + Self.plain(error)
        }
    }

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
    /// Saves and lock screen updates waiting for a drag to settle (see `settle`).
    private var settling: [String: Task<Void, Never>] = [:]
    private var endWait: Task<Void, Never>?
    private var needsLoad = false
    private var interruptedAt = Date.distantPast
    private var endGuard = EndGuard()
    /// Phone and FaceTime calls, so nothing plays while one is going on.
    private let calls = CallWatch()
    /// A call ended an interruption early; play again once the call is over.
    private var resumeWhenCallEnds = false
    /// For the stall watchdog: when the sound last moved, and when a song began loading.
    private var lastFrames: UInt64 = 0
    /// When iOS last got sound, and since when nothing is playing.
    private var lastSound = Date()
    private var stoppedSince: Date?
    private var echoDropped = false
    private var lastProgress = Date()
    private var loadingSince: Date?
    private var lastRescue = Date.distantPast
    /// Paused on purpose (app, lock screen, headphones, car, Siri, a call).
    /// Nothing starts the music again on its own until play is pressed.
    private var userPaused = false
    private var loadRescueUri = ""
    private var loadRescues = 0
    /// Songs given up on since one last played.
    private var loadsGivenUp = 0
    /// Why the song is taking long to load, while it does.
    @Published private(set) var loadNote: String?
    /// Times the watchdog had to pick the music up again, for Settings.
    @Published private(set) var rescues = 0
    /// Short gaps heard mid-song, newest first, each with its likely cause.
    @Published private(set) var gapLog: [String] = []
    private var gapsSeen: UInt64 = 0
    private var droppedAt: Date?
    private var offlineSince: Date?
    /// No internet for a few seconds now: the bar above the tabs says so. A
    /// blink (Wi-Fi to cellular) says nothing.
    @Published private(set) var offline = false
    /// When a song was asked for, and how long the last ones took to start.
    private var tapAt: Date?
    /// What asked for it.
    private var startKind = Waits.Kind.pick
    /// The song left off at has been got ready once.
    private var warmed = false
    /// On cellular or a hotspot.
    private var paysForData = false
    @Published private(set) var startTimes: [TimeInterval] = []
    /// What the last songs' starts were spent on, newest first.
    @Published private(set) var startSteps: [String] = []
    var holdTimer: Timer?
    var holdStarted = Date.distantPast

    private static let songSpeedsKey = "songSpeeds"
    private static let lastSpeedKey = "lastSpeed"
    private static let presetsKey = "customPresets"

    /// Siri and Shortcuts reach the running app through this.
    static weak var current: AppModel?

    /// The sample song for previews: a song to show, no engine (see `AppModel.sample`).
    init(sample: Void) {
        queue = Sample.tracks
        let now = Sample.tracks[0]
        uri = now.uri; title = now.name; artist = now.artists; albumName = now.album
        coverUrl = now.cover
        durationMs = Double(now.durationMs)
        waveform = Demo.waveform
        playingFrom = now.album
        tint = Sample.cover?.color.map { Color(uiColor: $0.darkened()) }
        clock.ms = durationMs * 0.4
    }

    init() {
        Self.current = self
        events.model = self
        Sing.shared.audio = audio
        loadSpeedMemory()
        if Demo.on {
            // Screenshots: a playing song and a queue, no engine, no sign-in.
            queue = Demo.tracks("Queue", count: 40)
            index = 0
            userQueued = 2
            let now = queue[0]
            uri = now.uri; title = now.name; artist = now.artists; albumName = now.album
            durationMs = Double(now.durationMs)
            waveform = Demo.waveform
            setCover(now.cover)
            playingFrom = "Playlist 1"
            playingSource = Demo.playlists.first
            if ProcessInfo.processInfo.arguments.contains("-demoPlaysLiked") {
                queue = Demo.tracks(MusicItem.liked.name, count: 40)
                uri = queue[0].uri; title = queue[0].name; artist = queue[0].artists
                playingFrom = MusicItem.liked.name
                playingSource = .liked
            }
            outputDevice = OutputDevice.current()
            needsSignIn = ProcessInfo.processInfo.arguments.contains("-demoSignedOut")
            signedInAs = needsSignIn ? nil : Demo.account
            // Looks like it plays; the clock stands still.
            playing = ProcessInfo.processInfo.arguments.contains("-demoPlaying")
            // For pictures: a song part of the way through.
            if UserDefaults.standard.double(forKey: "demoAt") > 0 { positionMs = UserDefaults.standard.double(forKey: "demoAt") }
            if Demo.startSound() {
                // Apple's own player for real, told again and again as with lyrics in it.
                setUpLockScreen()
                ticker = Task { [weak self] in
                    while !Task.isCancelled, let self {
                        LockCanvas.shared.tick(self)
                        self.updateLockScreen()
                        try? await Task.sleep(for: .seconds(1))
                    }
                }
            }
            offline = ProcessInfo.processInfo.arguments.contains("-demoOffline")
            if ProcessInfo.processInfo.arguments.contains("-demoElsewhere") {
                elsewhere = Elsewhere(device: "Demo PC", uri: queue[1].uri, positionMs: 30_000, durationMs: Double(queue[1].durationMs),
                                      playing: true, at: Date(), track: queue[1], volume: 60)
                // Observers don't run inside init.
                mirrorElsewhere()
            }
            status = "Demo"
            return
        }
        do {
            let dir = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
                .appendingPathComponent("Spotifast", isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            // The sign-in and the queue stay off iCloud backups.
            var unbacked = dir
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? unbacked.setResourceValues(values)
            // Songs go in Caches, which iOS may empty when the phone is full.
            Storage.removeLeftoverDownloads()
            engine = try Engine(dataDir: dir.path, cacheDir: Storage.songs.path,
                                cacheLimit: Storage.songLimit(old: dir.appendingPathComponent("songs")), listener: events)
            applyQuality()
            Task.detached(priority: .background) { Storage.tidy() }
        } catch {
            status = "Engine didn't start: \(error)"
        }
        if engine?.hasSavedSignIn() == true {
            status = "Signing in…"
            usesSavedSignIn = true
            reconnecting = true
            do { try engine?.signInSaved() } catch { reconnecting = false; scheduleReconnect() }
        } else if let saved = Keychain.load() {
            // Reinstalled: the app's folder is new, the Keychain kept the sign-in.
            status = "Signing in…"
            usesSavedSignIn = true
            reconnecting = true
            do { try engine?.signInWithPairing(pairingJson: saved) } catch { reconnecting = false; scheduleReconnect() }
        } else if engine != nil {
            needsSignIn = true
        }
        watchNetwork()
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
            status = "Couldn't sign in: \(Self.plain(error))"
        }
    }

    /// Signs in on the phone alone: gets a code from Spotify for the owner to
    /// approve on Spotify's page; the engine waits and signs in.
    func startPhoneSignIn() {
        if Demo.on { phoneSignIn = PhoneSignIn(code: "DEMO42", url: "https://spotify.com/pair"); return }
        guard let engine, !busy else { return }
        busy = true
        phoneSignInMessage = ""
        Task.detached {
            let result = Result { try engine.startPhoneSignIn() }
            await MainActor.run {
                self.busy = false
                switch result {
                case .success(let sign): self.phoneSignIn = sign
                case .failure(let error): self.phoneSignInMessage = Self.plain(error)
                }
            }
        }
    }

    func cancelPhoneSignIn() {
        guard phoneSignIn != nil else { return }
        engine?.cancelPhoneSignIn()
        phoneSignIn = nil
    }

    // MARK: Playing

    /// Plays `tracks` from `start`. With `shuffled`, the rest are mixed so
    /// songs by one artist don't come together.
    /// `asIs`: carried over from another device, explicit songs and all.
    /// `whole`: Play or Shuffle for the list, not one song in it picked.
    func play(tracks every: [Track], start from: Int = 0, shuffled: Bool = false, from name: String = "", source: MusicItem? = nil, more: Bool = false, asIs: Bool = false, whole: Bool = false) {
        // The tap that ends a swipe must change nothing at all.
        guard every.indices.contains(from), Date() >= swipeUntil else { return }
        let playable: ([Track], Int)? = playsExplicit || asIs ? (every, from) : ExplicitRule.clean(every, start: from)
        guard let (allowed, first) = playable else {
            say(every.count == 1 ? "Explicit songs are off in Settings" : "Every song here is explicit, and those are off in Settings", icon: "e.square")
            return
        }
        if !shuffled, allowed[first].uri != every[from].uri { say("Skipped explicit songs", icon: "e.square") }
        let (tracks, start) = asIs ? (allowed, first) : aside.leftOut(of: allowed, start: first, picked: !whole)
        let kept = queuedByYou
        expectsMore = more
        sourceCount = every.count
        playingSource = source
        if let source { LibraryRecents.opened(source.id) }
        originalOrder = tracks
        playingFrom = name
        shuffle = shuffled
        if shuffled {
            var rest = tracks
            let first = rest.remove(at: start)
            queue = [first] + Self.spreadByArtist(FreshShuffle.mixed(rest))
            index = 0
        } else {
            queue = tracks
            index = start
        }
        // Songs you queued still come next, before the rest of the new playlist.
        queue.insert(contentsOf: kept, at: index + 1)
        userQueued = kept.count
        playCurrent()
    }

    /// The songs you added that have not played yet.
    var queuedByYou: [Track] {
        let start = index + 1
        guard userQueued > 0, start < queue.count else { return [] }
        return Array(queue[start..<min(queue.count, start + userQueued)])
    }

    /// Plays one song from a pasted Spotify link.
    /// Where the next song started by `playCurrent` begins (taking over
    /// from another device at the spot it was at).
    private var startAtMs: Double?

    /// Takes over what another Spotify device was playing, at the same
    /// spot: the same playlist or album around it when it can be loaded.
    func continueHere(_ remote: RemotePlayback, api: SpotifyAPI) async {
        // The songs you queued there come along, in order (read before the
        // other device stops, while Spotify still has its queue).
        let upcoming = (try? await api.upcomingQueue()) ?? []
        var list = [remote.track]
        var start = 0
        var source: MusicItem?
        if let context = remote.context, let tracks = try? await api.contextTracks(context),
           let at = tracks.firstIndex(where: { $0.uri == remote.track.uri }) {
            list = tracks
            start = at
            source = context
        } else if upcoming.isEmpty, takeInQueue(remote.track.uri, from: Double(remote.progressMs), track: remote.track) {
            // Its playlist wouldn't open (no signal, or Spotify refusing):
            // never at the cost of the one here.
            return
        }
        startAtMs = Double(remote.progressMs)
        swipeUntil = .distantPast
        let split = Self.splitQueue(upcoming: upcoming, context: Array(list.dropFirst(start + 1)))
        if split.queued.isEmpty, split.aligned {
            play(tracks: list, start: start, from: source?.name ?? "", source: source, asIs: true)
            return
        }
        // Your queued songs next; then the playlist or album. When Spotify's
        // order couldn't be matched to it (shuffle on there), its own next
        // songs play first so nothing is lost.
        let rest = split.aligned ? Array(list.dropFirst(start + 1)) : Array(list.dropFirst(start + 1)).filter { t in !split.queued.contains { $0.uri == t.uri } }
        play(tracks: Array(list.prefix(start + 1)) + split.queued + rest, start: start, from: source?.name ?? "", source: source, asIs: true)
        userQueued = split.queued.count
        saveSession()
        say(split.queued.count == 1 ? "1 queued song came along" : "\(split.queued.count) queued songs came along", icon: "text.badge.plus")
    }

    /// Spotify's queue is one list: the songs you queued, then the playlist's
    /// next songs. Finds where the playlist's own order starts, so only the
    /// songs you queued count as queued. `aligned` is false when the order
    /// can't be found (shuffle on there): then everything in it counts.
    nonisolated static func splitQueue(upcoming: [Track], context: [Track]) -> (queued: [Track], aligned: Bool) {
        guard !upcoming.isEmpty else { return ([], true) }
        guard !context.isEmpty else { return (upcoming, true) }
        for start in 0..<upcoming.count {
            let tail = upcoming[start...].map(\.uri)
            let next = context.prefix(tail.count).map(\.uri)
            if tail.elementsEqual(next) { return (Array(upcoming.prefix(start)), true) }
        }
        return (upcoming, false)
    }

    /// The songs you queued in Spotifast, in order: they go along when the
    /// song moves to another device.
    var queuedHere: [Track] {
        guard userQueued > 0, queue.indices.contains(index) else { return [] }
        return Array(queue.dropFirst(index + 1).prefix(userQueued))
    }

    /// The position you're hearing, for handing the song to another device.
    var heardMs: Int { Int(heardNow()) }

    func play(link: String, from ms: Double? = nil) {
        // Nothing of the playlist before may stay behind: its page went on
        // showing as playing. The song joins the queue when its details come.
        expectsMore = false
        playingSource = nil
        queue = []
        index = 0
        userQueued = 0; nowQueued = false
        originalOrder = []
        playingFrom = ""
        startEngine(link: link, from: ms ?? firstMs(of: link))
    }

    /// Another device handed over a song, and only the song is known: plays it
    /// without losing the playlist here. In the queue already, the queue moves
    /// to it; otherwise it plays as a song you queued and the playlist goes on
    /// after it. False with no queue to keep.
    func takeInQueue(_ link: String, from ms: Double, track: Track? = nil) -> Bool {
        var state = queueState
        guard state.take(track ?? Track(uri: link, name: "", artists: "", album: "", durationMs: 0, cover: nil)) else { return false }
        queueState = state
        startAtMs = ms
        playCurrent()
        return true
    }

    /// Adds after the other songs you queued and before the rest of the
    /// playlist (swipe right on a song), as Spotify does.
    func addToQueue(_ track: Track) {
        if controlsElsewhere, let e = elsewhere {
            // Using the phone as a remote: it goes in that device's queue.
            Task {
                if await SpotifyAPI.current?.addToQueueThere([track]) == 1 { say("Added to the queue on \(e.device)", icon: "text.badge.plus") }
                else { say("\(e.device) didn't take that song. Try again.", icon: "exclamationmark.circle") }
            }
            return
        }
        guard playsExplicit || track.explicit != true else { say("Explicit songs are off in Settings", icon: "e.square"); return }
        guard queue.indices.contains(index) else {
            startFresh(with: track)
            say("Playing", icon: "play.fill")
            return
        }
        let at = min(queue.count, index + 1 + userQueued)
        queue.insert(track, at: at)
        userQueued += 1
        saveSession()
        say(userQueued == 1 ? "Plays next" : "Added to queue · \(userQueued) waiting", icon: "text.badge.plus")
        preloadNext()
    }

    /// Nothing to queue behind: play the song now. Not through `play(tracks:)`,
    /// whose swipe guard would drop it, since this is reached from a swipe.
    private func startFresh(with track: Track) {
        expectsMore = false
        sourceCount = 1
        playingSource = nil
        originalOrder = [track]
        playingFrom = ""
        shuffle = false
        queue = [track]
        index = 0
        userQueued = 0; nowQueued = false
        playCurrent()
    }

    func say(_ text: String, icon: String? = nil, undo: (() -> Void)? = nil) {
        toastIcon = icon
        toast = text
        undoAction = undo
        toastHasUndo = undo != nil
        toastNumber += 1
        let number = toastNumber
        // Longer when there is an Undo to reach for; the tests' Macs reach slowly.
        let wait: UInt64 = undo == nil ? 1_600_000_000 : Demo.on ? 15_000_000_000 : 5_000_000_000
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: wait)
            if self?.toastNumber == number { self?.toast = nil; self?.toastHasUndo = false; self?.undoAction = nil }
        }
    }

    /// The toast's Undo button.
    func undoLast() {
        let action = undoAction
        undoAction = nil
        toastHasUndo = false
        toast = nil
        action?()
    }

    func playNext(_ track: Track) {
        if controlsElsewhere { addToQueue(track); return }
        guard queue.indices.contains(index) else {
            startFresh(with: track)
            say("Playing", icon: "play.fill")
            return
        }
        queue.insert(track, at: min(index + 1, queue.count))
        userQueued += 1
        saveSession()
        say("Plays next", icon: "text.line.first.and.arrowtriangle.forward")
        preloadNext()
    }

    func cycleRepeat() {
        setRepeat((repeatMode + 1) % 3)
    }

    /// Here, or on the device this phone is working.
    func setRepeat(_ mode: Int) {
        if controlsElsewhere { repeatElsewhere(mode); return }
        repeatMode = mode
        updateLockScreen()
    }

    /// Stops the music after `minutes`, or when the song ends. Nil cancels.
    func setSleep(minutes: Int?, atEndOfSong: Bool = false) {
        sleepAt = minutes.map { Date().addingTimeInterval(Double($0) * 60) }
        sleepAtEnd = atEndOfSong
        if minutes != nil || atEndOfSong { say("Sleep timer set") }
    }

    /// A song from History, now; what was to come still comes after it.
    func playAgain(_ track: Track) {
        if controlsElsewhere { addToQueue(track); return }
        guard queue.indices.contains(index) else { startFresh(with: track); return }
        queue.insert(track, at: index + 1)
        userQueued += 1
        next()
    }

    func seedHeard(_ older: [Track]) { heard.seed(older) }

    func clearHeard() {
        let before = heard
        heard.songs = heard.songs.suffix(1).filter { $0.uri == uri }
        FreshShuffle.forget()
        say("History cleared", icon: "clock") { [weak self] in self?.heard = before }
    }

    func setAside(_ track: Track, _ choice: AsideChoice) {
        let was = aside
        switch choice {
        case .month: aside.put(track)
        case .forGood: aside.put(track, forGood: true)
        case .artist(let artist): aside.put(artist: artist)
        }
        leaveOut(choice.said, undoing: was)
    }

    func setAside(artist: ArtistRef) {
        let was = aside
        aside.put(artist: artist)
        leaveOut(AsideChoice.artist(artist).said, undoing: was)
    }

    /// Lists skip what's set aside, the song playing too. What you queued yourself stays.
    private func leaveOut(_ said: String, undoing asideBefore: SongsAside) {
        let out = aside, before = queue
        var passed = 0
        if !controlsElsewhere, playing, queue.indices.contains(index), out.has(queue[index]) {
            // Straight to one that stays, not through all of an artist's.
            while index + 1 < queue.count, userQueued == 0, out.has(queue[index + 1]), queue[(index + 1)...].contains(where: { !out.has($0) }) { queue.remove(at: index + 1); passed += 1 }
            next()
        }
        let order = originalOrder, was = index + passed, now = queue.indices.contains(index) ? queue[index] : nil
        let first = index + 1 + userQueued
        if index >= 0, first <= queue.count {
            // The ones before it too, for when the list starts over.
            let past = queue[..<index].filter { !out.has($0) }
            queue = past + queue[index..<first] + queue[first...].filter { !out.has($0) }
            index = past.count
            originalOrder.removeAll { out.has($0) && $0.uri != now?.uri }
            saveSession()
            preloadNext()
        }
        let after = queue, at = index
        say(said, icon: "archivebox") { [weak self] in
            guard let self else { return }
            aside = asideBefore
            // Back in its place, unless the queue has moved on since.
            if queue == after, index == at { queue = before; index = was; originalOrder = order; saveSession(); preloadNext() }
        }
    }

    func bringBack(_ track: Track) { aside.bringBack(track); sayBack() }
    func bringBack(song uri: String) { aside.bringBack(song: uri); sayBack() }
    func bringBack(artist: ArtistRef) { aside.bringBack(artist: artist.id); sayBack() }
    private func sayBack() { say("Back in lists", icon: "arrow.uturn.backward") }

    func clearUpcoming() {
        guard queue.indices.contains(index) else { return }
        queue = Array(queue[0...index])
        userQueued = 0; nowQueued = false
        expectsMore = false
        saveSession()
    }

    func toggleShuffle() {
        if controlsElsewhere { shuffleElsewhere(); return }
        shuffle.toggle()
        guard queue.indices.contains(index) else { return }
        let current = queue[index]
        let kept = queuedByYou
        let restStart = index + 1 + kept.count
        if shuffle {
            // Your queued songs stay next; only the playlist's rest is mixed.
            let rest = restStart < queue.count ? Array(queue[restStart...]) : []
            queue = Array(queue[0...index]) + kept + Self.spreadByArtist(FreshShuffle.mixed(rest))
        } else if !originalOrder.isEmpty, let at = originalOrder.firstIndex(of: current) {
            queue = originalOrder
            index = at
            queue.insert(contentsOf: kept, at: index + 1)
        }
        saveSession()
        preloadNext()
        updateLockScreen()
    }

    func next() {
        if controlsElsewhere { skipElsewhere(next: true); return }
        stopHold()
        var state = queueState
        if state.next(repeatAll: repeatAll) {
            queueState = state
            if startKind != .follow { startKind = .skip }
            playCurrent()
        }
    }

    /// `always`: also further into the song, which else starts over.
    func previous(always: Bool = false) {
        if controlsElsewhere { skipElsewhere(next: false); return }
        stopHold()
        var state = queueState
        let first = firstMs(of: currentUri)
        if !always && positionMs > first + 3000 || (index == 0 && !nowQueued) || !state.previous() {
            seek(toMs: first)
        } else {
            queueState = state
            startKind = .skip
            playCurrent()
        }
    }

    func jump(to newIndex: Int) {
        guard queue.indices.contains(newIndex) else { return }
        var state = queueState
        state.jump(to: newIndex)
        queueState = state
        playCurrent()
    }

    func moveQueue(from: IndexSet, to: Int) {
        // Only songs after the one playing move, so `index` stays put.
        queue.move(fromOffsets: from, toOffset: to)
        userQueued = min(userQueued, max(0, queue.count - index - 1))
        // The list shows it: no message over the buttons.
        Haptics.tick()
        saveSession()
        preloadNext()
    }

    func removeFromQueue(at offsets: IndexSet) {
        let block = (index + 1)..<(index + 1 + userQueued)
        userQueued -= offsets.filter { block.contains($0) }.count
        let before = offsets.filter { $0 < index }.count
        queue.remove(atOffsets: offsets)
        index = max(0, index - before)
        Haptics.success()
        say("Removed from queue", icon: "minus.circle")
        saveSession()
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
        if let last = heard.songs.last, last.uri != track.uri { FreshShuffle.ended(last.uri, since: heard.since) }
        heard.started(track)
        let from = startAtMs ?? firstMs(of: track.uri)
        positionMs = from
        startEngine(link: track.uri, from: from)
        startAtMs = nil
        saveSession()
        // The new song at once, not when the engine gets round to it (while
        // signing in again that can take a while).
        updateLockScreen()
    }

    /// The song that should be playing: the queue's, or the pasted link's.
    var currentUri: String {
        queue.indices.contains(index) ? queue[index].uri : uri
    }


    private var pendingPlay: (link: String, ms: Double)?
    private var reconnecting = false { didSet { if reconnecting { reconnectingSince = Date() } } }
    private var reconnectingSince = Date()
    /// Failed reconnects in a row, for the wait before the next try.
    private var reconnectFailures = 0
    private var retryTask: Task<Void, Never>?
    /// This phone has a sign-in that worked before, so a failure to sign in
    /// is the network's fault and worth trying again (opening in a dead zone).
    private var usesSavedSignIn = false
    private var canRetrySignIn: Bool { signedInAs != nil || usesSavedSignIn }
    private let network = NWPathMonitor()

    /// Signs in again with the saved sign-in, after Spotify dropped the connection.
    private func reconnect() {
        guard !reconnecting else { return }
        retryTask?.cancel()
        retryTask = nil
        reconnecting = true
        do {
            if engine?.hasSavedSignIn() == true {
                try engine?.signInSaved()
            } else if let saved = Keychain.load() {
                try engine?.signInWithPairing(pairingJson: saved)
            } else {
                reconnecting = false
                needsSignIn = true
                status = "Signed out. Sign in again in Settings."
            }
        } catch {
            reconnecting = false
            scheduleReconnect()
        }
    }

    /// A reconnect failed (a dead zone, a tunnel): try again, waiting longer
    /// each time up to a minute. The network coming back tries at once.
    private func scheduleReconnect() {
        guard canRetrySignIn, retryTask == nil else { return }
        reconnectFailures += 1
        let wait = min(60, 2 << min(reconnectFailures, 5))
        status = "No connection. Trying again in \(wait) s…"
        retryTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(wait) * 1_000_000_000)
            guard let self, !Task.isCancelled else { return }
            self.retryTask = nil
            self.reconnect()
        }
    }

    /// Reconnects now if the connection is down: the network came back, or
    /// the app came to the front, so the next tap plays without waiting.
    func reconnectIfDown() {
        guard canRetrySignIn, !reconnecting, engine?.isConnected() == false else { return }
        reconnectFailures = 0
        reconnect()
    }

    private func startEngine(link: String, from ms: Double = 0) {
        localShown = nil
        userPaused = false
        playsPastTrim = false
        loading = true
        loadingSince = Date()
        if tapAt == nil { tapAt = Date() }
        // Also a new connection on its way: a song asked for over one that
        // isn't up yet fails.
        let stillSigningIn = reconnecting || retryTask != nil
        if stillSigningIn || (signedInAs != nil && engine?.isConnected() == false) {
            // The connection died while the app sat idle, or the app is still
            // signing in after opening: sign in, then play.
            pendingPlay = (link, ms)
            status = "Reconnecting…"
            // Not the song before, still waiting to be heard, under the new one's name.
            audio.hold()
            reconnect()
            return
        }
        audio.letThrough()
        if !crossing { audio.dropEcho(over: 0.12) }
        heardBaseMs = ms
        endWait?.cancel()
        do {
            try audio.start()
            applySpeed(for: link)
            engine?.connectSpeed(speed: Float(speed))
            engine?.setPlayContext(uri: contextUri)
            let at = UInt32(max(0, ms))
            if crossing { try engine?.playOver(link: link, positionMs: at) } else { try engine?.play(link: link, positionMs: at) }
            needsLoad = false
        } catch {
            status = "Couldn't play: \(Self.plain(error))"
            loading = false
            loadingSince = nil
            tapAt = nil
            say(status, icon: "exclamationmark.circle")
        }
    }

    /// Low Data Mode is on for the connection in use.
    private var savesData = false
    /// The connection the sound quality goes by.
    private var settled = SettledConnection()
    private var signal = SignalNote()
    private var storageKept = Date()
    private var storageNoted = Date.distantPast

    private func keepStorage(now: Date = Date()) {
        guard !Demo.on, now.timeIntervalSince(storageKept) > 600 else { return }
        storageKept = now
        let notes = now.timeIntervalSince(storageNoted) > 3600
        if notes { storageNoted = now }
        let engine = engine
        Task.detached(priority: .background) {
            Storage.upkeep(engine: engine)
            if notes { DayLog.note("Storage", Storage.summary) }
        }
    }
    private var asksKbps: UInt32 = 0
    /// For the day log.
    private var connectionName: String {
        (offlineSince != nil ? "offline" : paysForData ? "cellular" : "Wi-Fi") + (savesData ? ", Low Data Mode" : "") + ", \(asksKbps) kbps"
    }
    /// When the song was moved, until sound comes again.
    private var soughtAt: Date?

    /// Tells the player which quality to ask for: as picked for the
    /// connection in use, and what it can carry.
    func applyQuality() {
        engine?.setLeveling(on: SoundQuality.levels)
        let picked = SoundQuality.saved(settled.pays ? SoundQuality.cellularKey : SoundQuality.wifiKey)
        let kbps = picked.kbps(weak: signal.isWeak(), savesData: settled.saves)
        guard let engine, kbps != asksKbps else { return }
        asksKbps = kbps
        engine.setQuality(kbps: kbps)
        DayLog.note("Sound quality", connectionName + (signal.isWeak() ? ", weak signal" : ""))
    }

    /// Enough sound is waiting that other downloads can't hold it up.
    var soundIsAhead: Bool {
        mirroring || (playing && !loading && (engine?.queuedFrames() ?? 0) > UInt64(AudioOut.rate * 5))
    }

    /// Opened again: the song left off at is got ready, so Play starts it at
    /// once. Its start only when data costs; nothing in Low Data Mode.
    private func warmUp() {
        guard !warmed, needsLoad, pendingPlay == nil, !currentUri.isEmpty, !savesData else { return }
        warmed = true
        if paysForData { engine?.prefetch(links: [currentUri]) } else { engine?.preload(link: currentUri) }
    }

    private func preloadNext() {
        guard index + 1 < queue.count else { return }
        engine?.preload(link: queue[index + 1].uri)
        // The starts of the ones after, so skipping again is quick too, once
        // this song has plenty of sound: skipping through many asks for less,
        // and Spotify holds songs back when asked for too many. Not in Low Data Mode.
        guard !savesData, further == nil else { return }
        further = Task { [weak self] in
            while let self, !Task.isCancelled, !self.soundIsAhead { try? await Task.sleep(for: .milliseconds(500)) }
            guard let self, !Task.isCancelled else { return }
            self.further = nil
            guard self.index + 2 < self.queue.count else { return }
            self.engine?.prefetch(links: self.queue[(self.index + 2)...].prefix(2).map(\.uri))
        }
    }
    /// Waiting to get the songs after the next one ready.
    private var further: Task<Void, Never>?

    func togglePause() {
        if controlsElsewhere { playPauseElsewhere(); return }
        stopHold()
        if playing { pause() } else { resume() }
    }

    func pause() {
        // Say so at once: the safety timer must not read a pause as a stall,
        // even before (or without) the engine's own "paused" event.
        userPaused = true
        playing = false
        loading = false
        loadingSince = nil
        engine?.pause()
        audio.pause()
        updateLockScreen()
    }

    func resume() {
        // Pressing play yourself cancels any resume waiting for a call to end.
        resumeWhenCallEnds = false
        resumeAfterInterruption = false
        userPaused = false
        lastProgress = Date()
        playAskedAt = Date()
        if let pending = pendingPlay {
            // Paused while reconnecting: start it once signed in again.
            if engine?.isConnected() == true, !reconnecting {
                pendingPlay = nil
                startEngine(link: pending.link, from: pending.ms)
            } else {
                // Shows it's coming, and doesn't sit out the wait for the next try.
                loading = true
                loadingSince = Date()
                reconnect()
            }
            return
        }
        if needsLoad {
            // Reopened: load the song where it was left.
            startKind = .reopen
            // This phone's own song, also while another device's is shown.
            let at = localShown?.positionMs ?? positionMs
            let from = SoundRest.start(atMs: at, durationMs: localShown?.durationMs ?? durationMs)
            startEngine(link: currentUri, from: trims[currentUri]?.start(at: from) ?? from)
            return
        }
        try? audio.start()
        engine?.resume()
        playing = true
        updateLockScreen()
    }

    /// When a pause nobody asked for was last undone.
    private var ownPauseAt = Date.distantPast
    /// Play and pause from outside the app, once for each press.
    private var outsideButton = OnePress()

    /// When play was last pressed, or iOS gave the sound back.
    private var playAskedAt = Date.distantPast

    /// `tell`: your other devices show the new spot too.
    func seek(toMs ms: Double, tell: Bool = true) {
        if controlsElsewhere { seekElsewhere(ms: ms); return }
        let clamped = max(0, min(ms, durationMs > 0 ? durationMs : ms))
        playsPastTrim = false
        positionMs = clamped
        heardBaseMs = clamped
        audio.dropEcho(over: 0.12)
        // To the very end: what is left plays out and the next song follows.
        if endGuard.over(currentUri), clamped < durationMs - 1000 {
            // The player reads some 10 seconds ahead, so near its end the song
            // is over for it and a jump back must open it again. Without this
            // the next song could start instead.
            endWait?.cancel()
            if playing { startKind = .reopen; startEngine(link: currentUri, from: clamped) } else { needsLoad = true }
        } else {
            soughtAt = playing && !loading ? Date() : nil
            engine?.seek(positionMs: UInt32(clamped))
        }
        if tell { engine?.connectSeek(uri: currentUri, positionMs: UInt32(clamped)) }
        updateLockScreen()
    }

    // MARK: Spotify Connect ("Spotifast" in Spotify's device list)

    /// Whether Spotifast shows up in Spotify's device list (Settings).
    /// Developer, off unless turned on: plays here count for Wrapped and
    /// Spotify's suggestions.
    static let tellPlaysKey = "tellPlays"
    static var tellsPlays: Bool { !Demo.on && UserDefaults.standard.bool(forKey: tellPlaysKey) }
    func tellPlays(_ on: Bool) {
        engine?.setTellPlays(on: on && !Demo.on)
        DayLog.note("Tell Spotify what you play", on ? "on" : "off")
    }
    /// One line in the log for every play sent, and what Spotify said to it.
    private func notePlaysTold() {
        for note in engine?.playsNotes() ?? [] {
            DayLog.note("Tell Spotify what you play", Redact.text(note))
            if let seconds = Self.accepted(note) { lastPlayLong = seconds }
        }
        guard Self.tellsPlays, playsListed == nil, (engine?.playsLong() ?? 0) > 0 else { return }
        playsListed = "Checking…"
        let ended = Date()
        let long = lastPlayLong
        Task { await lookForPlay(endedAt: ended, lasted: long) }
    }
    /// Accepted isn't listed: whether one shows in Spotify's Recently played,
    /// looked up once or twice each time the app is opened. Nothing yet: nil.
    private(set) var playsListed: String?
    /// How long the last one Spotify took was heard, in seconds.
    private var lastPlayLong: Double = 0
    nonisolated static func accepted(_ note: String) -> Double? {
        guard note.contains("accepted"), let digits = note.range(of: #"(?<=a play of )\d+(?= s)"#, options: .regularExpression).map({ note[$0] }), let seconds = Double(digits), seconds > 30 else { return nil }
        return seconds
    }
    private func lookForPlay(endedAt: Date, lasted: Double) async {
        var last = "Couldn’t check"
        for minutes in [3, 15] {
            try? await Task.sleep(for: .seconds(max(1, endedAt.addingTimeInterval(Double(minutes) * 60).timeIntervalSinceNow)))
            guard Self.tellsPlays else { playsListed = nil; return }
            if let list = try? await SpotifyAPI.current?.recentlyPlayed() {
                let times = Array(list.at.values)
                let there = Self.lists(times, endedAt: endedAt, lasted: lasted)
                // How far off the nearest one is: a wrong clock, or nothing at all.
                let off = times.map { abs($0.timeIntervalSince(endedAt)) }.min().map { "the nearest there is \(Int($0 / 60)) min away" } ?? "the list is empty"
                last = there ? "Yes" : "No"
                DayLog.note("Tell Spotify what you play", there ? "it's in Recently played" : "not in Recently played after \(minutes) minutes, \(off)")
                if there { break }
            } else { DayLog.note("Tell Spotify what you play", "Recently played couldn't be checked") }
        }
        playsListed = last
    }
    /// Spotify lists some by when they began and some by when they ended.
    nonisolated static func lists(_ played: [Date], endedAt: Date, lasted: Double = 0) -> Bool {
        played.contains { $0 > endedAt.addingTimeInterval(-lasted - 120) && $0 < endedAt.addingTimeInterval(120) }
    }
    /// How many Spotify took since the app opened, or what went wrong.
    var playsTold: String {
        let count = Int(engine?.playsTold() ?? 0), problem = engine?.playsProblem() ?? ""
        return problem.isEmpty ? "\(count) sent" : "\(count) sent. The last one failed: \(Redact.text(problem))"
    }
    static var showOnOtherDevices: Bool { UserDefaults.standard.object(forKey: "connectPresence") as? Bool ?? true }

    /// How Spotifast is named in Spotify's device list and to other devices:
    /// "Spotifast iPhone" (or iPad), unless the owner's PC packed a name of
    /// their own into the app (device-name.txt, never in the repo).
    static var connectName: String {
        if let url = Bundle.main.url(forResource: "device-name", withExtension: "txt"),
           let own = try? String(contentsOf: url, encoding: .utf8).replacingOccurrences(of: "\u{FEFF}", with: "").trimmingCharacters(in: .whitespacesAndNewlines),
           !own.isEmpty { return String(own.prefix(60)) }
        return defaultConnectName(pad: UIDevice.current.userInterfaceIdiom == .pad)
    }

    nonisolated static func defaultConnectName(pad: Bool) -> String { pad ? "Spotifast iPad" : "Spotifast iPhone" }

    /// Whether a device in Spotify's list is this Spotifast.
    nonisolated static func isSelf(_ name: String) -> Bool {
        name == connectNameCache || name == defaultConnectName(pad: false) || name == defaultConnectName(pad: true) || name == "Spotifast"
    }
    nonisolated(unsafe) static var connectNameCache = ""

    func setShowOnOtherDevices(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: "connectPresence")
        engine?.setConnect(on: on)
    }

    /// The playlist or album playing, for Spotify's device list, so the PC
    /// carries on in it.
    private var contextUri: String? {
        guard let source = playingSource else { return nil }
        switch source.kind {
        case .playlist, .album: return "spotify:\(source.kind.rawValue):\(source.id)"
        case .liked, .artist: return nil
        }
    }

    private var lastConnectSync = Date.distantPast

    /// At other speeds the silent copy drifts: put it back where the music is.
    private func syncConnect(_ now: Date) {
        guard playing, now.timeIntervalSince(lastConnectSync) > 10, !currentUri.isEmpty else { return }
        lastConnectSync = now
        // Follow, not just seek: if another device took over and gave it
        // back, Spotify needs the song loaded again, not a seek it ignores.
        engine?.connectFollow(uri: currentUri, contextUri: contextUri, positionMs: UInt32(heardNow()), playing: true)
        tellConnectVolume()
    }

    /// Tells Spotify's device list everything Spotifast is playing now: song,
    /// spot, playlist, shuffle, repeat, speed and volume.
    func tellConnect() {
        guard !currentUri.isEmpty else { return }
        engine?.connectSpeed(speed: Float(speed))
        engine?.connectFollow(uri: currentUri, contextUri: contextUri, positionMs: UInt32(heardNow()), playing: playing)
        tellConnectModes()
        tellConnectVolume()
    }

    private func tellConnectModes() {
        engine?.connectModes(shuffle: shuffle, repeatAll: repeatMode == 1, repeatOne: repeatMode == 2)
    }

    private var toldVolume: Float = -1
    private func tellConnectVolume() {
        let level = AVAudioSession.sharedInstance().outputVolume
        guard abs(level - toldVolume) > 0.01 else { return }
        toldVolume = level
        engine?.connectVolume(level: level)
    }

    /// Another device's playback, live (Spotify tells every device).
    private func showElsewhere(device: String, uri: String, positionMs: UInt32, durationMs: UInt32, playing remotePlaying: Bool,
                               shuffle remoteShuffle: Bool, repeatOn: Bool) {
        guard !device.isEmpty, !uri.isEmpty else { elsewhere = nil; return }
        // A song this phone knows needn't be asked for.
        let mine = described?.uri == uri ? described : queue.first { $0.uri == uri && $0.albumId != nil }
        let known = elsewhere?.uri == uri ? elsewhere?.track : mine
        // Connect says repeat on or off; keep "this song" if the Web API said so.
        let repeatMode = repeatOn ? max(1, elsewhere?.repeatMode ?? 1) : 0
        elsewhere = Elsewhere(device: device, uri: uri, positionMs: Double(positionMs), durationMs: Double(durationMs),
                              playing: remotePlaying, at: Date(), track: known, shuffle: remoteShuffle,
                              repeatMode: repeatMode, volume: elsewhere?.volume)
        guard known == nil else { return }
        Task { @MainActor in
            var found = await SpotifyAPI.current?.track(uri: uri)
            if found == nil {
                // A weak moment: once more, or it stays without a name and pages.
                try? await Task.sleep(for: .seconds(8))
                guard self.elsewhere?.uri == uri, self.elsewhere?.track == nil else { return }
                found = await SpotifyAPI.current?.track(uri: uri)
            }
            guard let track = found, self.elsewhere?.uri == uri else { return }
            self.elsewhere?.track = track
            self.updateLockScreen()
        }
    }

    /// Shows the other device's song in this phone's screens, keeping this
    /// phone's own to put back when the other device stops.
    private func mirrorElsewhere() {
        guard let e = elsewhere, !playing, !loading else { endMirror(restore: elsewhere == nil); return }
        if localShown == nil {
            localShown = LocalShown(uri: uri, title: title, artist: artist, albumName: albumName, coverUrl: coverUrl,
                                    durationMs: durationMs, positionMs: positionMs, waveform: waveform,
                                    shuffle: shuffle, repeatMode: repeatMode)
        }
        if uri != e.uri || (e.track != nil && title != e.track?.name) {
            uri = e.uri
            title = e.track?.name ?? ""
            artist = e.track?.artists ?? e.device
            albumName = e.track?.album ?? ""
            durationMs = e.durationMs
            waveform = engine?.waveform(uri: e.uri).map { Array($0) }
            if e.track?.cover != coverUrl { setCover(e.track?.cover) }
        }
        positionMs = e.nowMs
        showingModes = true
        shuffle = e.shuffle
        repeatMode = e.repeatMode
        showingModes = false
        updateLockScreen()
    }

    /// Back to this phone's own song (unless it's playing, which shows its own).
    private func endMirror(restore: Bool) {
        guard let local = localShown else { return }
        localShown = nil
        guard restore, !playing, !loading else { return }
        uri = local.uri; title = local.title; artist = local.artist; albumName = local.albumName
        durationMs = local.durationMs; positionMs = local.positionMs; waveform = local.waveform
        showingModes = true
        shuffle = local.shuffle; repeatMode = local.repeatMode
        showingModes = false
        setCover(local.coverUrl)
        updateLockScreen()
    }

    func shuffleElsewhere() {
        guard let e = elsewhere else { return }
        elsewhere?.shuffle = !e.shuffle
        Task { await SpotifyAPI.current?.setModesElsewhere(shuffle: !e.shuffle) }
    }

    func repeatElsewhere(_ next: Int) {
        guard let e = elsewhere, e.repeatMode != next else { return }
        elsewhere?.repeatMode = next
        Task { await SpotifyAPI.current?.setModesElsewhere(repeatMode: next) }
    }

    /// Your queued songs follow the song to another device. Any that don't
    /// arrive are still queued here, and you're told.
    func sendQueue(_ songs: [Track], to device: SpotifyDevice?) {
        guard !songs.isEmpty else { return }
        Task {
            var device = device
            if device == nil {
                // Paused from outside isn't always taken over: getting in the
                // car sent the whole queue to nobody. Only to one that plays.
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                guard !playing, let there = await SpotifyAPI.current?.remotePlayback(), Self.takesQueue(there, playingHere: playing) else { return }
                device = there.device
            }
            let sent = await SpotifyAPI.current?.addToQueueThere(songs, device: device) ?? 0
            guard sent < songs.count else { return }
            DayLog.note("Queue not taken along", "\(sent) of \(songs.count)")
            let left = songs.count - sent
            say("\(left) queued song\(left == 1 ? "" : "s") didn't go along. \(left == 1 ? "It's" : "They're") still in your queue here.", icon: "exclamationmark.circle")
        }
    }

    nonisolated static func takesQueue(_ there: RemotePlayback, playingHere: Bool) -> Bool {
        !playingHere && there.playing && !isSelf(there.device.name)
    }

    /// Another device didn't do what you asked: say so, and show how it really is.
    func elsewhereRefused(_ error: Error) {
        say(Self.plain(error), icon: "exclamationmark.circle")
        watchElsewhere()
    }

    /// The other device's volume, 0–100 (a slider; sent when it settles).
    func setVolumeElsewhere(_ percent: Int) {
        guard elsewhere != nil else { return }
        elsewhere?.volume = percent
        settle("remoteVolume", after: 0.25) { Task { await SpotifyAPI.current?.setVolumeElsewhere(percent) } }
    }

    func playPauseElsewhere() {
        guard let e = elsewhere else { return }
        let on = !e.playing
        elsewhere?.positionMs = e.nowMs
        elsewhere?.at = Date()
        elsewhere?.playing = on
        Task { await SpotifyAPI.current?.setPlayingElsewhere(on) }
    }

    func skipElsewhere(next: Bool) {
        // The new song arrives from Spotify in a moment.
        if !next, let e = elsewhere, e.nowMs > 3000 { seekElsewhere(ms: 0); return }
        Task { await SpotifyAPI.current?.skipElsewhere(next: next) }
    }

    func seekElsewhere(ms: Double) {
        guard elsewhere != nil else { return }
        elsewhere?.positionMs = ms
        elsewhere?.at = Date()
        updateLockScreen()
        Task { await SpotifyAPI.current?.seekElsewhere(ms: Int(ms)) }
    }

    /// The song just went to another device: show it there at once (the
    /// live updates from Spotify Connect follow), make sure it carried on
    /// from the right spot, and keep showing it while it plays there.
    func handedOff(uri: String, atMs: Double, to device: SpotifyDevice?) {
        let sent = Date()
        if let device, elsewhere == nil {
            elsewhere = Elsewhere(device: device.name, uri: uri, positionMs: atMs, durationMs: durationMs,
                                  playing: true, at: sent, track: nowTrack)
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard let api = SpotifyAPI.current, let remote = await api.remotePlayback(), remote.track.uri == uri,
                  !AppModel.isSelf(remote.device.name) else { self.watchElsewhere(); return }
            // A device that was idle can start a handed-over song from the
            // top: put it where it should be.
            let expected = Self.handoffPosition(sentAtMs: atMs, sent: sent, now: Date())
            if Self.needsHandoffFix(reported: Double(remote.progressMs), expected: expected) {
                await api.seekElsewhere(ms: Int(expected), device: remote.device)
            }
            self.watchElsewhere()
        }
    }

    /// Where a handed-over song should be by now (the other device plays at 1×).
    nonisolated static func handoffPosition(sentAtMs: Double, sent: Date, now: Date) -> Double {
        sentAtMs + max(0, now.timeIntervalSince(sent)) * 1000
    }

    /// More than 4 s off (it started over, say) is worth fixing.
    nonisolated static func needsHandoffFix(reported: Double, expected: Double) -> Bool {
        abs(reported - expected) > 4000
    }

    private var elsewhereWatch: Task<Void, Never>?

    /// When to look at the other device again: just after its song ends, or
    /// every two minutes; every five while it's paused.
    nonisolated static func watchWait(playing: Bool, leftMs: Double) -> Double {
        playing ? min(120, max(20, leftMs / 1000 + 2)) : 300
    }

    /// While another device plays and this phone doesn't, asks Spotify now
    /// and then what's playing there (Spotify Connect tells changes at once), so the bar and Now Playing stay
    /// right even when Spotify Connect's live updates don't come.
    func watchElsewhere() {
        guard elsewhereWatch == nil, !Demo.on else { return }
        elsewhereWatch = Task { @MainActor [weak self] in
            defer { self?.elsewhereWatch = nil }
            var failures = 0
            while let self, !Task.isCancelled, !self.playing {
                guard let api = SpotifyAPI.current else { return }
                let answer: RemotePlayback?
                do { answer = try await api.remotePlayback(background: true); failures = 0 } catch {
                    // Told to wait: Spotify Connect's own updates go on.
                    if error is LimitError { try? await Task.sleep(nanoseconds: 300_000_000_000); continue }
                    // No signal: ask less, then stop.
                    failures += 1
                    if failures >= 5 { self.elsewhere = nil; return }
                    try? await Task.sleep(nanoseconds: 30_000_000_000)
                    continue
                }
                // It started playing here while Spotify was answering.
                if self.playing { return }
                if let remote = answer, !AppModel.isSelf(remote.device.name) {
                    let known = self.elsewhere?.uri == remote.track.uri ? self.elsewhere?.track : nil
                    self.elsewhere = Elsewhere(device: remote.device.name, uri: remote.track.uri,
                                               positionMs: Double(remote.progressMs), durationMs: Double(remote.track.durationMs),
                                               playing: remote.playing, at: Date(), track: known ?? remote.track,
                                               shuffle: remote.shuffle, repeatMode: remote.repeatMode, volume: remote.volume)
                } else {
                    self.elsewhere = nil
                    return
                }
                let left = Double(answer?.track.durationMs ?? 0) - Double(answer?.progressMs ?? 0)
                try? await Task.sleep(nanoseconds: UInt64(Self.watchWait(playing: answer?.playing == true, leftMs: left) * 1_000_000_000))
            }
        }
    }

    /// "Continue here" from the bar: Spotifast takes the song from the
    /// other device at its spot, in its playlist or album.
    func takeOverElsewhere() async {
        guard let api = SpotifyAPI.current else { return }
        if let remote = await api.remotePlayback() {
            await api.pauseThere(remote.device)
            await continueHere(remote, api: api)
        } else if let e = elsewhere {
            await api.setPlayingElsewhere(false, quietly: true)
            if !takeInQueue(e.uri, from: e.nowMs, track: e.track) { play(link: e.uri, from: e.nowMs) }
        }
        elsewhere = nil
        say("Continuing here", icon: ThisDevice.icon)
    }

    /// Another Spotify app sent a song to "Spotifast": play it for real here,
    /// in its playlist or album when Spotify says which.
    private func connectPlay(uri: String, positionMs: Int) {
        if uri == currentUri {
            if !playing { resume() }
            return
        }
        engine?.connectAdopt(uri: uri)
        say("Playing from your other device", icon: ThisDevice.icon)
        Task { @MainActor in
            if let api = SpotifyAPI.current, let remote = await api.remotePlayback(), remote.track.uri == uri {
                await continueHere(RemotePlayback(device: remote.device, track: remote.track, progressMs: positionMs,
                                                  playing: true, context: remote.context), api: api)
            } else if !takeInQueue(uri, from: Double(positionMs)) {
                play(link: uri, from: Double(positionMs))
            }
        }
    }

    /// The song playing is always in the queue, with its name: one started
    /// from a link alone goes in now that Spotify said what it is.
    /// One another device handed over came without its album's and artists'
    /// pages, and had no Go to album: it gets those too.
    private func fillQueue(_ track: Track) {
        if queue.isEmpty {
            queue = [track]
            index = 0
            originalOrder = queue
            saveSession()
        } else if queue.indices.contains(index), queue[index].uri == track.uri, queue[index].name.isEmpty || queue[index].albumId == nil && track.albumId != nil {
            queue[index] = track
            saveSession()
        }
    }

    // MARK: Engine events

    func handle(_ event: EngineEvent) {
        switch event {
        case .signedIn(let username):
            signedInAs = username
            needsSignIn = false
            DayLog.note("Spotify connected", connectionName)
            phoneSignIn = nil
            phoneSignInMessage = ""
            status = "Signed in"
            reconnecting = false
            usesSavedSignIn = true
            reconnectFailures = 0
            retryTask?.cancel()
            retryTask = nil
            if let pending = pendingPlay, !userPaused {
                pendingPlay = nil
                // The song never stopped: only the connection was replaced.
                if engine?.keptPlaying() == true, playing, !loading, pending.link == currentUri, (engine?.queuedFrames() ?? 0) > 0 {
                    DayLog.note("The song played on", "over the new connection")
                    preloadNext()
                } else {
                    // What was already here played on meanwhile: from there.
                    startEngine(link: pending.link, from: playing && !loading && pending.link == currentUri ? heardNow() : pending.ms)
                }
            }
            if let saved = engine?.savedSignIn() { Keychain.save(saved) }
            warmUp()
            Self.connectNameCache = Self.connectName
            engine?.setConnectName(name: Self.connectName, tablet: UIDevice.current.userInterfaceIdiom == .pad)
            engine?.setConnect(on: Self.showOnOtherDevices)
            engine?.setTellPlays(on: Self.tellsPlays)
            // Opened while the PC plays: show it.
            if !playing { watchElsewhere() }
        case .signInFailed(let message):
            DayLog.note("Spotify didn't connect", message)
            reconnecting = false
            if phoneSignIn != nil {
                phoneSignIn = nil
                phoneSignInMessage = message
                return
            }
            if canRetrySignIn {
                // Signed in before, so the sign-in is good: the network is the
                // problem. Keep the song waiting and try again.
                scheduleReconnect()
            } else {
                status = "Sign-in failed: \(message)"
                pendingPlay = nil
            }
        case .loading(let uri):
            if uri != self.uri { waveform = engine?.waveform(uri: uri).map { Array($0) } }
            self.uri = uri
            status = "Loading…"
        case .playing(let uri, _):
            self.uri = uri
            endGuard.started()
            if userPaused {
                // A late start (a retry that finished after the pause): keep it paused.
                engine?.pause()
                return
            }
            if !audio.isRunning { try? audio.start() }
            positionMs = heardNow()
            playing = true
            loading = false
            loadingSince = nil
            loadsGivenUp = 0
            loadRescues = 0
            lastProgress = Date()
            if let tapAt {
                // How long the song took to start, for Settings.
                let took = Date().timeIntervalSince(tapAt)
                startTimes = Array((startTimes + [took]).suffix(10))
                let steps = engine?.loadSteps(link: uri)
                Waits.shared.note(startKind, took, [connectionName, steps].compactMap { $0 }.joined(separator: "; "))
                signal.started(after: took)
                applyQuality()
                startKind = .pick
                if let steps {
                    startSteps = Array(([String(format: "%.1f s: ", took) + steps] + startSteps).prefix(5))
                }
                self.tapAt = nil
            }
            status = "Playing"
            elsewhere = nil
            engine?.connectFollow(uri: uri, contextUri: contextUri, positionMs: UInt32(positionMs), playing: true)
        case .paused(let uri, _):
            // A pause just before play was pressed (or iOS gave the sound
            // back), told late: it plays. If not, the stall watch sees it.
            if LatePause.ignore(userPaused: userPaused, playAskedAt: playAskedAt, now: Date()) {
                DayLog.note("Paused", "earlier, told late: plays on")
                return
            }
            // Nobody asked for it (the sound had nowhere to go for a moment):
            // it plays on. If it can't, the stall watch loads it again.
            if OwnPause.playsOn(userPaused: userPaused, playing: playing, lastTime: ownPauseAt, now: Date()) {
                ownPauseAt = Date()
                DayLog.note("Paused", "by itself: plays on")
                if !audio.isRunning { try? audio.start() }
                engine?.resume()
                return
            }
            self.uri = uri
            engine?.connectPause(uri: uri)
            DayLog.note("Paused", userPaused ? "by hand or iOS" : "by itself")
            positionMs = heardNow()
            playing = false
            loading = false
            loadingSince = nil
            tapAt = nil
            status = "Paused"
            savePosition()
        case .position:
            break // the heard position comes from the frames iOS played
        case .track(let uri, let title, let artist, let album, let duration, let cover, let albumId, let artists, let explicit):
            if uri != self.uri, UIApplication.shared.applicationState == .active { MemoryWatch.shared.songBegan() }
            if uri != self.uri || waveform == nil { waveform = engine?.waveform(uri: uri).map { Array($0) } }
            self.uri = uri
            self.title = title
            self.artist = artist
            self.albumName = album
            durationMs = Double(duration)
            let refs = artists.map { ArtistRef(id: $0.id, name: $0.name) }
            described = Track(uri: uri, name: title, artists: artist, album: album, durationMs: Int(duration), cover: cover,
                              albumId: albumId, artistId: refs.first?.id, artistRefs: refs.isEmpty ? nil : refs, explicit: explicit ? true : nil)
            if let described { fillQueue(described) }
            if cover != coverUrl { setCover(cover) }
            applySpeed(for: uri)
            preloadNext()
        case .ended(let uri):
            // A song's end moves on once: a second "ended" for the same song
            // (seeking to the very end can send more than one) must not start
            // the next song again.
            if endGuard.shouldMoveOn(after: uri) { finishWhenHeard() }
        case .unavailable(let gone):
            // Another song's (the next one, being got ready) says nothing
            // about this one, which was skipped for it.
            guard gone == currentUri || gone == self.uri else {
                DayLog.note("Another song isn't available", "this one plays on")
                return
            }
            status = "That song isn't available"
            DayLog.note("Song not available")
            loading = false
            say(status, icon: "exclamationmark.circle")
            if canNext { next() } else { playing = false; needsLoad = true }
        case .disconnected:
            droppedAt = Date()
            DayLog.note("Spotify's connection dropped", [playing ? "while playing" : "", engine?.lastDrop() ?? "", connectionName].filter { !$0.isEmpty }.joined(separator: ", "))
            if playing { log(gap: "Spotify's connection dropped: signing in again", at: Date()) }
            // Resume this song where it was once the connection is back.
            if playing || loading, !currentUri.isEmpty { pendingPlay = (currentUri, heardNow()) }
            status = "Reconnecting…"
            reconnect()
        case .stopped:
            if playing { DayLog.note("Player stopped") }
            positionMs = heardNow()
            playing = false
            needsLoad = true
        case .waveform(let uri):
            guard uri == self.uri, let bars = engine?.waveform(uri: uri) else { return }
            withAnimation(.easeOut(duration: 0.6)) { waveform = Array(bars) }
        case .connectReady:
            if playing { tellConnect() }
        case .connectElsewhere(let device, let uri, _, let positionMs, let durationMs, let remotePlaying, let remoteShuffle, let remoteRepeat):
            showElsewhere(device: device, uri: uri, positionMs: positionMs, durationMs: durationMs, playing: remotePlaying,
                          shuffle: remoteShuffle, repeatOn: remoteRepeat)
            return
        case .connectPlay(let uri, let positionMs):
            connectPlay(uri: uri, positionMs: Int(positionMs))
        case .connectPause(let uri, _):
            // The PC took the song (or paused Spotifast from there).
            guard uri == currentUri, playing else { return }
            let at = heardNow()
            pause()
            say("Playing on another device", icon: "desktopcomputer")
            handedOff(uri: uri, atMs: at, to: nil)
            // Your queued songs go along to the PC's queue.
            sendQueue(queuedHere, to: nil)
        }
        updateLockScreen()
    }


    /// The engine says a song ended when it finished decoding, about two seconds
    /// before it is heard to end. Wait for the last of it, then go on.
    private var brokeAt: (uri: String, ms: Double)?
    private func finishWhenHeard() {
        endWait?.cancel()
        endWait = Task { [weak self] in
            while let self, !Task.isCancelled, self.queuedMs > 45 {
                let lead = self.crossfadeMs
                // Not when its download broke: the rest of it comes first.
                if lead > 0, self.queuedMs <= lead, self.playing, !EndGuard.cutShort(heardMs: self.heardNow() + self.queuedMs, durationMs: self.durationMs) {
                    self.crossing = true
                    self.songIsOver()
                    self.crossing = false
                    return
                }
                try? await Task.sleep(nanoseconds: 80_000_000)
            }
            guard let self, !Task.isCancelled else { return }
            // Its download broke partway (the signal went): carry on from the
            // same spot instead of skipping the rest. Once for each spot.
            let at = self.heardNow(), link = self.currentUri
            if EndGuard.cutShort(heardMs: at, durationMs: self.durationMs), self.brokeAt?.uri != link || at - (self.brokeAt?.ms ?? 0) > 10_000 {
                self.brokeAt = (link, at)
                self.log(gap: "Picked up: the song's download broke", at: Date())
                self.startEngine(link: link, from: at)
                return
            }
            self.songIsOver()
        }
    }

    private var queuedMs: Double { Double(engine?.queuedFrames() ?? 0) / AudioOut.rate * 1000 }
    /// The song being started comes in over the end of the one before.
    private var crossing = false

    /// How much of this song's end the next one plays over; 0 for none.
    private var crossfadeMs: Double {
        let seconds = Crossfade.saved
        guard seconds > 0, !sleepAtEnd, repeatMode != 2, engine?.isConnected() == true else { return 0 }
        var after = queueState
        guard queue.indices.contains(index), after.next(repeatAll: repeatAll), after.tracks.indices.contains(after.index) else { return 0 }
        guard Crossfade.fits(queue[index], then: after.tracks[after.index], shuffled: shuffle) else { return 0 }
        return Crossfade.ms(seconds: seconds, speed: speed, songMs: durationMs)
    }

    /// What comes after a song: the next one, itself again, or quiet.
    private func songIsOver() {
        if sleepAtEnd {
            sleepAtEnd = false
            playing = false
            needsLoad = true
            positionMs = durationMs
            updateLockScreen()
            say("Sleep timer: stopped")
        } else if repeatMode == 2, !queue.isEmpty {
            playCurrent()
        } else if canNext {
            startKind = .follow
            next()
        } else {
            playing = false; needsLoad = true; status = "Song ended"; positionMs = durationMs; updateLockScreen()
        }
    }

    /// The song reached the end you picked for it, before its own.
    private func endEarly() {
        endWait?.cancel()
        // Its own end, if the player already read that far, must not move on again.
        _ = endGuard.shouldMoveOn(after: uri)
        if sleepAtEnd || (repeatMode != 2 && !canNext) || queue.isEmpty {
            // Nothing follows: the rest of it must not be heard.
            userPaused = true
            engine?.pause()
            audio.pause()
        }
        songIsOver()
    }

    /// The position being heard: where iOS started plus frames it has played.
    private func heardNow() -> Double {
        let played = Double(engine?.playedFrames() ?? 0) / AudioOut.rate * 1000
        // Sing hands the sound on a little later than it took it.
        let now = heardBaseMs + max(0, played - audio.voiceDelay * 1000)
        return durationMs > 0 ? min(now, durationMs) : now
    }

    /// Moves the bar about eight times a second while a song plays.
    private func startTicker() {
        ticker = Task { [weak self] in
            var ticks = 0
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 120_000_000)
                self?.watchForStalls()
                if let self {
                    self.keepStorage()
                    DeviceNotes.shared.beat(playing: self.playing)
                    DayLog.state { "\(self.playing ? "playing" : "not playing"), \(self.connectionName), \(SpotifyAPI.current?.requestsThisHour ?? 0) requests this hour" }
                }
                self?.keepSystemPlayerRight()
                if let self { LastRun.mark(playing: self.playing, canvas: CanvasStore.shared.file(for: self.uri) != nil) }
                if let self, self.mirroring, let e = self.elsewhere { self.positionMs = e.nowMs }
                if let self {
                    let heard = self.playing && !self.loading ? self.heardNow() : self.positionMs
                    LyricsActivity.shared.tick(self, at: heard)
                    self.followLine(at: heard)
                    LockCanvas.shared.tick(self)
                }
                guard let self, self.playing else { continue }
                self.audio.sleepLevel = SleepFade.level(until: self.sleepAt)
                if let at = self.sleepAt, Date() >= at {
                    self.sleepAt = nil
                    self.pause()
                    self.say("Sleep timer: paused")
                }
                let now = self.heardNow()
                ticks += 1
                if ticks % 40 == 0 { self.savePosition() }
                // Only as it's passed: move beyond it yourself and the song plays on.
                if self.part == nil, !self.playsPastTrim, !self.loading, !self.mirroring, let trim = self.trim, trim.passed(from: self.positionMs, to: now) {
                    self.endEarly()
                    continue
                }
                // Another song is waiting for the connection: not its time.
                if self.pendingPlay == nil || !self.loading { self.positionMs = now }
                self.repeatPart(at: now)
            }
        }
    }

    /// Back to the start of the part being repeated.
    private func repeatPart(at now: Double) {
        guard let part else { return }
        guard part.uri == uri else { self.part = nil; return }
        // Not again until the jump back has been heard.
        guard now >= part.to, !loading, Date().timeIntervalSince(partAt) > 0.8 else { return }
        partAt = Date()
        // Every few seconds: not worth telling the other devices.
        seek(toMs: part.from, tell: false)
    }

    // MARK: Speed

    /// Sets the speed for the song playing now; it keeps it from here on.
    /// Live while a slider drags: only what changed reaches the audio (a rate
    /// change is cheap; reverb is touched only when it flips). Saving and the
    /// lock screen wait until the dragging settles, so a fast drag never
    /// floods the phone with writes and lock screen updates.
    func setSpeed(_ value: Double, reverb on: Bool? = nil) {
        let next = min(2, max(0.25, (value * 100).rounded() / 100))
        let reverbNext = on ?? reverb
        let speedChanged = abs(next - speed) > 0.0001
        let reverbChanged = reverbNext != reverb
        guard speedChanged || reverbChanged else { return }
        if speedChanged { speed = next; audio.setSpeed(next); engine?.connectSpeed(speed: Float(next)) }
        if reverbChanged { reverb = reverbNext; audio.setReverb(reverbNext) }
        if !uri.isEmpty, perSongSpeed || songSpeeds[uri] != nil {
            songSpeeds[uri] = SpeedPreset(name: "", speed: speed, reverb: reverb)
        }
        settle("speed") { [weak self] in
            guard let self else { return }
            UserDefaults.standard.set(self.speed, forKey: Self.lastSpeedKey)
            UserDefaults.standard.set(self.reverb, forKey: Self.lastSpeedKey + "Reverb")
            self.saveSongSpeeds()
            // The lock screen's clock runs at the new speed.
            self.updateLockScreen()
        }
    }

    /// Runs `work` once, a moment after the last call with the same name.
    func settle(_ name: String, after seconds: Double = 0.35, _ work: @escaping @MainActor () -> Void) {
        settling[name]?.cancel()
        settling[name] = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.settling[name] = nil
            work()
        }
    }

    func setReverb(_ on: Bool) {
        setSpeed(speed, reverb: on)
    }

    func apply(_ preset: SpeedPreset) {
        setSpeed(preset.speed, reverb: preset.reverb)
    }

    private func savePresets() {
        if let data = try? JSONEncoder().encode(presetList) { UserDefaults.standard.set(data, forKey: "presetOrder") }
        // The car's speed button steps through them.
        updateLockScreen()
    }

    func saveCurrentAsPreset(named name: String) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        // A name used before: the new speed takes its place. (It used to be dropped without a word.)
        let new = SpeedPreset(name: clean, speed: speed, reverb: reverb)
        if let at = presetList.firstIndex(where: { $0.name.lowercased() == clean.lowercased() }) { presetList[at] = new } else { presetList.append(new) }
        savePresets()
        say("Saved preset \(clean)", icon: "checkmark.circle")
    }

    /// This sound in the speed bubble's row, named by what it is. `back`: one
    /// just taken out, as it was if this is its sound; `old` makes place for it.
    func keepSound(back: SpeedPreset? = nil, over old: SpeedPreset? = nil) {
        var new = SpeedPreset(name: SpeedChoice.name(speed, reverb: reverb), speed: speed, reverb: reverb)
        if let back, SpeedChoice.same(back.speed, speed), back.reverb == reverb { new = back }
        // One of that name plays differently now: this sound takes its place.
        presetList.removeAll { $0.name == new.name && $0 != old }
        if let old, let at = presetList.firstIndex(of: old) { presetList[at] = new } else { presetList.append(new) }
        savePresets()
    }

    func deleteCustomPreset(_ preset: SpeedPreset) {
        presetList.removeAll { $0 == preset }
        customPresets.removeAll { $0 == preset }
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
        if let data = defaults.data(forKey: "presetOrder"), let saved = try? JSONDecoder().decode([SpeedPreset].self, from: data) {
            presetList = saved
        } else {
            presetList = customPresets
        }
        // Only presets you saved yourself: the app's own (Slowed + reverb, Normal,
        // Nightcore) are taken out once. Yours stay, in your order.
        if !defaults.bool(forKey: "presetsWithoutBuiltIns") {
            presetList.removeAll { SpeedPreset.builtIn.contains($0) }
            defaults.set(true, forKey: "presetsWithoutBuiltIns")
            savePresets()
        }
        // Until build 256 the bubble had six numbers of its own beside them.
        if !defaults.bool(forKey: "presetsInTheRow") {
            defaults.set(true, forKey: "presetsInTheRow")
            presetList = SpeedChoice.moved(from: defaults, into: presetList)
            savePresets()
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
        calls.onAllEnded = { [weak self] in
            guard let self, self.resumeWhenCallEnds else { return }
            self.resumeWhenCallEnds = false
            self.resumeAfterInterruption = false
            self.resume()
        }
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
                    DayLog.note("iOS paused the music", "a call, an alarm or another app")
                    // Already paused by the user before it: keep it that way afterwards.
                    // A second "began" during the same call keeps the first answer.
                    if !(self.calls.active && self.resumeAfterInterruption) { self.resumeAfterInterruption = self.playing }
                    self.pause()
                case .ended:
                    let options = (note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt).map(AVAudioSession.InterruptionOptions.init) ?? []
                    // Only when iOS says so, and never while a call is still going on
                    // (iOS can report "ended" mid-call, when the call's audio changes).
                    switch InterruptionRule.afterEnd(wasPlaying: self.resumeAfterInterruption,
                                                     iosSaysResume: options.contains(.shouldResume),
                                                     callGoingOn: self.calls.active) {
                    case .stayPaused:
                        DeviceNotes.note("After the interruption", "stays paused")
                        self.resumeAfterInterruption = false
                    case .waitForCallToEnd:
                        DeviceNotes.note("After the interruption", "waits for the call to end")
                        self.resumeWhenCallEnds = true
                    case .resume:
                        DeviceNotes.note("After the interruption", "plays on")
                        self.resume()
                    }
                @unknown default: break
                }
            }
        }
    }

    /// Unplugging headphones pauses, as every music app does.
    private func watchHeadphones() {
        outputDevice = OutputDevice.current()
        NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.outputDevice = OutputDevice.current() }
        }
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
        /// Newer builds: your queued songs, the source page and its original order.
        var userQueued: Int?
        var source: MusicItem?
        var original: [Track]?
    }

    private static let sessionKey = "lastSession"

    /// The whole queue, kept in a file: a long playlist is too big for settings.
    private static var sessionFile: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Spotifast", isDirectory: true)
        return dir.appendingPathComponent("queue.json")
    }

    func saveSession() {
        guard queue.indices.contains(index) else { return }
        let saved = SavedSession(tracks: queue, index: index, positionMs: positionMs, from: playingFrom, shuffle: shuffle,
                                 userQueued: userQueued, source: playingSource, original: shuffle ? originalOrder : nil)
        let file = Self.sessionFile
        // Encoding a few thousand songs takes a moment: do it off the main thread,
        // one save after another so an older queue never overwrites a newer one.
        let previous = sessionSave
        sessionSave = Task.detached(priority: .utility) {
            await previous?.value
            if let data = try? JSONEncoder().encode(saved) { try? data.write(to: file, options: .atomic) }
        }
        savePosition()
    }

    private var sessionSave: Task<Void, Never>?

    /// Just where the song is: cheap, so it can be saved every few seconds.
    func savePosition() {
        UserDefaults.standard.set(positionMs, forKey: "lastPositionMs")
        UserDefaults.standard.set(currentUri, forKey: "lastPositionUri")
    }

    /// Reopening the app shows the last song, paused where it stopped.
    private func restoreSession() {
        let data = (try? Data(contentsOf: Self.sessionFile)) ?? UserDefaults.standard.data(forKey: Self.sessionKey)
        guard let data,
              let saved = try? JSONDecoder().decode(SavedSession.self, from: data),
              saved.tracks.indices.contains(saved.index) else { return }
        let track = saved.tracks[saved.index]
        queue = saved.tracks
        originalOrder = saved.original ?? saved.tracks
        index = saved.index
        userQueued = min(saved.userQueued ?? 0, max(0, saved.tracks.count - saved.index - 1))
        playingFrom = saved.from
        playingSource = saved.source
        shuffle = saved.shuffle
        uri = track.uri
        title = track.name
        artist = track.artists
        albumName = track.album
        durationMs = Double(track.durationMs)
        let defaults = UserDefaults.standard
        let at = defaults.string(forKey: "lastPositionUri") == track.uri ? defaults.double(forKey: "lastPositionMs") : saved.positionMs
        positionMs = at
        heardBaseMs = at
        setCover(track.cover)
        applySpeed(for: track.uri)
        needsLoad = true
    }

    // MARK: Lock screen

    /// Headphones and cars can send pause and play for one press; the second
    /// undid the first.
    private func countsAsPress(_ now: Date = Date()) -> Bool {
        if outsideButton.counts(now: now) { return true }
        DayLog.note("Button outside the app", "the same press again: left out")
        return false
    }

    /// Every button outside the app comes through here: the lock screen,
    /// Control Center, CarPlay, the steering wheel, headphones, a Bluetooth car.
    /// Each ends by telling the system the state it left, as the next press is
    /// made from what the system shows: left untold, a button works only once.
    func press(_ button: OutsideButton, now: Date = Date()) {
        switch button {
        case .play:
            guard countsAsPress(now) else { return }
            if controlsElsewhere { if elsewhere?.playing == false { playPauseElsewhere() } } else { resume() }
        case .pause:
            guard countsAsPress(now) else { return }
            if controlsElsewhere { if elsewhere?.playing == true { playPauseElsewhere() } } else { pause() }
        case .playPause:
            guard countsAsPress(now) else { return }
            togglePause()
        case .next: next()
        case .previous: previous()
        case .move(let ms): seek(toMs: max(0, ms))
        case .hold(let next, let down):
            stopHold()
            // One hold = one preset, however long it lasts (car stereos send
            // "pressed" and "let go" late). A second "pressed" within 0.8 s is
            // the same hold arriving twice, and is ignored.
            guard down, now.timeIntervalSince(holdStarted) > 0.8 else { return }
            holdStarted = now
            stepPreset(forward: next)
            DeviceNotes.note("Button outside the app", String(format: "held, speed now %g", speed))
        case .speed(let asked):
            guard !controlsElsewhere else { return }
            let before = speed
            let row = RemoteRules.row(presetList)
            let pick = rateButton.press(requested: asked, speed: speed, reverb: reverb, row: row)
            setSpeed(pick.speed, reverb: pick.reverb)
            DeviceNotes.note("Button outside the app", String(format: "speed: asked %g, was %g, now %g%@, of %d presets", asked, before, speed, reverb ? " with reverb" : "", row.count))
            say("Speed " + SpeedChoice.name(speed, reverb: reverb), icon: "speedometer")
        case .shuffle(let kind):
            if RemoteRules.shuffle(requested: kind, isOn: shuffle) != shuffle { toggleShuffle() }
            DeviceNotes.note("Button outside the app", "shuffle, now \(shuffle ? "on" : "off")")
        case .repeats(let kind):
            setRepeat(RemoteRules.repeatMode(requested: kind, current: repeatMode))
            DeviceNotes.note("Button outside the app", "repeat, now \(["off", "all", "one song"][min(2, max(0, repeatMode))])")
        }
        updateLockScreen()
    }
    private var rateButton = RateButton()

    /// Also for the widget, Siri and Shortcuts.
    func togglePauseFromOutside() { if countsAsPress() { togglePause() } }

    private func setUpLockScreen() {
        let center = MPRemoteCommandCenter.shared()
        func on(_ command: MPRemoteCommand, _ button: @escaping (MPRemoteCommandEvent) -> OutsideButton?) {
            command.addTarget { [weak self] event in
                guard let self, let button = button(event) else { return .commandFailed }
                self.press(button)
                return .success
            }
        }
        on(center.playCommand) { _ in .play }
        on(center.pauseCommand) { _ in .pause }
        on(center.togglePlayPauseCommand) { _ in .playPause }
        on(center.previousTrackCommand) { _ in .previous }
        on(center.nextTrackCommand) { _ in .next }
        on(center.changePlaybackPositionCommand) { ($0 as? MPChangePlaybackPositionCommandEvent).map { .move(ms: $0.positionTime * 1000) } }
        on(center.seekForwardCommand) { ($0 as? MPSeekCommandEvent).map { .hold(next: true, down: $0.type == .beginSeeking) } }
        on(center.seekBackwardCommand) { ($0 as? MPSeekCommandEvent).map { .hold(next: false, down: $0.type == .beginSeeking) } }
        on(center.changePlaybackRateCommand) { ($0 as? MPChangePlaybackRateCommandEvent).map { .speed(Double($0.playbackRate)) } }
        on(center.changeShuffleModeCommand) { .shuffle(($0 as? MPChangeShuffleModeCommandEvent)?.shuffleType) }
        on(center.changeRepeatModeCommand) { .repeats(($0 as? MPChangeRepeatModeCommandEvent)?.repeatType) }
        setUpExtraRemoteCommands()
    }

    private func setCover(_ link: String?) {
        coverUrl = link
        artwork = nil
        guard let link, URL(string: link) != nil else {
            tint = nil
            // Not the colours of the song before.
            CoverTint.shared.bright = nil
            CoverTint.shared.main = nil
            CoverTint.shared.edge = nil
            CoverTint.shared.paper = nil
            CoverTint.shared.head = []; CoverTint.shared.foot = []
            CoverTint.shared.color = nil
            return
        }
        Task { [weak self] in
            // Shared with the covers on screen, so it is usually already there.
            // A weak signal: tried again, or the lock screen and the Dynamic
            // Island stay without a cover for the whole song.
            var found: UIImage?
            for wait in [0.0, 3, 10, 30] {
                if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
                guard self?.coverUrl == link else { return }
                found = await CoverCache.image(link, pixels: 768)
                if found != nil { break }
            }
            guard let image = found, let self, self.coverUrl == link else { return }
            MemoryWatch.shared.step("cover \(Int(image.size.width * image.scale)) wide")
            self.artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
            let color = image.averageColor.map { Color(uiColor: $0.darkened()) }
            withAnimation(.easeInOut(duration: 0.6)) {
                self.tint = color
                // Album colours in a theme follow the cover.
                let own = image.coverColours
                CoverTint.shared.bright = own?.bright
                CoverTint.shared.main = own?.main
                CoverTint.shared.edge = own?.edge
                CoverTint.shared.paper = own?.paper
                CoverTint.shared.head = own?.head ?? []; CoverTint.shared.foot = own?.foot ?? []
                CoverTint.shared.color = image.averageColor
            }
            self.updateLockScreen()
        }
    }

    /// Shuffle and repeat as the lock screen and CarPlay show them.
    private func showModes() {
        let center = MPRemoteCommandCenter.shared()
        center.changeShuffleModeCommand.currentShuffleType = shuffle ? .items : .off
        center.changeRepeatModeCommand.currentRepeatType = RemoteRules.repeatType(repeatMode)
    }

    /// What iOS was last told: it moves the bar by itself from there.
    private var told = SystemClock()
    private var checkedSystem = Date.distantPast

    /// The speed iOS moves its bar at: still while a song loads, except for a
    /// moment between songs, where stopping would flash the play button.
    private var systemRate: Double {
        guard playing else { return 0 }
        return loading && Date().timeIntervalSince(loadingSince ?? Date()) > 1 ? 0 : speed
    }

    /// Once a second: when Apple's player (lock screen, Dynamic Island,
    /// Control Center, car, watch) shows another song, speed or spot than what
    /// is really heard, it's told again.
    func keepSystemPlayerRight(now: Date = Date()) {
        guard now.timeIntervalSince(checkedSystem) > 1 else { return }
        checkedSystem = now
        notePlaysTold()
        ResourceUse.noteJump()
        if controlsElsewhere, let e = elsewhere {
            // Another device's song too: it could stay on the wrong spot.
            if systemLostIt || told.isOff(uri: e.uri, ms: e.nowMs, rate: e.playing ? 1 : 0, now: now) { updateLockScreen() }
            return
        }
        guard hasTrack else { return }
        let next = MPRemoteCommandCenter.shared().nextTrackCommand
        if next.isEnabled != canNext { next.isEnabled = canNext }
        if systemLostIt || told.isOff(uri: currentUri, ms: playing && !loading ? heardNow() : positionMs, rate: systemRate, now: now) { updateLockScreen() }
    }

    private var playerLine = PlayerLine()
    private var lineNote = PlayerLine.Note()
    /// The line being sung, in Apple's player, when that's switched on.
    func followLine(at ms: Double, now: Date = Date()) {
        guard PlayerLine.wanted || playerLine.text != nil || lineNote.told > 0 else { return }
        let inCar = AVAudioSession.sharedInstance().currentRoute.outputs.contains { $0.portType == .carAudio }
        if playerLine.follows(self, at: ms, inCar: inCar, now: now) {
            tellSystemAgain()
            if playerLine.text != nil, !playerLine.fills { lineNote.told += 1 }
        }
        if let say = lineNote.due(held: !systemLostIt, now: now) { DayLog.note("Lyrics in Apple's player", say) }
    }

    /// The title iOS holds isn't the one it was told: something cleared it.
    private var toldTitle: String?
    /// The width of the car's display it was told for (Settings).
    private var toldWidth = CarText.width
    private var systemLostIt: Bool {
        toldWidth != CarText.width || toldTitle != nil && MPNowPlayingInfoCenter.default().nowPlayingInfo?[MPMediaItemPropertyTitle] as? String != toldTitle
    }

    /// The app was opened or left: the lock screen, Control Center, the car and
    /// the watch are told everything again, whatever they showed.
    func tellSystemAgain() {
        guard hasTrack || controlsElsewhere else { return }
        if playing, !loading { positionMs = heardNow() }
        let start = Date()
        updateLockScreen()
        let took = Date().timeIntervalSince(start)
        if took > 0.05 { DayLog.note("Slow", String(format: "Apple's player took %.0f ms", took * 1000)) }
    }

    private func updateLockScreen() {
        // Speed is this phone's own: no button for it over another device.
        let center = MPRemoteCommandCenter.shared(), width = CarText.width
        if center.changePlaybackRateCommand.isEnabled == controlsElsewhere { center.changePlaybackRateCommand.isEnabled = !controlsElsewhere }
        toldWidth = width
        if controlsElsewhere, let e = elsewhere {
            // Like Spotify: the lock screen shows and works the other device.
            let words = CarText.elsewhere(name: e.track?.name ?? title, artist: e.track?.artists ?? artist, device: e.device, width: width)
            var info: [String: Any] = [
                MPMediaItemPropertyTitle: words.title,
                MPMediaItemPropertyArtist: words.artist,
                MPNowPlayingInfoPropertyExternalContentIdentifier: e.uri,
                MPMediaItemPropertyPlaybackDuration: e.durationMs / 1000,
                MPNowPlayingInfoPropertyElapsedPlaybackTime: e.nowMs / 1000,
                MPNowPlayingInfoPropertyPlaybackRate: e.playing ? 1.0 : 0.0,
                MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
            ]
            if let artwork { info[MPMediaItemPropertyArtwork] = artwork }
            MPNowPlayingInfoCenter.default().nowPlayingInfo = info
            toldTitle = info[MPMediaItemPropertyTitle] as? String
            told = SystemClock(uri: e.uri, ms: e.nowMs, rate: e.playing ? 1 : 0, at: Date())
            center.nextTrackCommand.isEnabled = true
            // Its shuffle and repeat too: a button steps from the mode shown.
            showModes()
            return
        }
        let rate = systemRate
        told = SystemClock(uri: currentUri, ms: positionMs, rate: rate, at: Date())
        let words = CarText.fields(CarText.Song(name: title, speed: speedNote, reverb: reverb, artist: artist, album: albumName),
                                   line: playerLine.text, next: playerLine.next, later: playerLine.later, below: playerLine.below, width: width)
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: words.title,
            MPMediaItemPropertyArtist: words.artist,
            MPMediaItemPropertyAlbumTitle: words.album,
            // The same song, whatever line of it stands in the title: without
            // this each lyric can look like a new song to a watch.
            MPNowPlayingInfoPropertyExternalContentIdentifier: currentUri,
            MPMediaItemPropertyPlaybackDuration: durationMs / 1000,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: positionMs / 1000,
            MPNowPlayingInfoPropertyPlaybackRate: RemoteRules.told(rate),
            // The speed chosen is this song's normal one. Told 1, iOS takes
            // any other speed for winding forward, and buttons stop working.
            MPNowPlayingInfoPropertyDefaultPlaybackRate: RemoteRules.told(speed),
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
        ]
        if queue.indices.contains(index) {
            info[MPNowPlayingInfoPropertyPlaybackQueueIndex] = index
            info[MPNowPlayingInfoPropertyPlaybackQueueCount] = queue.count
        }
        if let artwork { info[MPMediaItemPropertyArtwork] = artwork }
        info.merge(LockCanvas.shared.info(for: uri)) { $1 }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        toldTitle = info[MPMediaItemPropertyTitle] as? String
        center.nextTrackCommand.isEnabled = canNext
        // Tell the lock screen and CarPlay which modes are on.
        showModes()
        // The car's speed button steps from the speed it is told; make sure
        // that speed is in its list, or it can't step from it.
        let rates = systemRates
        if center.changePlaybackRateCommand.supportedPlaybackRates != rates { center.changePlaybackRateCommand.supportedPlaybackRates = rates }
    }

    private var systemRates: [NSNumber] {
        RemoteRules.rates(current: speed, row: RemoteRules.row(presetList)).map { NSNumber(value: RemoteRules.told($0)) }
    }

    /// "0.85×", when the song isn't at its normal speed.
    private var speedNote: String? {
        guard abs(speed - 1) > 0.001 else { return nil }
        return String(format: "%.2f", speed).replacingOccurrences(of: #"0$"#, with: "", options: .regularExpression) + "×"
    }

    nonisolated static func describe(_ error: Error) -> String {
        if case EngineError.Failed(let message) = error { return message }
        return error.localizedDescription
    }

    /// An engine error in plain words for the screen: the common causes
    /// named simply, anything else as a short "something went wrong", and
    /// never an address or key.
    nonisolated static func plain(_ error: Error) -> String {
        let raw = describe(error)
        let text = raw.lowercased()
        if text.contains("not signed in") { return "sign in first." }
        if text.contains("timed out") || text.contains("timeout") { return "Spotify took too long to answer. Try again." }
        if text.contains("network") || text.contains("connection") || text.contains("offline") || text.contains("dns") {
            return "no connection to Spotify. Check your internet and try again."
        }
        if text.contains("invalid state") || text.contains("expected") || text.contains("protobuf") || text.contains("parse") {
            return "Spotify sent an answer the app didn't understand. Try again later."
        }
        if text.contains("401") || text.contains("permission") || text.contains("unauthor") {
            return "Spotify said no. Sign out and sign in again in Settings."
        }
        let short = Redact.text(raw)
        return short.count <= 60 ? short : "something went wrong. Try again."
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

extension UIImage {
    /// The colour that catches the eye, a yellow sun over purple hills, and
    /// the one there is most of, when there is one.
    var coverColours: (bright: UIColor, main: UIColor?, edge: UIColor?, paper: UIColor?, head: [UIColor], foot: [UIColor])? {
        guard let cg = cgImage else { return nil }
        let side = 32
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let context = CGContext(data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .medium
        context.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))
        return (BrightColour.of(pixels), BrightColour.main(pixels), BrightColour.edge(pixels, side: side), BrightColour.paper(pixels, side: side),
                BrightColour.row(0, pixels, side: side), BrightColour.row(side - 1, pixels, side: side))
    }
}

/// Picks the clearest colour out of small pictures.
enum BrightColour {
    /// `pixels`: red, green, blue and a fourth byte each.
    static func of(_ pixels: [UInt8]) -> UIColor {
        let kinds = 18
        var count = [CGFloat](repeating: 0, count: kinds), red = count, green = count, blue = count
        var all: CGFloat = 0, east: CGFloat = 0, north: CGFloat = 0
        for at in stride(from: 0, to: pixels.count - 3, by: 4) {
            let r = CGFloat(pixels[at]) / 255, g = CGFloat(pixels[at + 1]) / 255, b = CGFloat(pixels[at + 2]) / 255
            let most = max(r, g, b), spread = most - min(r, g, b)
            all += 1
            guard most > 0.35, spread / most > 0.13 else { continue }
            let hue = Self.hue(r, g, b, most, spread)
            east += cos(hue * 2 * .pi) * spread; north += sin(hue * 2 * .pi) * spread
            let kind = min(kinds - 1, Int(hue * CGFloat(kinds)))
            count[kind] += 1; red[kind] += r; green[kind] += g; blue[kind] += b
        }
        // The hue there is most of: another one stands out against it.
        let usual = atan2(north, east) / (2 * .pi)
        var best: UIColor?, score: CGFloat = 0
        for kind in 0..<kinds where count[kind] > all * 0.02 {
            let r = red[kind] / count[kind], g = green[kind] / count[kind], b = blue[kind] / count[kind]
            let away = abs((CGFloat(kind) + 0.5) / CGFloat(kinds) - usual).truncatingRemainder(dividingBy: 1)
            let light = 0.3 * r + 0.59 * g + 0.11 * b, clear = max(r, g, b) - min(r, g, b)
            let mark = (count[kind] / all).squareRoot() * clear * (0.4 + light) * (1 + 2 * min(away, 1 - away))
            if mark > score { score = mark; best = UIColor(red: r, green: g, blue: b, alpha: 1) }
        }
        // A black and white cover has a black and white button.
        return clearOnDark(best ?? UIColor(white: 0.92, alpha: 1))
    }

    /// The one plain dark colour all round its edge, if it has one: a page in
    /// exactly that colour and the cover are one surface, where a colour close
    /// to it looks like a mistake.
    static func edge(_ pixels: [UInt8], side: Int) -> UIColor? {
        // As dark as `CalmColours.plain` makes any other, for the small words on it.
        rim(pixels, side: side).flatMap { CalmColours.lightness($0) <= 0.07 ? $0 : nil }
    }

    /// The same of a cover on cream, white or another pale colour: the player's
    /// page is that paper then, with dark words on it.
    static func paper(_ pixels: [UInt8], side: Int) -> UIColor? {
        rim(pixels, side: side).flatMap { CalmColours.lightness($0) >= 0.55 ? $0 : nil }
    }

    private static func rim(_ pixels: [UInt8], side: Int) -> UIColor? {
        guard side > 2, pixels.count >= side * side * 4 else { return nil }
        var all: [[CGFloat]] = [[], [], []]
        for y in 0..<side {
            for x in 0..<side where x == 0 || y == 0 || x == side - 1 || y == side - 1 {
                for c in 0..<3 { all[c].append(CGFloat(pixels[(y * side + x) * 4 + c]) / 255) }
            }
        }
        let middle = all.map { $0.sorted()[$0.count / 2] }
        let same = all[0].indices.filter { at in (0..<3).allSatisfy { abs(all[$0][at] - middle[$0]) < 0.05 } }.count
        let colour = UIColor(red: middle[0], green: middle[1], blue: middle[2], alpha: 1)
        return same * 100 >= all[0].count * 94 ? colour : nil
    }

    /// The colours along one line across it: its top or its foot.
    static func row(_ y: Int, _ pixels: [UInt8], side: Int) -> [UIColor] {
        guard y >= 0, y < side, pixels.count >= side * side * 4 else { return [] }
        return (0..<side).map { x in
            let at = (y * side + x) * 4
            return UIColor(red: CGFloat(pixels[at]) / 255, green: CGFloat(pixels[at + 1]) / 255, blue: CGFloat(pixels[at + 2]) / 255, alpha: 1)
        }
    }

    /// Whether a cover can sink into a page there: cream into dark blue is a
    /// grey smear over the artwork, so only a line that's nearly the page's colour.
    static func sinks(_ row: [UIColor], into page: UIColor) -> Bool {
        func parts(_ colour: UIColor) -> [CGFloat] {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            colour.getRed(&r, green: &g, blue: &b, alpha: &a)
            return [r, g, b]
        }
        let to = parts(page)
        let near = row.filter { colour in
            let from = parts(colour)
            let r = from[0] - to[0], g = from[1] - to[1], b = from[2] - to[2]
            return r * r + g * g + b * b < 0.09
        }.count
        return !row.isEmpty && near * 10 >= row.count * 9
    }

    /// The hue on at least a quarter of it, its neighbours counted in. A pale
    /// cover's colours are fainter and smaller, and count from a tenth of it.
    /// Nil on one that is mostly grey, plain cream or black.
    static func main(_ pixels: [UInt8]) -> UIColor? {
        if let strong = most(pixels, faint: 0.22, share: 0.25) { return strong }
        let light = stride(from: 0, to: pixels.count - 3, by: 4).filter { max(pixels[$0], pixels[$0 + 1], pixels[$0 + 2]) > 150 }.count
        return light * 10 > pixels.count / 4 * 6 ? most(pixels, faint: 0.13, share: 0.1) : nil
    }

    private static func most(_ pixels: [UInt8], faint: CGFloat, share: CGFloat) -> UIColor? {
        let kinds = 18
        var count = [CGFloat](repeating: 0, count: kinds), red = count, green = count, blue = count
        for at in stride(from: 0, to: pixels.count - 3, by: 4) {
            let r = CGFloat(pixels[at]) / 255, g = CGFloat(pixels[at + 1]) / 255, b = CGFloat(pixels[at + 2]) / 255
            let most = max(r, g, b), spread = most - min(r, g, b)
            guard most > 0.14, spread / most > faint else { continue }
            let kind = min(kinds - 1, Int(hue(r, g, b, most, spread) * CGFloat(kinds)))
            count[kind] += 1; red[kind] += r; green[kind] += g; blue[kind] += b
        }
        func round(_ of: [CGFloat], _ at: Int) -> CGFloat { of[at] + of[(at + 1) % kinds] + of[(at + kinds - 1) % kinds] }
        guard let top = (0..<kinds).max(by: { round(count, $0) < round(count, $1) }) else { return nil }
        let n = round(count, top)
        guard n > CGFloat(pixels.count / 4) * share else { return nil }
        return UIColor(red: round(red, top) / n, green: round(green, top) / n, blue: round(blue, top) / n, alpha: 1)
    }

    private static func hue(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ most: CGFloat, _ spread: CGFloat) -> CGFloat {
        let six = most == r ? (g - b) / spread : most == g ? 2 + (b - r) / spread : 4 + (r - g) / spread
        return (six < 0 ? six + 6 : six) / 6
    }

    /// Light enough to carry a dark triangle and to be seen on a dark page.
    static func clearOnDark(_ colour: UIColor) -> UIColor {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        colour.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        b = max(b, 0.9)
        var out = UIColor(hue: h, saturation: s, brightness: b, alpha: 1)
        while CalmColours.lightness(out) < 0.32, s > 0.1 || b < 1 {
            s = max(0.1, s - 0.04); b = min(1, b + 0.02)
            out = UIColor(hue: h, saturation: s, brightness: b, alpha: 1)
        }
        return out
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
    @Published var ms: Double = 0 {
        didSet {
            at = Date()
            if Self.isStep(from: oldValue, to: ms) { movedAt = at }
        }
    }
    /// When the song last moved on by itself.
    private(set) var movedAt = Date.distantPast

    /// Moving on, not standing still (loading, buffering) or jumping (a seek,
    /// another song).
    static func isStep(from old: Double, to new: Double) -> Bool { new > old && new - old < 1500 }

    /// Whether the song is really moving: a few ticks without a step and it isn't.
    func moving(_ date: Date) -> Bool { date.timeIntervalSince(movedAt) < 0.4 }
    /// When `ms` was last set (the ticker sets it about eight times a second).
    private(set) var at = Date()

}

extension AppModel {
    /// The song playing, as a Track: the queue's entry when it matches,
    /// otherwise built from what is playing, so saving it always works.
    /// The song playing is one of the Liked Songs being played (not a song
    /// queued in between, nor another device's), so it's saved.
    var playsFromLiked: Bool {
        playingSource?.kind == .liked && !nowQueued && !mirroring
            && queue.indices.contains(index) && queue[index].uri == uri
    }

    /// Whether the song shown is in Liked Songs: the same answer for Now
    /// Playing and the mini player, in every theme.
    var nowLiked: Bool? {
        uri == Self.sampleUri ? true : uri.isEmpty ? nil : LikedCache.shared.isLiked(uri, fromLiked: playsFromLiked)
    }

    var nowTrack: Track? {
        guard !uri.isEmpty else { return nil }
        let track = listedNow
        // Never without its pages when they're known.
        if track.albumId == nil, let described, described.uri == uri { return described }
        return track
    }
    private var listedNow: Track {
        if mirroring, let track = elsewhere?.track, track.uri == uri { return track }
        if queue.indices.contains(index), queue[index].uri == uri { return queue[index] }
        if let match = queue.first(where: { $0.uri == uri }) { return match }
        return Track(uri: uri, name: title, artists: artist, album: albumName, durationMs: Int(durationMs), cover: coverUrl)
    }

    func goToAlbum(_ track: Track) {
        guard let id = track.albumId else { return }
        let by = track.artists.components(separatedBy: ", ").first ?? ""
        openItem = MusicItem(id: id, kind: .album, name: track.album, subtitle: by.isEmpty ? "Album" : "Album · \(by)", cover: track.cover,
                             artists: track.artistList.isEmpty ? nil : Array(track.artistList.prefix(1)))
    }

    /// Opens the song's artist, or asks which when it has several.
    func goToArtist(_ track: Track) {
        openArtist(track.artistList)
    }

    func openArtist(_ artists: [ArtistRef]) {
        if artists.count == 1 { openItem = artists[0].item }
        else if artists.count > 1 { artistChoice = artists }
    }
}

extension AppModel {
    func setEQ(_ gains: [Double]) {
        guard gains != eqGains else { return }
        let before = eqGains
        eqGains = gains
        audio.setEQ(gains, changedFrom: before)
        settle("eq") { UserDefaults.standard.set(gains, forKey: "eqGains") }
    }

    /// The song without the equalizer, for as long as a finger is held down. Nothing is changed or saved.
    func hearWithoutEQ(_ on: Bool) { audio.setEQ(on ? Array(repeating: 0, count: 10) : eqGains) }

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
        userQueued = 0; nowQueued = false
        expectsMore = false
        playingSource = nil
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
        let fresh = all[sourceCount...].filter { (playsExplicit || $0.explicit != true) && !aside.has($0) }
        sourceCount = all.count
        originalOrder += fresh
        if shuffle {
            // Mix the new songs in with every song still to come, not just at the end,
            // so a shuffled big playlist doesn't start with only its first page.
            // The very next song and your queued songs stay where they are.
            let keep = min(queue.count, index + 2 + userQueued)
            let rest = Array(queue[keep...]) + fresh
            queue = Array(queue[..<keep]) + Self.spreadByArtist(FreshShuffle.mixed(rest))
        } else {
            queue += fresh
        }
        preloadNext()
    }

    func finishLoading(source: MusicItem) {
        guard playingSource?.id == source.id, expectsMore else { return }
        expectsMore = false
        saveSession()
    }
}

extension AppModel {
    /// Lock screen, headphones and CarPlay's standard Now Playing screen.
    /// Hold Next / Previous: the next or previous speed preset in your order
    /// (speed and reverb together), stopping at the ends of the list.
    func stepPreset(forward: Bool) {
        let list = presets
        guard !list.isEmpty else {
            say("No speed presets yet. Tap the speed, then the plus.", icon: "speedometer")
            return
        }
        let target: SpeedPreset
        if let at = list.firstIndex(where: { abs($0.speed - speed) < 0.001 && $0.reverb == reverb }) {
            let next = forward ? at + 1 : at - 1
            // Round from the last to the first: it stopped there, and in a car
            // nothing says why. (With one preset there is nowhere to go.)
            target = list[(next + list.count) % list.count]
        } else {
            // Not on a preset: go to the nearest one faster (Next) or slower (Previous).
            let faster = list.filter { $0.speed > speed + 0.001 }.min { $0.speed < $1.speed }
            let slower = list.filter { $0.speed < speed - 0.001 }.max { $0.speed < $1.speed }
            let slowest = list.min { $0.speed < $1.speed }, fastest = list.max { $0.speed < $1.speed }
            guard let pick = forward ? faster ?? slowest : slower ?? fastest else { return }
            target = pick
        }
        apply(target)
        say("\(target.name) · \(String(format: "%g", target.speed))×", icon: "speedometer")
    }

    /// Ends a hold-to-change-speed.
    func stopHold() {
        holdTimer?.invalidate()
        holdTimer = nil
    }

    /// Tap keeps skipping; hold on next/previous (the seek commands) changes the speed.
    func setUpExtraRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        // Closing Control Center or the lock screen, or the app going to or coming
        // back from the background, ends a hold. (Skip and pause end it too.)
        for name in [UIApplication.didEnterBackgroundNotification, UIApplication.willEnterForegroundNotification,
                     UIApplication.didBecomeActiveNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.stopHold() }
            }
        }
        for name in [UIApplication.didEnterBackgroundNotification, UIApplication.didBecomeActiveNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.tellSystemAgain() }
            }
        }

        center.seekForwardCommand.isEnabled = true
        center.seekBackwardCommand.isEnabled = true
        // CarPlay shows a speed button when this is on.
        center.changePlaybackRateCommand.isEnabled = true
        center.changePlaybackRateCommand.supportedPlaybackRates = systemRates
        center.changeShuffleModeCommand.isEnabled = true
        center.changeRepeatModeCommand.isEnabled = true

        // No like command: on the iPhone it takes the place of the Previous
        // button on the lock screen. Liking stays in the app and the menus.
        // No Live Activity either (the owner's rule): it would push other apps'
        // timers out of the Dynamic Island.
    }
}

extension AppModel {
    /// The phone's network came back or changed (Wi-Fi to cellular, out of a
    /// tunnel): reconnect at once instead of waiting for the next retry.
    func watchNetwork() {
        network.pathUpdateHandler = { [weak self] path in
            let up = path.status == .satisfied
            Task { @MainActor in
                guard let self else { return }
                if !up {
                    if self.offlineSince == nil { DayLog.note("Offline") }
                    self.offlineSince = self.offlineSince ?? Date()
                    Task { @MainActor [weak self] in
                        try? await Task.sleep(for: .seconds(3))
                        guard let self else { return }
                        let still = self.offlineSince != nil
                        if self.offline != still { self.offline = still }
                    }
                } else {
                    if let since = self.offlineSince {
                        DayLog.note("Online again", "after \(Int(-since.timeIntervalSinceNow)) s")
                        self.signal.connectionMoved(now: Date())
                        self.engine?.networkChanged()
                    }
                    self.offlineSince = nil
                    if self.offline { self.offline = false }
                }
            }
            let saves = path.isConstrained, pays = path.isExpensive
            Task { @MainActor in
                guard let self else { return }
                let before = self.connectionName
                if pays != self.paysForData {
                    // Downloads under way move over at once; what stalls now
                    // is the move, not a weak signal.
                    self.signal.connectionMoved(now: Date())
                    self.engine?.networkChanged()
                }
                self.savesData = saves; self.paysForData = pays
                if self.connectionName != before { DayLog.note("Connection", self.connectionName) }
                if self.settled.heard(pays: pays, saves: saves, now: Date()) { self.applyQuality() }
            }
            guard up else { return }
            Task { @MainActor in self?.reconnectIfDown(); TrackLoads.shared.retryFailed() }
        }
        network.start(queue: DispatchQueue(label: "network"))
        NotificationCenter.default.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reconnectIfDown() }
        }
        NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { CoverCache.empty() }
        }
    }

    /// Music that should be playing but has gone quiet: the sound stopped
    /// moving for 8 seconds (a stalled download, the audio output stopped by
    /// iOS), or a song has been loading for 20. Pick it up where it was.
    func watchForStalls() {
        let now = Date()
        if settled.settle(now: now) { signal.connectionChanged(); applyQuality() }
        // A signal that has been good for a while gets the full quality back.
        if signal.recovered(now: now) { applyQuality() }
        noteGaps(now)
        syncConnect(now)
        let frames = engine?.playedFrames() ?? 0
        if frames != lastFrames {
            lastFrames = frames
            lastProgress = now
            lastSound = now
            if let at = soughtAt, now.timeIntervalSince(at) > 0.1 {
                soughtAt = nil
                Waits.shared.note(.seek, now.timeIntervalSince(at), connectionName)
            }
            audio.keepSound()
        }
        restSound(now)
        if reconnecting, now.timeIntervalSince(reconnectingSince) > 45 {
            // The engine gives up after 30 s; its answer never came.
            reconnecting = false
            scheduleReconnect()
        }
        let slowFor = loading && !userPaused ? now.timeIntervalSince(loadingSince ?? now) : 0
        let note = LoadRule.note(slowFor: slowFor, offline: offlineSince != nil, connecting: reconnecting || retryTask != nil,
                                 waitingForKey: slowFor > LoadRule.quiet && engine?.waitingForKey() == true)
        if note != loadNote { loadNote = note; if let note { DayLog.note("Waiting for a song", note) } }
        let verdict = StallWatch.verdict(now: now, userPaused: userPaused, playing: playing, loading: loading,
                                         lastProgress: lastProgress, loadingSince: loadingSince,
                                         lastRescue: lastRescue, busy: reconnecting || retryTask != nil,
                                         limit: LoadRule.limit(tries: loadRescueUri == currentUri ? loadRescues : 0, movedAt: signal.movedAt, now: now))
        switch verdict {
        case .fine:
            return
        case .silent:
            break
        case .stuckLoading:
            if loadRescueUri != currentUri { loadRescueUri = currentUri; loadRescues = 0 }
            switch LoadRule.next(slowFor: slowFor, tries: loadRescues, givenUp: loadsGivenUp, waitingForKey: engine?.waitingForKey() == true) {
            case .wait: return
            case .reconnect:
                loadRescues += 1
                rescue(afresh: true)
            case .skip:
                loadRescues = 0
                loadsGivenUp += 1
                loadingSince = nil
                loading = false
                DayLog.note("Song skipped", "wouldn't load")
                say("That song wouldn't load", icon: "exclamationmark.circle")
                if canNext { next() } else { stopLoading() }
            case .stop:
                stopLoading()
                DayLog.note("Gave up loading songs")
                Task {
                    let full = await Task.detached { Storage.free.map { $0 < 50_000_000 } ?? false }.value
                    say(full ? "This \(ThisDevice.word) is full. Free up some space, then tap play." : "Spotify isn't sending songs right now. Tap play to try again.",
                        icon: "exclamationmark.circle")
                }
            }
            return
        }
        rescue()
    }

    /// The sound output follows the music: no echo left ringing by itself,
    /// and off when nothing plays. While it's on, iOS shows the song as
    /// playing on the lock screen, whatever the app says.
    private func restSound(_ now: Date) {
        let quiet = now.timeIntervalSince(lastSound)
        if playing, !loading, pendingPlay != nil, quiet > 0.5 {
            // Signing in again took longer than the sound already here.
            pendingPlay = (currentUri, heardNow())
            loading = true
            loadingSince = now
            updateLockScreen()
        }
        let wanted = playing || loading || pendingPlay != nil
        if wanted { stoppedSince = nil } else if stoppedSince == nil { stoppedSince = now }
        switch SoundRest.step(running: audio.isRunning, echoDropped: echoDropped, quietFor: quiet,
                              stoppedFor: stoppedSince.map { now.timeIntervalSince($0) }) {
        case .leave: if quiet < 0.25 { echoDropped = false }
        case .dropEcho: echoDropped = true; audio.dropEcho(over: 0.4, unlessSound: true)
        case .turnOff: audio.pause(); updateLockScreen()
        }
    }

    /// Counts gaps the engine heard and names the likely cause, for Settings.
    private func noteGaps(_ now: Date) {
        guard let gaps = engine?.gaps(), gaps != gapsSeen else { return }
        let new = gaps > gapsSeen ? gaps - gapsSeen : 1
        gapsSeen = gaps
        let cause = GapCause.name(now: now, outputChanged: audio.lastOutputChange, offlineSince: offlineSince,
                                  reconnecting: reconnecting, movedAt: signal.movedAt)
        // The gap first, then what it leads to: the log read the other way
        // round, as if the lower quality had made the gap.
        // For the log: how long, where in the song, and whether it followed a drop.
        var about = [String(format: "%.1f s silent", Double(engine?.lastGapMs() ?? 0) / 1000), "\(Int(heardNow() / 1000)) s into the song"]
        if let droppedAt, now.timeIntervalSince(droppedAt) < 60 { about.append("\(Int(now.timeIntervalSince(droppedAt))) s after Spotify's connection dropped") }
        log(gap: "\(new == 1 ? "Gap" : "\(new) gaps"): \(cause)", at: now, about: about.joined(separator: ", "))
        if cause == GapCause.tooSlow { signal.ranDry(now: now); applyQuality() }
    }

    private func log(gap text: String, at now: Date, about: String = "") {
        DayLog.note("Sound", "\(text) (\(connectionName))\(about.isEmpty ? "" : ", " + about)")
        gapLog.insert("\(now.formatted(date: .omitted, time: .shortened)) · \(text)", at: 0)
        if gapLog.count > 8 { gapLog.removeLast(gapLog.count - 8) }
    }

    /// Nothing more is tried by itself; play loads the song again.
    private func stopLoading() {
        loadRescues = 0
        loadsGivenUp = 0
        loadingSince = nil
        loading = false
        playing = false
        tapAt = nil
        needsLoad = true
        positionMs = heardNow()
        engine?.pause()
        updateLockScreen()
    }

    /// `afresh`: over a new connection, for a song that won't load on this one.
    private func rescue(afresh: Bool = false) {
        let link = currentUri
        guard !link.isEmpty else { return }
        log(gap: loading ? "Picked up: the song wouldn't load" : "Picked up: no sound for 8 s", at: Date())
        lastRescue = Date()
        lastProgress = Date()
        rescues += 1
        let at = heardNow()
        if afresh || engine?.isConnected() == false {
            pendingPlay = (link, at)
            loadingSince = loading ? Date() : nil
            status = "Reconnecting…"
            reconnect()
        } else {
            status = "Picking up where it stopped…"
            startEngine(link: link, from: at)
        }
    }
}

/// The current audio output, when it isn't the built-in speaker or receiver.
struct OutputDevice: Equatable {
    var name: String
    var icon: String

    static func looksLikeSpeaker(_ lower: String) -> Bool {
        ["speaker", "jbl", "boom", "soundlink", "homepod", "sonos", "soundcore", "flip", "charge", "soundbar"].contains { lower.contains($0) }
    }

    /// The icon for a Bluetooth device by its name, for tests.
    static func bluetoothIcon(_ name: String) -> String {
        let lower = name.lowercased()
        return lower.contains("airpods max") ? "airpodsmax"
            : lower.contains("airpods pro") ? "airpodspro"
            : lower.contains("airpods") ? "airpods"
            : lower.contains("beats") ? "beats.headphones"
            : looksLikeSpeaker(lower) ? "hifispeaker.fill"
            : "headphones"
    }

    static func current() -> OutputDevice? {
        if Demo.on { return OutputDevice(name: "Demo AirPods Pro", icon: "airpodspro") }
        guard let port = AVAudioSession.sharedInstance().currentRoute.outputs.first else { return nil }
        let name = port.portName
        let lower = name.lowercased()
        switch port.portType {
        case .builtInSpeaker, .builtInReceiver:
            return nil
        case .carAudio:
            return OutputDevice(name: name, icon: "car.fill")
        case .airPlay:
            return OutputDevice(name: name, icon: "airplayaudio")
        case .HDMI:
            return OutputDevice(name: name, icon: "tv")
        case .headphones, .usbAudio, .lineOut:
            return OutputDevice(name: name, icon: "headphones")
        default:
            let icon = lower.contains("airpods max") ? "airpodsmax"
                : lower.contains("airpods pro") ? "airpodspro"
                : lower.contains("airpods") ? "airpods"
                : lower.contains("beats") ? "beats.headphones"
                : (lower.contains("car") || lower.contains("sync") || lower.contains("uconnect")) ? "car.fill"
                : Self.looksLikeSpeaker(lower) ? "hifispeaker.fill"
                // Most Bluetooth audio is headphones (Sony WH-1000XM5, Bose,
                // Jabra, Galaxy Buds…): headphones unless it's named a speaker.
                : "headphones"
            return OutputDevice(name: name, icon: icon)
        }
    }
}

/// When music that should be playing has gone quiet. Kept apart so it can be
/// tested: a pause by the user is never a stall.
/// How lock screen, Control Center and CarPlay buttons map onto the app's
/// own state, so both always agree.
enum RemoteRules {
    /// Shuffle after a system request. CarPlay cycles its own kinds (songs,
    /// albums, off): any request that differs from what we report while on is
    /// that cycle moving on, so it turns shuffle off. No kind given: toggle.
    /// The app's repeat (0 off, 1 all, 2 one) as the system names it.
    static func repeatType(_ mode: Int) -> MPRepeatType {
        mode == 1 ? .all : (mode == 2 ? .one : .off)
    }

    static func shuffle(requested: MPShuffleType?, isOn: Bool) -> Bool {
        guard let requested else { return !isOn }
        if requested == .off { return false }
        if !isOn { return true }
        // On, reported as .items: asking for .items again changes nothing;
        // asking for another kind is the car's cycle, which means off.
        return requested == .items
    }

    /// Repeat after a system request: 0 off, 1 all, 2 one. No kind given: cycle.
    static func repeatMode(requested: MPRepeatType?, current: Int) -> Int {
        guard let requested else { return (current + 1) % 3 }
        switch requested {
        case .all: return 1
        case .one: return 2
        default: return 0
        }
    }

    /// What the car's speed button steps through: the row of the speed bubble,
    /// so your presets and nothing else. With only one speed in it there would be
    /// nowhere to go: normal speed too, or the ones everybody starts with.
    static func row(_ presets: [SpeedPreset]) -> [Spot] {
        let mine = SpeedChoice.row(presets)
        guard let first = mine.first?.speed else { return SpeedChoice.row(SpeedChoice.starters) }
        if mine.contains(where: { !SpeedChoice.same($0.speed, first) }) { return mine }
        var more: [SpeedPreset] = SpeedChoice.starters
        if !SpeedChoice.same(first, 1) { more = more.filter { SpeedChoice.same($0.speed, 1) } }
        let own: [SpeedPreset] = mine.map { $0.preset }
        return SpeedChoice.row(own + more)
    }

    /// Their speeds as the car is told them, and always the one playing now:
    /// it can't step from a speed it doesn't know.
    static func rates(current: Double, row: [Spot]) -> [Double] {
        var all: [Double] = row.map { $0.speed }
        all.append(current)
        var rates: [Double] = []
        for speed in all {
            let rounded: Double = (speed * 100).rounded() / 100
            if rounded >= 0.25, rounded <= 2, !rates.contains(rounded) { rates.append(rounded) }
        }
        return rates.sorted()
    }

    /// A speed as iOS is told it: iOS keeps it in less detail and gives back
    /// 0.8500000238 for 0.85, which then isn't in the car's list.
    static func told(_ rate: Double) -> Double { Double(Float(rate)) }

    /// The sound to play after the car asks for the speed `requested`. The next
    /// speed up, or the one already playing (`again`: it missed the last change),
    /// is a press of its button: the next preset, with its reverb. The car knows
    /// only speeds, so 1× and 1× + reverb are one to it, and two to you.
    static func pick(requested: Double, again: Bool = false, speed: Double, reverb: Bool, row: [Spot]) -> (speed: Double, reverb: Bool) {
        let wanted: Double = (requested * 100).rounded() / 100
        func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 0.005 }
        let rates: [Double] = Self.rates(current: speed, row: row)
        let on: Spot? = SpeedChoice.picked(row, speed: speed, reverb: reverb)
        let faster: Double? = rates.first { $0 > speed + 0.005 }
        let up: Double = faster ?? rates.first ?? 1
        var spot: Spot? = row.first { near($0.speed, wanted) }
        if again || near(wanted, speed) || near(wanted, up) {
            if let on, let at = row.firstIndex(of: on) {
                spot = row[(at + 1) % row.count]
            } else {
                let next: Spot? = row.first { $0.speed > speed + 0.005 }
                spot = next ?? row.first
            }
        }
        // Reverb you turned on yourself stays; a preset's goes with it.
        guard let spot else { return (wanted, reverb) }
        return (spot.speed, spot.reverb || (reverb && on?.reverb != true))
    }
}

/// A button outside the app, as the system names it.
enum OutsideButton {
    case play, pause, playPause, next, previous
    case move(ms: Double)
    /// Next or Previous held down, and let go.
    case hold(next: Bool, down: Bool)
    case speed(Double)
    case shuffle(MPShuffleType?)
    case repeats(MPRepeatType?)
}

/// The car's speed button: every press changes the speed, also from a car that
/// goes on asking for the same one because it missed the last change.
struct RateButton {
    private var asked = 0.0, gave = 0.0

    mutating func press(requested: Double, speed: Double, reverb: Bool, row: [Spot]) -> (speed: Double, reverb: Bool) {
        let again = abs(requested - asked) < 0.005 && abs(gave - speed) < 0.005
        let next = RemoteRules.pick(requested: requested, again: again, speed: speed, reverb: reverb, row: row)
        asked = requested; gave = next.speed
        return next
    }
}

/// What Apple's player was told, and so what it shows by now.
struct SystemClock: Equatable {
    var uri = ""
    var ms: Double = 0
    var rate: Double = 0
    var at = Date.distantPast

    func shown(_ now: Date) -> Double { rate == 0 ? ms : ms + now.timeIntervalSince(at) * 1000 * rate }

    /// More than a second out, or the wrong song or speed.
    func isOff(uri: String, ms: Double, rate: Double, now: Date) -> Bool {
        uri != self.uri || abs(rate - self.rate) > 0.001 || abs(shown(now) - ms) > 1000
    }
}

/// When the sound output has nothing left to do.
enum SoundRest {
    enum Step: Equatable { case leave, dropEcho, turnOff }

    /// `quietFor`: since iOS last got sound. `stoppedFor`: since nothing was
    /// playing or on its way (nil while something is).
    static func step(running: Bool, echoDropped: Bool, quietFor: TimeInterval, stoppedFor: TimeInterval?) -> Step {
        guard running else { return .leave }
        if let stoppedFor, stoppedFor > 1.2 { return .turnOff }
        return quietFor > 0.25 && !echoDropped ? .dropEcho : .leave
    }

    /// Play on a song that ended starts it over.
    static func start(atMs: Double, durationMs: Double) -> Double { durationMs > 0 && atMs > durationMs - 1000 ? 0 : atMs }
}

/// Lets each song's end move to the next song once. Reset when a song plays.
struct EndGuard {
    private var movedOnFrom: String?

    /// True the first time `uri` ends; false for repeats until a song plays again.
    mutating func shouldMoveOn(after uri: String) -> Bool {
        guard movedOnFrom != uri else { return false }
        movedOnFrom = uri
        return true
    }

    /// "Ended" well before the song's end: its sound ran out, not the song.
    static func cutShort(heardMs: Double, durationMs: Double) -> Bool { durationMs > 0 && durationMs - heardMs > 5000 }

    /// The player has read `uri` to its end, though the last of it may still be heard.
    func over(_ uri: String) -> Bool { !uri.isEmpty && movedOnFrom == uri }

    /// A song started playing (the next one, or the same one on repeat).
    mutating func started() { movedOnFrom = nil }
}

/// A pause told after play was pressed again.
enum LatePause {
    static func ignore(userPaused: Bool, playAskedAt: Date, now: Date) -> Bool {
        !userPaused && now.timeIntervalSince(playAskedAt) < 2
    }
}

/// A pause nobody asked for.
enum OwnPause {
    /// Undone, but not over and over: a second one soon after stays.
    static func playsOn(userPaused: Bool, playing: Bool, lastTime: Date, now: Date) -> Bool {
        !userPaused && playing && now.timeIntervalSince(lastTime) > 10
    }
}

/// One press of a button counts once, however many commands come of it.
struct OnePress {
    static let window: TimeInterval = 0.8
    private var last = Date.distantPast

    mutating func counts(now: Date) -> Bool {
        guard now.timeIntervalSince(last) > Self.window else { return false }
        last = now
        return true
    }
}

/// Why the sound ran dry for a moment, in plain words.
enum GapCause {
    static let tooSlow = "the song downloaded too slowly"
    static func name(now: Date, outputChanged: Date?, offlineSince: Date?, reconnecting: Bool, movedAt: Date? = nil) -> String {
        if let changed = outputChanged, now.timeIntervalSince(changed) < 5 { return "headphones or audio output changed" }
        if offlineSince != nil || reconnecting { return "lost the connection" }
        if let movedAt, now.timeIntervalSince(movedAt) < SignalNote.moving { return "the phone changed between Wi-Fi and cellular" }
        return tooSlow
    }
}

/// A song that takes long to load: what to say, and what to try.
enum LoadRule {
    /// No word about the first seconds of loading.
    static let quiet: TimeInterval = 5
    /// Most songs start in a second or two; this long means it's stuck.
    static let limit: TimeInterval = 12
    /// Soon after the phone changed between Wi-Fi and cellular it's most likely
    /// asking over a connection that is gone (driving off: 16 and 43 seconds):
    /// the first try comes sooner. Only the first, or a slow signal never gets
    /// its song.
    static func limit(tries: Int, movedAt: Date?, now: Date) -> TimeInterval {
        guard tries == 0, let movedAt, now.timeIntervalSince(movedAt) < 300 else { return limit }
        return limit / 2
    }
    enum Step: Equatable { case wait, reconnect, skip, stop }

    /// `waitingForKey`: Spotify refused the song's key and it's being asked
    /// for again for up to a minute (it lasts 28 to 40 s); starting over wouldn't help.
    static func next(slowFor: TimeInterval, tries: Int, givenUp: Int, waitingForKey: Bool) -> Step {
        if waitingForKey, slowFor < 65 { return .wait }
        if tries < 2 { return .reconnect }
        return givenUp == 0 ? .skip : .stop
    }

    static func note(slowFor: TimeInterval, offline: Bool, connecting: Bool, waitingForKey: Bool) -> String? {
        guard slowFor > quiet else { return nil }
        if offline { return "No internet. It'll play when you're back online." }
        if connecting { return "Reconnecting to Spotify…" }
        if waitingForKey { return "Spotify is holding this song back. Trying again…" }
        return "Still loading from Spotify…"
    }
}

enum StallWatch {
    enum Verdict: Equatable { case fine, silent, stuckLoading }

    static func verdict(now: Date, userPaused: Bool, playing: Bool, loading: Bool, lastProgress: Date,
                        loadingSince: Date?, lastRescue: Date, busy: Bool, limit: TimeInterval = LoadRule.limit) -> Verdict {
        if userPaused || busy { return .fine }
        if playing, !loading {
            if now.timeIntervalSince(lastRescue) <= 20 { return .fine }
            return now.timeIntervalSince(lastProgress) > 8 ? .silent : .fine
        }
        if let since = loadingSince, now.timeIntervalSince(since) > limit { return .stuckLoading }
        return .fine
    }
}

/// Whether a phone or FaceTime call is going on, and a call back when the last one ends.
final class CallWatch: NSObject, CXCallObserverDelegate {
    private let observer = CXCallObserver()
    var onAllEnded: (@MainActor () -> Void)?

    override init() {
        super.init()
        observer.setDelegate(self, queue: .main)
    }

    var active: Bool { observer.calls.contains { !$0.hasEnded } }

    func callObserver(_ callObserver: CXCallObserver, callChanged call: CXCall) {
        guard !active else { return }
        MainActor.assumeIsolated { onAllEnded?() }
    }
}

/// What to do when iOS says an interruption (call, Siri, alarm) has ended.
enum InterruptionRule {
    enum Action: Equatable { case stayPaused, waitForCallToEnd, resume }

    static func afterEnd(wasPlaying: Bool, iosSaysResume: Bool, callGoingOn: Bool) -> Action {
        guard wasPlaying, iosSaysResume else { return .stayPaused }
        return callGoingOn ? .waitForCallToEnd : .resume
    }
}


/// Another Spotify device's playback, shown live while Spotifast isn't playing.
struct Elsewhere: Equatable {
    var device: String
    var uri: String
    var positionMs: Double
    var durationMs: Double
    var playing: Bool
    /// When Spotify said where it was.
    var at: Date
    var track: Track?
    var shuffle = false
    /// 0 off, 1 the playlist, 2 this song.
    var repeatMode = 0
    /// The device's volume, 0–100, when Spotify says.
    var volume: Int?

    /// Where it is now: it keeps moving while it plays.
    func positionMs(at now: Date) -> Double {
        let moved = playing ? now.timeIntervalSince(at) * 1000 : 0
        return min(durationMs > 0 ? durationMs : .infinity, positionMs + moved)
    }

    var nowMs: Double { positionMs(at: Date()) }
}
