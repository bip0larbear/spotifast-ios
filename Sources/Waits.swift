import Foundation

/// How long people wait, by what they did: opening the app, a song picked, a
/// skip, play after reopening. On this phone only, shown in Settings, so a
/// change that slows the app shows, and it can be timed against Spotify's own.
@MainActor final class Waits: ObservableObject {
    static let shared = Waits()

    enum Kind: String, CaseIterable {
        case open = "App opened", pick = "Song picked", skip = "Skip"
        case follow = "Next song by itself", reopen = "Play after reopening"
        case seek = "Moved in the song", search = "Search", list = "List's first songs", device = "Switched device"
    }

    @Published private(set) var times: [Kind: [TimeInterval]] = [:]

    /// `detail`: for the day log, never a name.
    func note(_ kind: Kind, _ seconds: TimeInterval, _ detail: String = "") {
        guard seconds >= 0, seconds < 120 else { return }
        DayLog.note(kind.rawValue, String(format: "%.2f s", seconds) + (detail.isEmpty ? "" : " (\(detail))"))
        times[kind] = Array((times[kind, default: []] + [seconds]).suffix(20))
    }

    /// The middle one: a single bad signal doesn't decide it.
    nonisolated static func middle(_ times: [TimeInterval]) -> TimeInterval? {
        times.isEmpty ? nil : times.sorted()[times.count / 2]
    }

    /// "0.8 s (12, slowest 3.1 s)", or nil before the first.
    func line(_ kind: Kind) -> String? {
        guard let list = times[kind], let middle = Self.middle(list), let worst = list.max() else { return nil }
        return String(format: "%.1f s (%d, slowest %.1f s)", middle, list.count, worst)
    }

    private var opened = false

    /// The first screen can be used: time since iOS started the app.
    func appShown() {
        guard !opened else { return }
        opened = true
        // iOS may start an app long before it's opened; that says nothing.
        guard ProcessInfo.processInfo.environment["ActivePrewarm"] != "1", let start = Self.processStart else { return }
        note(.open, Date().timeIntervalSince(start))
    }

    private static var processStart: Date? {
        var info = kinfo_proc(), size = MemoryLayout<kinfo_proc>.stride
        var name: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&name, u_int(name.count), &info, &size, nil, 0) == 0 else { return nil }
        let at = info.kp_proc.p_starttime
        return Date(timeIntervalSince1970: Double(at.tv_sec) + Double(at.tv_usec) / 1_000_000)
    }
}
