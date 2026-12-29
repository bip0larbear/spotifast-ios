import Foundation

/// What the title in Apple's player says where a song has no words: before the
/// first line, in a long break, or all through a song without any. The song's
/// own name by itself; something else for those who want it. Never over a lyric.
enum BetweenLines: String, CaseIterable, Identifiable {
    case song, playlist, cheer, dance, own
    static let key = "betweenLyrics", ownKey = "betweenLyricsOwn"
    /// A shorter break is left alone: it would only flicker by.
    static let least = 5_000.0
    static let longest = 60
    var id: String { rawValue }
    var name: String {
        switch self {
        case .song: "Song name"
        case .playlist: "Playlist"
        case .cheer: "A little cheer"
        case .dance: "Dancing emoji"
        case .own: "Your own words"
        }
    }
    static var chosen: BetweenLines { BetweenLines(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .song }

    static let cheers = ["You keep bumping", "This one goes hard", "Turn it up", "Feel that?", "Still going strong"]
    static let steps = ["🕺 ♪ 💃 ♫ 🕺", "♪ 🕺 ♫ 💃 ♪", "💃 ♫ 🕺 ♪ 💃", "♫ 💃 ♪ 🕺 ♫"]

    /// The break the song is in, or nothing while someone sings. `lines` empty: all of the song.
    static func gap(_ lines: [LyricLine], at ms: Double) -> Double? {
        let sung = lines.filter { $0.ms != nil && PlayerLine.line([$0], at: 0) != nil }
        guard !sung.isEmpty else { return 0 }
        var from = 0.0
        for line in lines {
            guard let start = line.ms, start <= ms else { break }
            if let words = PlayerLine.line([line], at: 0) {
                // Spotify's lyrics don't say where a break begins: the line is
                // over when it would be, sung very slowly.
                from = start + max(6_000, Double(PlayerLine.width(words)) * 250)
            } else { from = min(from, start) }
        }
        guard ms >= from else { return nil }
        guard let next = sung.first(where: { $0.ms! > ms })?.ms else { return from }
        return next - from >= least ? from : nil
    }

    /// What it says `ms` into the song, in a break that began at `start`.
    func says(at ms: Double, start: Double, speed: Double, playlist: String, own: String, song: String, room: Int) -> String? {
        // The song's clock runs faster at a higher speed; what is read doesn't.
        let seconds = max(0, ms - start) / 1000 / max(0.25, speed)
        func turns(_ text: String) -> String? {
            let parts = PlayerLine.split(String(text.prefix(200)), room: room).filter { !$0.isEmpty }
            return parts.isEmpty ? nil : parts[Int(seconds / 4) % parts.count]
        }
        switch self {
        case .song: return nil
        case .playlist: return turns(playlist)
        case .cheer:
            // Another one in every break and song, the same one all through it.
            let pick = song.utf8.reduce(Int(start / 1000)) { ($0 + Int($1)) % 10_000 }
            return turns(Self.cheers[pick % Self.cheers.count])
        case .dance: return Self.steps[Int(seconds) % Self.steps.count]
        case .own: return turns(own)
        }
    }
}
