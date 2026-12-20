import Foundation

/// Finds lyrics at LRCLIB the way the PC Spotifast does: clean the names,
/// ask for an exact match, and fall back to a search scored by artist and length.
enum LyricsLookup {
    struct Query {
        let title: String
        let artist: String
        let album: String
        let durationMs: Double
    }

    struct Record {
        let track: String
        let artist: String
        let duration: Double?
        let instrumental: Bool
        let synced: String?
        let plain: String?
    }

    private static let base = "https://lrclib.net/api"
    private static let maxDrift = 30.0

    static func find(_ query: Query) async -> Record? {
        let title = cleanTitle(query.title)
        let artist = cleanArtist(query.artist)
        guard !title.isEmpty, !artist.isEmpty else { return nil }
        var exact = [("artist_name", artist), ("track_name", title)]
        if !query.album.trimmingCharacters(in: .whitespaces).isEmpty { exact.append(("album_name", query.album)) }
        if query.durationMs > 0 { exact.append(("duration", String(Int(query.durationMs / 1000)))) }
        if let record = await fetch("/get", exact).flatMap(records)?.first, usable(record) { return record }
        let found = await fetch("/search", [("artist_name", artist), ("track_name", title)]).map(records) ?? []
        return pick(found, query)
    }

    // MARK: network

    private static func fetch(_ path: String, _ params: [(String, String)]) async -> Any? {
        var parts = URLComponents(string: base + path)!
        parts.queryItems = params.map { URLQueryItem(name: $0.0, value: $0.1) }
        guard let url = parts.url else { return nil }
        for attempt in 0..<3 {
            var request = URLRequest(url: url)
            request.timeoutInterval = 8
            request.setValue("Spotifast iPhone", forHTTPHeaderField: "User-Agent")
            guard let (data, response) = try? await URLSession.shared.data(for: request),
                  let http = response as? HTTPURLResponse else { return nil }
            if http.statusCode == 429 || http.statusCode == 503 {
                let wait = Double(http.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 1
                if wait > 5 || attempt == 2 { return nil }
                try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
                continue
            }
            guard http.statusCode == 200 else { return nil }
            return try? JSONSerialization.jsonObject(with: data)
        }
        return nil
    }

    private static func records(_ json: Any) -> [Record] {
        let list: [[String: Any]]
        if let array = json as? [[String: Any]] { list = array }
        else if let one = json as? [String: Any] { list = [one] }
        else { return [] }
        return list.map {
            Record(track: $0["trackName"] as? String ?? "",
                   artist: $0["artistName"] as? String ?? "",
                   duration: ($0["duration"] as? NSNumber)?.doubleValue,
                   instrumental: $0["instrumental"] as? Bool ?? false,
                   synced: ($0["syncedLyrics"] as? String).flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 },
                   plain: ($0["plainLyrics"] as? String).flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 })
        }
    }

    private static func usable(_ record: Record) -> Bool { record.synced != nil || record.plain != nil }

    // MARK: choosing

    private static func pick(_ records: [Record], _ query: Query) -> Record? {
        var best: (Int, Record)?
        for record in records where usable(record) {
            guard looseMatch(record.track, cleanTitle(query.title)) else { continue }
            var score = 0
            if looseMatch(record.artist, cleanArtist(query.artist)) { score += 1000 }
            if query.durationMs > 0, let duration = record.duration, duration > 0 {
                let drift = abs(duration - query.durationMs / 1000)
                if drift > maxDrift { continue }
                score += Int((maxDrift - drift) * 10)
            }
            score += record.synced != nil ? 200 : 50
            if best == nil || score > best!.0 { best = (score, record) }
        }
        return best?.1
    }

    // MARK: names

    private static let bracketNoise = ["remaster", "remastered", "remix", "live", "acoustic", "version", "edit", "mix",
                                       "mono", "stereo", "deluxe", "bonus", "expanded", "explicit", "anniversary",
                                       "feat", "featuring", "with"]
    private static let suffixNoise = ["remaster", "remastered", "radio edit", "single version", "album version",
                                      "live", "mono", "stereo", "rerecorded", "re-recorded"]

    private static func words(_ text: String) -> [String] {
        text.lowercased().split { !$0.isLetter && !$0.isNumber && $0 != "-" }.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "-")) }
    }

    private static func hasPhrase(_ text: String, _ phrase: String) -> Bool {
        let have = words(text), want = phrase.split(separator: " ").map(String.init)
        guard !want.isEmpty, have.count >= want.count else { return false }
        for start in 0...(have.count - want.count) where Array(have[start..<start + want.count]) == want { return true }
        return false
    }

    static func cleanTitle(_ title: String) -> String {
        var out = ""
        var rest = Substring(title)
        while let open = rest.firstIndex(where: { $0 == "(" || $0 == "[" }) {
            let closer: Character = rest[open] == "(" ? ")" : "]"
            guard let close = rest[open...].firstIndex(of: closer) else { break }
            let inner = String(rest[rest.index(after: open)..<close])
            if bracketNoise.contains(where: { hasPhrase(inner, $0) }) {
                out += rest[..<open].trimmingCharacters(in: .whitespaces)
            } else {
                out += rest[...close]
            }
            rest = rest[rest.index(after: close)...]
        }
        out += rest
        var cleaned = out.trimmingCharacters(in: .whitespaces)
        if let range = cleaned.range(of: " - ") {
            let tail = String(cleaned[range.upperBound...])
            if suffixNoise.contains(where: { hasPhrase(tail, $0) }) { cleaned = String(cleaned[..<range.lowerBound]) }
        }
        cleaned = stripFeaturing(cleaned)
        return cleaned.isEmpty ? title.trimmingCharacters(in: .whitespaces) : cleaned
    }

    static func cleanArtist(_ artist: String) -> String {
        // The phone keeps artists as "A, B"; lyrics are filed under the first.
        let first = artist.components(separatedBy: CharacterSet(charactersIn: ",;")).first ?? artist
        let cleaned = stripFeaturing(first).trimmingCharacters(in: .whitespaces)
        return cleaned.isEmpty ? artist.trimmingCharacters(in: .whitespaces) : cleaned
    }

    private static func stripFeaturing(_ text: String) -> String {
        let lower = text.lowercased()
        var cut: String.Index?
        for marker in ["featuring", "feat", "ft"] {
            var from = lower.startIndex
            while let found = lower.range(of: marker, range: from..<lower.endIndex) {
                let before = lower[..<found.lowerBound]
                let trimmed = before.trimmingCharacters(in: CharacterSet(charactersIn: "-( "))
                var after = lower[found.upperBound...]
                if after.hasPrefix(".") { after = after.dropFirst() }
                if !trimmed.isEmpty, before.last == " " || before.last == "(" || before.last == "-", after.hasPrefix(" ") {
                    let at = lower.index(lower.startIndex, offsetBy: trimmed.count)
                    if cut == nil || at < cut! { cut = at }
                    break
                }
                from = found.upperBound
            }
        }
        guard let cut else { return text.trimmingCharacters(in: .whitespaces) }
        let offset = lower.distance(from: lower.startIndex, to: cut)
        return String(text.prefix(offset)).trimmingCharacters(in: .whitespaces)
    }

    private static func normalize(_ text: String) -> String {
        var out = ""
        var space = false
        for char in text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil) {
            if char == "'" || char == "’" || char == "`" { continue }
            if char == "&" { out += " and "; space = true; continue }
            if char.isLetter || char.isNumber { out.append(char); space = false }
            else if !space { out.append(" "); space = true }
        }
        return out.trimmingCharacters(in: .whitespaces)
    }

    private static func looseMatch(_ left: String, _ right: String) -> Bool {
        let a = normalize(left), b = normalize(right)
        guard !a.isEmpty, !b.isEmpty else { return false }
        return a == b || a.contains(b) || b.contains(a)
    }
}
