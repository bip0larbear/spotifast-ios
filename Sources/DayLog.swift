import CoreTransferable
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// What happened in the app over the last days, a line at a time, for finding
/// out afterwards why something was slow or stopped. Kept on this phone only
/// and sent nowhere; Settings > Developer: reliability shares it when you ask.
/// No songs, playlists, searches, accounts, device names or addresses.
final class DayLog: @unchecked Sendable {
    static let shared = DayLog(file: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("day-log.txt"),
                               on: !Demo.on)

    let file: URL
    private let on: Bool
    /// Bytes kept: several days of heavy use. The oldest half goes when full.
    private let most: Int
    private let queue = DispatchQueue(label: "day-log", qos: .utility)
    /// Only used on `queue`.
    private let clock: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }()

    init(file: URL, on: Bool = true, most: Int = 2_000_000) {
        self.file = file
        self.on = on
        self.most = most
    }

    static func note(_ kind: String, _ text: String = "") { shared.note(kind, text) }

    func note(_ kind: String, _ text: String = "", at now: Date = Date()) {
        guard on else { return }
        queue.async { [self] in
            // Anything that could name a computer, link or key is taken out.
            let plain = Redact.text(text).replacingOccurrences(of: "\n", with: " ")
            write("\(clock.string(from: now)) \(kind)\(plain.isEmpty ? "" : ": \(plain)")\n")
        }
    }

    private func write(_ line: String) {
        let data = Data(line.utf8)
        if let out = try? FileHandle(forWritingTo: file) {
            defer { try? out.close() }
            guard let size = try? out.seekToEnd() else { return }
            try? out.write(contentsOf: data)
            if size > UInt64(most) { trim() }
        } else if !FileManager.default.fileExists(atPath: file.path) {
            // Only when there is none: one that won't open now is kept.
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            // Readable while the phone is locked: music plays then too.
            try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            var url = file
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? url.setResourceValues(values)
        }
    }

    private func trim() {
        guard let all = try? Data(contentsOf: file) else { return }
        let half = all.suffix(most / 2)
        guard let line = half.firstIndex(of: 10) else { return }
        try? Data(half[half.index(after: line)...]).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    /// Lines older than `days` go.
    func forget(olderThan days: Double = 7, now: Date = Date()) {
        queue.async { [self] in
            guard let all = try? String(contentsOf: file, encoding: .utf8) else { return }
            let first = clock.string(from: now.addingTimeInterval(-days * 24 * 3600))
            let lines = all.split(separator: "\n")
            let kept = lines.drop { $0.prefix(first.count) < first }
            guard kept.count < lines.count else { return }
            try? Data(kept.map { $0 + "\n" }.joined().utf8).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }

    func text() -> String { queue.sync { (try? String(contentsOf: file, encoding: .utf8)) ?? "" } }
    func clear() { queue.async { [file] in try? FileManager.default.removeItem(at: file) } }

    // MARK: What the phone is doing

    private static var lastState = Date.distantPast

    /// At launch: which build on which system, and what iOS says from now on.
    @MainActor static func start() {
        shared.forget()
        let info = Bundle.main.infoDictionary ?? [:]
        note("=== App started", "build \(info["CFBundleVersion"] as? String ?? "?"), \(hardware()), iOS \(UIDevice.current.systemVersion)")
        note("The run before ended", LastRun.ending)
        if let last = UserDefaults.standard.stringArray(forKey: LastRun.key)?.first { note("Last close by itself", last) }
        UIDevice.current.isBatteryMonitoringEnabled = true
        let center = NotificationCenter.default
        let told: [(Notification.Name, String)] = [
            (UIApplication.didBecomeActiveNotification, "On screen"), (UIApplication.didEnterBackgroundNotification, "In the background"),
            (UIApplication.didReceiveMemoryWarningNotification, "Low memory"), (UIApplication.willTerminateNotification, "Closed by you"),
        ]
        for (name, word) in told {
            center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { note(word, String(format: "%.0f MB", ResourceUse.memoryMB())) }
            }
        }
        center.addObserver(forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main) { _ in note("Heat", heat()) }
        center.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { _ in
            note("Low Power Mode", ProcessInfo.processInfo.isLowPowerModeEnabled ? "on" : "off")
        }
        FreezeWatch.shared.start()
    }

    /// Every ten minutes the app is awake: memory, battery, heat, requests.
    @MainActor static func state(now: Date = Date(), _ more: () -> String) {
        guard now.timeIntervalSince(lastState) > 600 else { return }
        lastState = now
        let battery = UIDevice.current.batteryLevel
        note("State", String(format: "%.0f MB, battery %@%@, heat %@, ", ResourceUse.memoryMB(),
                             battery < 0 ? "?" : "\(Int(battery * 100))%", UIDevice.current.batteryState == .unplugged ? "" : " charging", heat()) + more())
    }

    private static func heat() -> String {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: "normal"
        case .fair: "warm"
        case .serious: "hot"
        case .critical: "too hot"
        @unknown default: "?"
        }
    }

    private static func hardware() -> String {
        var size = 0
        sysctlbyname("hw.machine", nil, &size, nil, 0)
        guard size > 0 else { return "?" }
        var name = [CChar](repeating: 0, count: size)
        sysctlbyname("hw.machine", &name, &size, nil, 0)
        return String(cString: name)
    }
}

/// Notices the screen not answering for over a second and a half, which iOS
/// reports a day later if at all.
final class FreezeWatch: @unchecked Sendable {
    static let shared = FreezeWatch()
    private let queue = DispatchQueue(label: "freeze-watch", qos: .utility)
    private var timer: DispatchSourceTimer?
    private var rule = FreezeRule()

    func start() {
        queue.async { [self] in
            guard timer == nil else { return }
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now() + 1, repeating: 0.5, leeway: .milliseconds(100))
            timer.setEventHandler { [weak self] in self?.tick() }
            self.timer = timer
            timer.resume()
        }
    }

    private func tick() {
        guard rule.tick() else { return }
        DispatchQueue.main.async { [self] in
            queue.async { [self] in if let seconds = rule.answered() { DayLog.note("Screen froze", String(format: "about %.1f s", seconds)) } }
        }
    }
}

/// Counts ticks, not time: iOS pausing the whole app stops the ticks too, so
/// a pause is never taken for a freeze.
struct FreezeRule {
    static let every = 0.5
    private var unanswered: Int?

    /// Whether to ask the screen's thread now; false while it still owes an answer.
    mutating func tick() -> Bool {
        if let n = unanswered { unanswered = n + 1; return false }
        unanswered = 0
        return true
    }

    /// The seconds it took, when long enough to see.
    mutating func answered() -> Double? {
        defer { unanswered = nil }
        let took = Double(unanswered ?? 0) * Self.every
        return took >= 1.5 ? took : nil
    }
}

/// The log as a file to share: a summary, the log, and iOS's crash report if any.
struct DayReport: Transferable {
    static let name = "Spotifast log"
    let summary: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .plainText) { report in
            let day = Date().formatted(.iso8601.year().month().day())
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(name) \(day).txt")
            try Data(report.whole(log: DayLog.shared.text()).utf8).write(to: url, options: .atomic)
            return SentTransferredFile(url)
        }
    }

    func whole(log: String) -> String {
        var parts = ["SUMMARY\n" + Redact.text(summary), "LOG\n" + log]
        if let crash = try? String(contentsOf: CrashNotes.report, encoding: .utf8) { parts.append("CRASH REPORT FROM iOS\n" + crash) }
        return parts.joined(separator: "\n\n")
    }
}
