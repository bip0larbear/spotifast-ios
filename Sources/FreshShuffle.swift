import Foundation

/// Shuffle that leaves what you heard lately for last, so a long playlist
/// doesn't keep bringing the same songs. Off until switched on in Settings.
/// When a song was last heard stays on this device and out of the log.
enum FreshShuffle {
    static let key = "freshShuffle", heardKey = "heardLately"
    static let days = 7.0, most = 2000
    /// Shorter than this and a song was passed by, not heard.
    static let least: TimeInterval = 30

    static var on: Bool { UserDefaults.standard.bool(forKey: key) }

    private(set) static var heard: [String: Double] =
        Demo.on ? [:] : UserDefaults.standard.dictionary(forKey: heardKey) as? [String: Double] ?? [:]

    /// `uri` played until now, from `since`. Noted while it's off too, so it
    /// knows at once what you heard when you turn it on.
    static func ended(_ uri: String, since: Date?, now: Date = Date()) {
        guard let since, now.timeIntervalSince(since) >= least else { return }
        heard = noted(uri, in: heard, now: now)
        if !Demo.on { UserDefaults.standard.set(heard, forKey: heardKey) }
    }

    static func forget() {
        heard = [:]
        if !Demo.on { UserDefaults.standard.removeObject(forKey: heardKey) }
    }

    static func noted(_ uri: String, in all: [String: Double], now: Date) -> [String: Double] {
        var all = all
        all[uri] = now.timeIntervalSince1970
        guard all.count > most else { return all }
        return Dictionary(uniqueKeysWithValues: all.sorted { $0.value > $1.value }.prefix(most).map { ($0.key, $0.value) })
    }

    /// Mixed. With `heard`: songs not heard in a week first, then the others,
    /// the longest ago first. Every song still comes.
    static func mixed(_ tracks: [Track], heard: [String: Double]? = on ? heard : nil, now: Date = Date()) -> [Track] {
        let any = tracks.shuffled()
        guard let heard, !heard.isEmpty else { return any }
        /// Whole days, so what you heard on one day is still mixed.
        func daysAgo(_ track: Track) -> Double {
            guard let at = heard[track.uri] else { return days }
            let ago: Double = (now.timeIntervalSince1970 - at) / 86_400
            return min(days, max(0, ago).rounded(.down))
        }
        // In steps: as one expression it was more than the compiler takes in.
        let ago: [Double] = any.map(daysAgo)
        let order: [Int] = any.indices.sorted { a, b in
            if ago[a] != ago[b] { return ago[a] > ago[b] }
            return a < b
        }
        return order.map { any[$0] }
    }

    /// Where Shuffle on a whole list starts.
    static func start(in tracks: [Track]) -> Int {
        guard on, let first = mixed(tracks).first else { return tracks.isEmpty ? 0 : Int.random(in: 0..<tracks.count) }
        return tracks.firstIndex(of: first) ?? 0
    }
}
