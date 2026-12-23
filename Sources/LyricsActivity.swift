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
    private var asked = ""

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
    func tick(_ model: AppModel, now: Date = Date()) {
        guard on, Self.built else { return }
        guard model.hasTrack else { end(); return }
        let lyrics = LyricsStore.shared
        if asked != model.uri { asked = model.uri; Task { await lyrics.load(model: model) } }
        let playing = model.playing || (model.mirroring && model.elsewhere?.playing == true)
        pausedAt = playing ? nil : pausedAt ?? now
        if let pausedAt, now.timeIntervalSince(pausedAt) > Self.idle { end(); return }

        let state = Self.state(title: model.title, artist: model.artist, lines: lyrics.synced ? lyrics.lines : [],
                               at: lyrics.synced ? lyrics.current(at: model.clock.ms) : nil, playing: playing)
        guard Self.sends(state, after: shown, sentAt: sentAt, now: now) else { return }
        let content = ActivityContent(state: state, staleDate: now.addingTimeInterval(Self.stale))
        if let activity, activity.activityState == .active || activity.activityState == .stale {
            Task { await activity.update(content) }
        } else {
            // iOS lets an app start one only while it is open.
            guard playing, UIApplication.shared.applicationState == .active,
                  let new = try? Activity.request(attributes: LyricsAttributes(), content: content) else { return }
            activity = new
        }
        shown = state
        sentAt = now
    }

    private func end() {
        guard let old = activity else { return }
        activity = nil; shown = nil; pausedAt = nil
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

    /// What changed, at most once a second; or, while playing, a sign of life
    /// before the line would be taken for an old one.
    nonisolated static func sends(_ state: LyricsAttributes.ContentState, after shown: LyricsAttributes.ContentState?, sentAt: Date, now: Date) -> Bool {
        let since = now.timeIntervalSince(sentAt)
        if state != shown { return since >= 1 }
        return state.playing && since > stale * 0.66
    }
}
