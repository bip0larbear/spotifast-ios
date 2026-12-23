import Foundation

/// The one budget every request to Spotify's Web API goes through, so no
/// screen, heart or background job can get the app shut out again.
///
/// Spotify counts requests per developer app, not per account, and answers
/// 429 with how long to stay away: seconds for a burst, hours for a used-up
/// quota (which covers one group of requests, such as Liked Songs). Until
/// then nothing is sent, also after the app is closed and opened again.
/// Playing music doesn't use the Web API and is never held back.
struct RequestGate: Codable, Equatable {
    enum Answer: Equatable { case go, wait(TimeInterval), no(until: Date) }

    /// What Spotifast allows itself; Spotify doesn't publish its limits.
    static let burstTime: TimeInterval = 30
    /// 15 at once left the second or third page you opened waiting up to half
    /// a minute; the hour's limit is what keeps the quota safe.
    static let burst = 30, hour = 240
    /// The part of it for checks nobody tapped for.
    static let quietBurst = 5, quietHour = 30

    private static let everything = "*"
    /// Until when Spotify wants no requests, by group.
    private(set) var blocked: [String: Date] = [:]
    /// The last hour's requests, and the background ones among them.
    private(set) var sent: [Date] = []
    private(set) var quiet: [Date] = []

    /// The group a request counts in: "me/tracks", "playlists", "search"…
    static func area(_ path: String) -> String {
        let parts = path.split(separator: "?")[0].split(separator: "/")
        return parts.prefix(parts.first == "me" ? 2 : 1).joined(separator: "/")
    }

    /// Asks to send one request now; "go" counts it.
    mutating func ask(area: String, background: Bool, now: Date) -> Answer {
        blocked = blocked.filter { $0.value > now }
        if let until = [blocked[Self.everything], blocked[area]].compactMap({ $0 }).max() { return .no(until: until) }
        let anHourAgo = now.addingTimeInterval(-3600)
        sent.removeAll { $0 <= anHourAgo || $0 > now }
        quiet.removeAll { $0 <= anHourAgo || $0 > now }
        if sent.count >= Self.hour { return .no(until: sent[sent.count - Self.hour].addingTimeInterval(3600)) }
        if background {
            if quiet.count >= Self.quietHour { return .no(until: quiet[quiet.count - Self.quietHour].addingTimeInterval(3600)) }
            if quiet.count >= Self.quietBurst {
                let free = quiet[quiet.count - Self.quietBurst].addingTimeInterval(Self.burstTime)
                if free > now { return .no(until: free) }
            }
        }
        if sent.count >= Self.burst {
            let free = sent[sent.count - Self.burst].addingTimeInterval(Self.burstTime)
            if free > now { return background ? .no(until: free) : .wait(free.timeIntervalSince(now)) }
        }
        sent.append(now)
        if background { quiet.append(now) }
        return .go
    }

    /// Spotify answered 429. `quota`: only this group is used up.
    mutating func refused(area: String, quota: Bool, seconds: TimeInterval, now: Date) {
        let key = quota ? area : Self.everything
        blocked[key] = max(blocked[key] ?? .distantPast, now.addingTimeInterval(max(1, seconds)))
    }

    private static let key = "requestGate"
    static func load() -> RequestGate {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(RequestGate.self, from: $0) } ?? RequestGate()
    }
    func save() { if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data, forKey: Self.key) } }
}

/// Spotify (or the budget) wants no such request for now. Never a reason to
/// try the same thing another way.
struct LimitError: LocalizedError {
    let until: Date
    var errorDescription: String? { Self.text(until: until, now: Date()) }

    static func text(until: Date, now: Date) -> String {
        let far = until.timeIntervalSince(now) > 20 * 3600
        let when = until.addingTimeInterval(59).formatted(date: far ? .abbreviated : .omitted, time: .shortened)
        return "Spotify asked Spotifast to wait: this can load again at \(when). Playlists already on this phone still play."
    }
}
