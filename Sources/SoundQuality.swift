import SwiftUI

/// How much sound Spotify sends: the sizes it keeps every song in.
enum SoundQuality: String, CaseIterable, Identifiable {
    case automatic, veryHigh = "320", high = "160", normal = "96"
    var id: String { rawValue }

    var name: String {
        switch self {
        case .automatic: "Automatic"
        case .veryHigh: "Very high (320 kbps)"
        case .high: "High (160 kbps)"
        case .normal: "Normal (96 kbps)"
        }
    }

    static let levelKey = "levelSongs"
    /// Loud songs brought down to the others: on, as in Spotify, until switched off.
    static var levels: Bool { UserDefaults.standard.object(forKey: levelKey) == nil || UserDefaults.standard.bool(forKey: levelKey) }

    static let wifiKey = "qualityWifi", cellularKey = "qualityCellular"
    /// The best on both, until someone picks otherwise.
    static let usual = SoundQuality.veryHigh

    static func saved(_ key: String, in store: UserDefaults = .standard) -> SoundQuality {
        store.string(forKey: key).flatMap(SoundQuality.init) ?? usual
    }

    /// What to ask Spotify for. Automatic is the best too, but half the data
    /// where the signal is weak or Low Data Mode is on, so music starts and
    /// keeps going.
    func kbps(weak: Bool, savesData: Bool) -> UInt32 {
        switch self {
        case .automatic: weak || savesData ? 160 : 320
        case .veryHigh: 320
        case .high: 160
        case .normal: 96
        }
    }
}

/// Whether this connection keeps up with the music. One slow start or gap can
/// be anything; two within ten minutes say no. Forgotten after five good
/// minutes, or when the connection changes.
struct SignalNote {
    private(set) var weakSince: Date?
    private var firstSign: Date?
    /// When the phone last went from Wi-Fi to cellular or back, or online.
    private(set) var movedAt: Date?
    static let slowStart = 5.0, lasts = 300.0, together = 600.0
    /// How long after a move a hold-up is put down to the move.
    static let moving = 30.0

    mutating func started(after seconds: TimeInterval, now: Date = Date()) { if seconds > Self.slowStart { sign(now) } }
    mutating func ranDry(now: Date = Date()) { sign(now) }
    mutating func connectionMoved(now: Date = Date()) { movedAt = now }
    mutating func connectionChanged() { weakSince = nil; firstSign = nil }
    func isWeak(now: Date = Date()) -> Bool { weakSince.map { now.timeIntervalSince($0) < Self.lasts } ?? false }

    /// Told once, when a weak signal has been good for long enough.
    mutating func recovered(now: Date) -> Bool {
        guard weakSince != nil, !isWeak(now: now) else { return false }
        connectionChanged()
        return true
    }

    private mutating func sign(_ now: Date) {
        if let movedAt, now.timeIntervalSince(movedAt) < Self.moving { return }
        if isWeak(now: now) { weakSince = now; return }
        if let first = firstSign, now.timeIntervalSince(first) < Self.together { weakSince = now } else { firstSign = now }
    }
}

/// The connection the quality goes by. A phone at the edge of its Wi-Fi goes
/// back and forth every few seconds; only one that lasts changes the sound.
struct SettledConnection {
    private(set) var pays = false, saves = false
    private var known = false
    private var next: (pays: Bool, saves: Bool, since: Date)?
    static let lasts: TimeInterval = 10

    /// Whether it counts at once: the first one, at launch.
    mutating func heard(pays: Bool, saves: Bool, now: Date) -> Bool {
        if !known { known = true; self.pays = pays; self.saves = saves; return true }
        if pays == self.pays, saves == self.saves { next = nil; return false }
        if let next, next.pays == pays, next.saves == saves { return false }
        next = (pays, saves, now)
        return false
    }

    /// Whether a new connection has now lasted.
    mutating func settle(now: Date) -> Bool {
        guard let next, now.timeIntervalSince(next.since) >= Self.lasts else { return false }
        pays = next.pays; saves = next.saves; self.next = nil
        return true
    }
}

struct SoundQualitySection: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage(SoundQuality.wifiKey) private var wifi = SoundQuality.usual
    @AppStorage(SoundQuality.cellularKey) private var cellular = SoundQuality.usual
    @AppStorage(SoundQuality.levelKey) private var levels = true
    @AppStorage(Crossfade.key) private var crossfade = 0

    var body: some View {
        Section {
            picker("On Wi-Fi", $wifi, id: "qualityWifi")
            picker("On cellular", $cellular, id: "qualityCellular")
        } header: {
            Text("Sound quality")
        } footer: {
            Text("Very high uses about 2.4 MB a minute, High half of that. Automatic is Very high, and High while the signal is weak or Low Data Mode is on. A change is heard within a song or two; songs already kept on this device play at the quality they have, or better.")
        }
        Section {
            Toggle("Same volume for every song", isOn: $levels)
                .accessibilityIdentifier("levelSongs")
        } footer: {
            Text("Brings loud songs down to the level of the others. A change is heard from the next song.")
        }
        Section {
            Picker("Crossfade", selection: $crossfade) {
                ForEach(Crossfade.choices, id: \.self) { Text(Crossfade.name($0)).tag($0) }
            }
            .accessibilityIdentifier("crossfade")
        } footer: {
            Text("The next song starts over the end of the last. Songs in a row from one album still play straight through.")
        }
        .onChange(of: levels) { _, _ in model.applyQuality() }
        .onChange(of: wifi) { _, _ in model.applyQuality() }
        .onChange(of: cellular) { _, _ in model.applyQuality() }
    }

    private func picker(_ title: String, _ choice: Binding<SoundQuality>, id: String) -> some View {
        Picker(title, selection: choice) { ForEach(SoundQuality.allCases) { Text($0.name).tag($0) } }
            .pickerStyle(.menu)
            .accessibilityIdentifier(id)
    }
}

/// The next song starting over the end of the last. Off until picked, as in
/// Spotify; the player side is `fade_over` in core/src/audio.rs.
enum Crossfade {
    static let key = "crossfadeSeconds"
    /// The player keeps ten seconds ready, so no longer than this.
    static let choices = [0, 2, 4, 6, 8]
    static var saved: Int { min(choices.last ?? 0, max(0, UserDefaults.standard.integer(forKey: key))) }
    static func name(_ seconds: Int) -> String { seconds == 0 ? "Off" : "\(seconds) seconds" }

    /// Not between songs in a row from one album: live albums and mixes run on by themselves.
    static func fits(_ song: Track, then next: Track, shuffled: Bool) -> Bool {
        guard !shuffled, let album = song.albumId, !album.isEmpty else { return true }
        return next.albumId != album
    }

    /// Milliseconds of the song itself: faster songs use up more in the same
    /// time. Never more than a quarter of a short one.
    static func ms(seconds: Int, speed: Double, songMs: Double) -> Double {
        let wanted = Double(seconds) * 1000 * max(0.25, speed)
        return min(wanted, 9500, songMs > 0 ? songMs / 4 : wanted)
    }
}
