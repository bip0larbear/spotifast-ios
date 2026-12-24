import ActivityKit
import UIKit

/// The line being sung on the Lock Screen and in the Dynamic Island, for
/// those who switch it on. Off by default: the Island has room for little,
/// and a timer there matters more to most people.
@MainActor
final class LyricsActivity {
    static let shared = LyricsActivity()
    nonisolated static let key = "lyricsActivity"
    /// Paused this long, it goes away by itself.
    nonisolated static let idle: TimeInterval = 600
    /// Without news for this long the line is taken for an old one.
    nonisolated static let stale: TimeInterval = 90

    private var on = UserDefaults.standard.bool(forKey: LyricsActivity.key)
    private var activity: Activity<LyricsAttributes>?
    private var shown: LyricsAttributes.ContentState?
    private var sentAt = Date.distantPast
    private var pausedAt: Date?
    private var lookup = Lookup()
    /// Sent one at a time, only the newest waiting: two on their way at once
    /// could arrive the wrong way round, and the older line stayed.
    private var waiting: ActivityContent<LyricsAttributes.ContentState>?
    private var sending = false
    /// iOS takes about this long to draw an update; a line sent when it's sung
    /// is late.
    nonisolated static let lead: TimeInterval = 0.5

    /// Only in the app file that comes with widgets, which draw it.
    static let built: Bool = {
        guard let folder = Bundle.main.builtInPlugInsURL,
              let inside = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return false }
        return inside.contains { $0.hasSuffix(".appex") && $0.contains("Widgets") }
    }()

    /// Ones left from before the app was closed.
    func start() {
        guard Self.built else { return }
        for old in Activity<LyricsAttributes>.activities { Task { await old.end(nil, dismissalPolicy: .immediate) } }
    }

    func set(_ value: Bool) {
        on = value
        UserDefaults.standard.set(value, forKey: Self.key)
        if !value { end() }
    }

    /// From the player's ticker, some eight times a second: does nothing
    /// unless switched on, and sends only what changed.
    /// `ms` is where the song is heard to be now.
    func tick(_ model: AppModel, at ms: Double, now: Date = Date()) {
        guard on, Self.built else { return }
        guard model.hasTrack else { end(); return }
        let lyrics = LyricsStore.shared
        let known = lyrics.isFor(model.uri)
        if lookup.asks(for: model.uri, known: known, now: now) { Task { await lyrics.load(model: model) } }
        let playing = model.playing || (model.mirroring && model.elsewhere?.playing == true)
        pausedAt = playing ? nil : pausedAt ?? now
        if let pausedAt, now.timeIntervalSince(pausedAt) > Self.idle { end(); return }

        let state = Self.state(title: model.title, artist: model.artist, lines: known && lyrics.synced ? lyrics.lines : [],
                               at: known && lyrics.synced ? lyrics.current(at: Self.aim(ms, speed: model.speed, playing: playing)) : nil, playing: playing)
        // What iOS says it shows; it can leave an update out.
        let lost = !sending && activity != nil && activity?.content.state != shown
        guard Self.sends(state, after: shown, sentAt: sentAt, lost: lost, now: now) else { return }
        let content = ActivityContent(state: state, staleDate: now.addingTimeInterval(Self.stale))
        if let activity, activity.activityState == .active || activity.activityState == .stale {
            waiting = content
            deliver(to: activity)
        } else {
            // iOS lets an app start one only while it is open.
            guard playing, UIApplication.shared.applicationState == .active,
                  let new = try? Activity.request(attributes: LyricsAttributes(), content: content) else { return }
            activity = new
        }
        shown = state
        sentAt = now
    }

    private func deliver(to activity: Activity<LyricsAttributes>) {
        guard !sending else { return }
        sending = true
        Task {
            while let next = waiting { waiting = nil; await activity.update(next) }
            sending = false
        }
    }

    private func end() {
        guard let old = activity else { return }
        activity = nil; shown = nil; pausedAt = nil; waiting = nil; lookup = Lookup()
        Task { await old.end(nil, dismissalPolicy: .immediate) }
    }

    nonisolated static func state(title: String, artist: String, lines: [LyricLine], at line: Int?, playing: Bool) -> LyricsAttributes.ContentState {
        // iOS refuses more than 4 KB; a line is far shorter, a title rarely isn't.
        func short(_ text: String) -> String { String(text.prefix(200)) }
        let next = line.map { $0 + 1 } ?? 0
        return .init(title: short(title), artist: short(artist),
                     line: line.flatMap { lines.indices.contains($0) ? short(lines[$0].text) : nil } ?? "",
                     next: lines.indices.contains(next) ? short(lines[next].text) : "", playing: playing)
    }

    /// The spot whose line is sent: where the song will be once it's drawn.
    nonisolated static func aim(_ ms: Double, speed: Double, playing: Bool) -> Double { playing ? ms + lead * 1000 * speed : ms }

    /// Asks for a song's words, and again a few times when none came: a lookup
    /// that failed while the phone was locked left the song without any.
    struct Lookup {
        private var uri = ""
        private var tries = 0
        private var askedAt = Date.distantPast

        mutating func asks(for song: String, known: Bool, now: Date) -> Bool {
            if song != uri { uri = song; tries = 0; askedAt = .distantPast }
            guard !known, tries < 4, now.timeIntervalSince(askedAt) > 20 else { return false }
            tries += 1; askedAt = now
            return true
        }
    }

    /// What changed, at most twice a second; what iOS left out, again; or,
    /// while playing, a sign of life before the line would be taken for an old one.
    nonisolated static func sends(_ state: LyricsAttributes.ContentState, after shown: LyricsAttributes.ContentState?, sentAt: Date, lost: Bool = false, now: Date) -> Bool {
        let since = now.timeIntervalSince(sentAt)
        if state != shown { return since >= 0.5 }
        if lost, since > 3 { return true }
        return state.playing && since > stale * 0.66
    }
}
