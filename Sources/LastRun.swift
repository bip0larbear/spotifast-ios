import Foundation
import UIKit

/// How the app was doing when it last went away, so a close by itself can be
/// explained: iOS leaves no crash report when the app runs out of memory or a
/// part of it gives up. A small note is written every few seconds while music
/// plays; if the next launch finds one that says "playing", the app didn't
/// close normally. Kept on the phone only (Settings > Developer: reliability).
/// No song names, no accounts.
@MainActor enum LastRun {
    struct Note: Codable, Equatable {
        var at: Date
        var playing: Bool
        var background: Bool
        var memoryMB: Int
        var canvas = false
        var warnings = 0
        var build = ""
        /// Set when something said why.
        var why: String?
    }

    static let key = "closes"
    nonisolated private static let file = Storage.caches.appendingPathComponent("last-run.json")
    /// Where the engine writes the place it broke down.
    private static var panicFile: URL { Storage.songs.appendingPathComponent("last-panic.txt") }
    private static var warnings = 0
    private static var lastNote = Date.distantPast
    private static var lastPlaying = false
    private static var lastBackground = false
    /// How the run before this one ended, for the day log. Always says something.
    private(set) static var ending = "nothing kept: closed by you, or the first run"

    /// At launch: says what the last run left, then starts a new one.
    static func start() {
        let files = FileManager.default
        let build = Self.build
        if let data = try? Data(contentsOf: file), let note = try? JSONDecoder().decode(Note.self, from: data) {
            let panic = try? String(contentsOf: panicFile, encoding: .utf8)
            ending = Self.endingText(note, build: build, panic: panic, now: Date())
            if let text = text(note, build: build, panic: panic) {
                let old = UserDefaults.standard.stringArray(forKey: key) ?? []
                UserDefaults.standard.set(Array(([text] + old).prefix(5)), forKey: key)
            }
        }
        try? files.removeItem(at: file)
        try? files.removeItem(at: panicFile)
        NSSetUncaughtExceptionHandler { error in LastRun.failed("\(error.name.rawValue): \(String((error.reason ?? "").prefix(120)))") }
        let center = NotificationCenter.default
        center.addObserver(forName: UIApplication.willTerminateNotification, object: nil, queue: .main) { _ in
            // You closed it: nothing to explain.
            LastRun.forget()
        }
        center.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { warnings += 1 }
        }
    }

    nonisolated static func endingText(_ note: Note, build: String, panic: String?, now: Date) -> String {
        if note.build != build { return "a new build was installed" }
        var parts = [note.playing ? "while playing" : "paused", note.background ? "in the background" : "on screen", "\(note.memoryMB) MB",
                     "last seen \(Int(max(0, now.timeIntervalSince(note.at)))) s before this start"]
        if note.warnings > 0 { parts.append("low memory \(note.warnings)×") }
        if let why = note.why { parts.append(why) }
        if let panic, !panic.isEmpty { parts.append("player stopped at \(panic.prefix(60))") }
        if note.why == nil, panic?.isEmpty ?? true { parts.append("iOS or a swipe closed it") }
        return parts.joined(separator: ", ")
    }

    /// Called often; writes every 10 seconds of music (every minute without),
    /// and when it starts, stops, or leaves or comes back to the screen.
    static func mark(playing: Bool, canvas: Bool) {
        let now = Date()
        let background = UIApplication.shared.applicationState == .background
        guard playing != lastPlaying || background != lastBackground || now.timeIntervalSince(lastNote) > (playing ? 10 : 60) else { return }
        lastBackground = background
        lastNote = now
        lastPlaying = playing
        let note = Note(at: now, playing: playing, background: background,
                        memoryMB: Int(ResourceUse.memoryMB()), canvas: canvas, warnings: warnings, build: build)
        let file = file
        Task.detached(priority: .utility) { if let data = try? JSONEncoder().encode(note) { try? data.write(to: file, options: .atomic) } }
    }

    /// What to show for a note, or nil when the app closed normally.
    nonisolated static func text(_ note: Note, build: String, panic: String?) -> String? {
        // Paused apps are closed by iOS all the time; an update closes it too.
        guard note.playing || note.why != nil, note.build == build else { return nil }
        var parts = ["\(note.at.formatted(date: .abbreviated, time: .shortened)): closed while playing",
                     note.background ? "in the background" : "on screen", "\(note.memoryMB) MB"]
        if note.canvas { parts.append("with Canvas") }
        if note.warnings > 0 { parts.append("low memory \(note.warnings)×") }
        if let why = note.why { parts.append(why) }
        if let panic, !panic.isEmpty { parts.append("player stopped at \(panic.prefix(60))") }
        return parts.joined(separator: ", ")
    }

    nonisolated private static func failed(_ why: String) {
        guard let data = try? Data(contentsOf: file), var note = try? JSONDecoder().decode(Note.self, from: data) else { return }
        note.why = why
        if let data = try? JSONEncoder().encode(note) { try? data.write(to: file) }
    }

    nonisolated private static func forget() { try? FileManager.default.removeItem(at: file) }

    private static var build: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "" }
}
