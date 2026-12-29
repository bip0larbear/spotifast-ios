import ActivityKit
import UIKit

/// The line being sung on the Lock Screen and in the Dynamic Island, for
/// those who switch it on. Off by default: the Island has room for little,
/// and a timer there matters more to most people.
///
/// iOS can quietly refuse a card's updates from an app that only plays music in
/// the background: they came through on the Lock Screen and stopped while
/// another app was open. A line has an end, so a card left alone takes it down
/// instead of showing an old one, and once iOS leaves updates out the line moves
/// to Apple's own player (`PlayerLine`), which iOS always updates.
@MainActor
final class LyricsActivity {
    static let shared = LyricsActivity()
    typealias Shown = LyricsAttributes.ContentState

    private let request: @MainActor (Shown, Date) async -> LyricsPanel?
    private let inFront: @MainActor () -> Bool
    private let store: UserDefaults

    init(request: @escaping @MainActor (Shown, Date) async -> LyricsPanel? = { await SystemCard.request($0, stale: $1) },
         inFront: @escaping @MainActor () -> Bool = { UIApplication.shared.applicationState == .active },
         store: UserDefaults = .standard) {
        self.request = request
        self.inFront = inFront
        self.store = store
    }

    nonisolated static let key = "lyricsActivity"
    /// Paused this long, it goes away by itself.
    nonisolated static let idle: TimeInterval = 600
    /// Without news for this long the line is taken for an old one.
    nonisolated static let stale: TimeInterval = 90

    private var on = UserDefaults.standard.bool(forKey: LyricsActivity.key)
    private var card: LyricsPanel?
    private var shown: Shown?
    /// Asking iOS for a card takes seconds at times: one question at a time,
    /// and a while until the next when it said no.
    private var asking = false
    private var askAgain = Date.distantPast
    nonisolated static let refusedFor: TimeInterval = 15
    /// When the log says whether iOS shows what was sent.
    private var checkAt: Date?
    private var sent = 0
    /// How many of them iOS says it shows.
    private var taken = 0
    private var behindSince: Date?
    /// iOS leaves this card's updates out while the app is away: Apple's player
    /// shows the line until the app is open again.
    private(set) var stopped = false
    /// Seen on this phone before, so the next time nothing is waited for.
    nonisolated static let stopsKey = "lyricsCardStops"
    nonisolated static let behind: TimeInterval = 6
    private var sentAt = Date.distantPast
    private var pausedAt: Date?
    private var lookup = Lookup()
    /// Sent one at a time, only the newest waiting: two on their way at once
    /// could arrive the wrong way round, and the older line stayed.
    private var waiting: (state: Shown, lasts: TimeInterval)?
    private var sendingSince: Date?
    /// Goes up with every new card or delivery given up on: what's left of the old one stops.
    private var delivery = 0
    /// An update iOS hasn't answered by then never will be.
    nonisolated static let stuck: TimeInterval = 5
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
        let center = NotificationCenter.default
        center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { LyricsActivity.shared.cameBack() }
        }
        center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { LyricsActivity.shared.left() }
        }
    }

    func cameBack() {
        behindSince = nil
        let was = stopped
        stopped = false
        guard card != nil else { return }
        note("when opened", was)
    }

    func left(now: Date = Date()) {
        guard card != nil else { return }
        sent = 0; taken = 0; behindSince = nil
        stopped = store.bool(forKey: Self.stopsKey)
        checkAt = now.addingTimeInterval(30)
    }

    /// Never the words: only whether iOS took them.
    private func note(_ when: String, _ moved: Bool) {
        checkAt = nil
        DayLog.note("Lyrics card", "\(when): \(sent) sent, \(taken) shown, \(card?.alive == true ? "up" : "gone"), iOS shows \(card?.shows == shown ? "the newest" : "an old one")\(moved ? ", line in Apple's player" : "")")
    }

    func set(_ value: Bool) {
        on = value
        UserDefaults.standard.set(value, forKey: Self.key)
        // Switched on again, it gets a new chance.
        if value { store.removeObject(forKey: Self.stopsKey) } else { end() }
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
        let timed = known && lyrics.synced
        let next = timed ? lyrics.lines.first { ($0.ms ?? 0) > ms }?.ms : nil
        show(Self.state(title: model.title, artist: model.artist, lines: timed ? lyrics.lines : [],
                        at: timed ? lyrics.current(at: Self.aim(ms, speed: model.speed, playing: playing)) : nil, playing: playing),
             lasts: Self.lasts(nextIn: playing ? next.map { ($0 - ms) / 1000 / max(0.25, model.speed) } : nil), now: now)
    }

    /// Puts it on the card: a new one when there is none.
    /// `lasts`: how long it's right for without news.
    func show(_ state: Shown, lasts: TimeInterval = LyricsActivity.stale, now: Date = Date()) {
        let playing = state.playing
        pausedAt = playing ? nil : pausedAt ?? now
        if let pausedAt, now.timeIntervalSince(pausedAt) > Self.idle { end(); return }

        if let checkAt, now >= checkAt { note("after 30 s away", stopped) }

        let old = card?.alive == true ? card : nil
        // iOS lets an app put one up only while it is open.
        guard let old else {
            if playing, !asking, now >= askAgain, inFront() { ask(state, lasts: lasts, now: now) }
            return
        }
        watch(old, now: now)
        if let since = sendingSince, now.timeIntervalSince(since) > Self.stuck { delivery += 1; sendingSince = nil }
        // It can leave an update out.
        let lost = sendingSince == nil && old.shows != shown
        guard Self.sends(state, after: shown, sentAt: sentAt, lost: lost, now: now) else { return }
        waiting = (state, lasts)
        shown = state
        sentAt = now
        sent += 1
        deliver(to: old, now: now)
    }

    /// Whether iOS keeps up while the app is away.
    private func watch(_ card: LyricsPanel, now: Date) {
        if card.shows == shown {
            if behindSince != nil { taken += 1 }
            behindSince = nil
        } else if behindSince == nil {
            behindSince = now
        } else if let since = behindSince, !inFront(), !stopped, now.timeIntervalSince(since) > Self.behind {
            stopped = true
            store.set(true, forKey: Self.stopsKey)
            DayLog.note("Lyrics card", "iOS stopped updating it: the line goes to Apple's player")
        }
    }

    private func ask(_ state: Shown, lasts: TimeInterval, now: Date) {
        asking = true
        if let gone = card { Task { await gone.end() } }
        card = nil; sendingSince = nil; waiting = nil
        delivery += 1
        let mine = delivery
        Task {
            let new = await request(state, now.addingTimeInterval(lasts))
            asking = false
            guard let new else { askAgain = now.addingTimeInterval(Self.refusedFor); return }
            // Switched off, or the music ended, while iOS thought about it.
            guard mine == delivery else { await new.end(); return }
            card = new; shown = state; sentAt = now
        }
    }

    private func deliver(to card: LyricsPanel, now: Date) {
        guard sendingSince == nil else { return }
        sendingSince = now
        let mine = delivery
        Task {
            while mine == delivery, let next = waiting {
                waiting = nil
                sendingSince = Date()
                await card.update(next.state, stale: Date().addingTimeInterval(next.lasts))
            }
            if mine == delivery { sendingSince = nil }
        }
    }

    private func end() {
        delivery += 1
        guard let old = card else { return }
        card = nil; shown = nil; pausedAt = nil; waiting = nil; checkAt = nil
        stopped = false; behindSince = nil
        sendingSince = nil; lookup = Lookup()
        Task { await old.end() }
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

    /// Until a little after the next line is due: past that, this one is old.
    nonisolated static func lasts(nextIn seconds: TimeInterval?) -> TimeInterval {
        guard let seconds else { return stale }
        return min(stale, max(0, seconds) + 5)
    }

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

/// The line being sung as the title in Apple's own player, for those who switch
/// it on: the Lock Screen, Control Center and the Island show it whatever app is
/// open, as iOS always takes news for that player. It also stands in for a card
/// iOS stopped. In a car only when asked for: words that change while you drive.
@MainActor
struct PlayerLine {
    nonisolated static let key = "lyricsInPlayer"
    nonisolated static let carKey = "lyricsInCar"
    static var on: Bool { UserDefaults.standard.bool(forKey: key) }
    /// Switched on, or in place of a card that stands still.
    static var wanted: Bool { on || LyricsActivity.shared.stopped }
    static var allowedInCar: Bool { on && UserDefaults.standard.bool(forKey: carKey) }
    private(set) var text: String?
    /// The line after it, for those who want it under the first.
    private(set) var next: String?
    nonisolated static let nextKey = "nextLineInPlayer"
    /// The lyric that goes in the album's place, for those who want it there.
    private(set) var later: String?
    private(set) var below = Below.song
    /// The text is no lyric but what stands in a break.
    private(set) var fills = false

    /// What stands where the album's name goes, while a line is shown. CarPlay
    /// has that third line; most of the phone's own screens show only two.
    enum Below: String, CaseIterable, Identifiable {
        case song, lyric, album
        nonisolated static let key = "thirdLineInPlayer"
        var id: String { rawValue }
        var name: String {
            switch self { case .song: "Song name"; case .lyric: "Another lyric"; case .album: "Album" }
        }
        static var chosen: Below { Below(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .song }
    }
    private var lookup = LyricsActivity.Lookup()

    /// Looks where the song is; true when Apple's player should be told.
    mutating func follows(_ model: AppModel, at ms: Double, inCar: Bool, now: Date = Date()) -> Bool {
        var line: String?, after: String?, third: String?, filled = false
        let place = Below.chosen
        if Self.wanted, model.playing, !inCar || Self.allowedInCar, !model.uri.isEmpty {
            let lyrics = LyricsStore.shared, known = lyrics.isFor(model.uri)
            if lookup.asks(for: model.uri, known: known, now: now) { Task { await lyrics.load(model: model) } }
            if known, lyrics.synced {
                let aimed = LyricsActivity.aim(ms, speed: model.speed, playing: true), at = lyrics.current(at: aimed)
                let pieces = Self.pieces(lyrics.lines, at: at)
                if let now = pieces.lastIndex(where: { $0.ms <= aimed }) {
                    line = pieces[now].text
                    var coming = Self.coming(lyrics.lines, pieces: pieces, now: now, at: at)[...]
                    if UserDefaults.standard.bool(forKey: Self.nextKey) { after = coming.popFirst() }
                    if place == .lyric { third = coming.first }
                }
            }
            // Not in a car: nothing should move there for fun.
            let between = BetweenLines.chosen
            let aimed = LyricsActivity.aim(ms, speed: model.speed, playing: true)
            if between != .song, Self.on, !inCar, known && !lyrics.loading || lyrics.noneFor == model.uri,
               let start = BetweenLines.gap(known && lyrics.synced ? lyrics.lines : [], at: aimed),
               let words = between.says(at: aimed, start: start, speed: model.speed, playlist: model.playingFrom,
                                        own: UserDefaults.standard.string(forKey: BetweenLines.ownKey) ?? "", song: model.uri, room: CarText.lyric) {
                (line, after, third, filled) = (words, nil, nil, true)
            }
        }
        defer { text = line; next = after; later = third; below = place; fills = filled }
        return line != text || after != next || third != later || line != nil && place != below
    }

    /// The two pieces after this one, up to where the singing stops for a while.
    nonisolated static func coming(_ lines: [LyricLine], pieces: [(ms: Double, text: String)], now: Int, at index: Int?, room: Int = CarText.lyric) -> [String] {
        var out = pieces.dropFirst(now + 1).map(\.text), line = (index ?? 0) + 1
        while out.count < 2 {
            let more = Self.pieces(lines, at: line, room: room)
            if more.isEmpty { break }
            out += more.map(\.text)
            line += 1
        }
        return Array(out.prefix(2))
    }

    /// For the log, once a minute while there are lines: how many, never which.
    struct Note {
        var told = 0
        private var from: Date?
        mutating func due(held: Bool, now: Date) -> String? {
            guard told > 0 else { return nil }
            guard let start = from else { from = now; return nil }
            guard now.timeIntervalSince(start) >= 60 else { return nil }
            defer { told = 0; from = nil }
            return "\(told) lines in a minute, it holds \(held ? "the newest" : "something else")"
        }
    }

    /// What is switched on, for the log.
    static func noteSettings() {
        func word(_ on: Bool) -> String { on ? "on" : "off" }
        DayLog.note("Lyrics outside", "Apple's player \(word(on)), in the car \(word(allowedInCar)), own card "
                    + (LyricsActivity.built ? word(UserDefaults.standard.bool(forKey: LyricsActivity.key)) : "not in this app file"))
    }

    /// Nothing between lines: the song's own name then.
    nonisolated static func line(_ lines: [LyricLine], at index: Int?) -> String? {
        guard let index, lines.indices.contains(index) else { return nil }
        let words = lines[index].text.prefix(200).split(whereSeparator: \.isWhitespace)
        return words.isEmpty ? nil : words.joined(separator: " ")
    }

    /// What fits in Apple's player without scrolling: iOS scrolls a longer
    /// line too slowly to sing along with, and nothing of ours can hurry it.
    nonisolated static let fits = 30

    /// The line in pieces that fit, each with its moment. Nobody says when each
    /// word is sung, so a piece gets time by its length. However fast the line,
    /// each piece fits: what doesn't is cut off by the car and never seen.
    nonisolated static func pieces(_ lines: [LyricLine], at index: Int?, room: Int = CarText.lyric) -> [(ms: Double, text: String)] {
        guard let index, let whole = line(lines, at: index) else { return [] }
        let start = lines[index].ms ?? 0, wide = width(whole)
        guard wide > room else { return [(start, whole)] }
        // Sung at a slow pace at the longest: the wait after it isn't singing.
        let sung = Double(wide) * 170
        let next = index + 1 < lines.count ? lines[index + 1].ms : nil
        let lasts = min(sung, max(0, (next ?? start + sung) - start))
        let parts = split(whole, room: room)
        let all = Double(parts.reduce(0) { $0 + width($1) })
        var before = 0.0
        return parts.map { part in
            defer { before += Double(width(part)) }
            return (start + lasts * before / max(1, all), part)
        }
    }

    /// Letters of Chinese, Japanese and Korean take the room of two.
    nonisolated static func width(_ text: String) -> Int {
        text.reduce(0) { sum, letter in sum + ((letter.unicodeScalars.first?.value ?? 0) >= 0x1100 && !quotes.contains(letter) ? 2 : 1) }
    }
    /// Signs of our own alphabet that stand far along in the list of letters.
    private nonisolated static let quotes: Set<Character> = ["‘", "’", "“", "”", "…", "–", "—", "•"]

    /// Between words, into as few pieces as fit, and of about one length.
    nonisolated static func split(_ text: String, room: Int) -> [String] {
        let words = text.split(whereSeparator: \.isWhitespace)
        let text = words.joined(separator: " ")
        guard room > 1, width(text) > room else { return [text] }
        // What stays together, and whether a space comes before it. A word too
        // long for one piece (or a language without spaces) parts between letters.
        var bits: [(text: String, spaced: Bool)] = []
        for word in words {
            if width(String(word)) <= room { bits.append((String(word), true)); continue }
            for (n, letter) in word.enumerated() { bits.append((String(letter), n == 0)) }
        }
        func filled(_ size: Int) -> [String] {
            var out: [String] = []
            for bit in bits {
                let joint = bit.spaced ? " " : ""
                if let last = out.last, width(last) + joint.count + width(bit.text) <= size { out[out.count - 1] = last + joint + bit.text } else { out.append(bit.text) }
            }
            return out
        }
        // The least room that still makes that few pieces makes them alike.
        let fewest = filled(room).count
        for size in min(room, max(1, width(text) / fewest))...room {
            let parts = filled(size)
            if parts.count == fewest, parts.allSatisfy({ width($0) <= room }) { return parts }
        }
        return filled(room)
    }
}

/// One card on the Lock Screen and in the Island. Tests use their own.
@MainActor
protocol LyricsPanel: AnyObject {
    /// Not swiped away, and not ended by iOS.
    var alive: Bool { get }
    /// What iOS says it shows.
    var shows: LyricsActivity.Shown? { get }
    func update(_ state: LyricsActivity.Shown, stale: Date) async
    func end() async
}

/// The real one, drawn by the widgets.
@MainActor
private final class SystemCard: LyricsPanel {
    private let activity: Activity<LyricsAttributes>

    private init(_ activity: Activity<LyricsAttributes>) { self.activity = activity }

    /// Never on the main thread: iOS took 3 seconds over it once, and the screen stood still.
    static func request(_ state: LyricsActivity.Shown, stale: Date) async -> LyricsPanel? {
        let start = Date()
        let answer = await Task.detached { Result { try Activity.request(attributes: LyricsAttributes(), content: ActivityContent(state: state, staleDate: stale)) } }.value
        let took = Date().timeIntervalSince(start)
        if took > 0.5 { DayLog.note("Lyrics card", String(format: "iOS took %.1f s over it", took)) }
        switch answer {
        case .success(let activity): return SystemCard(activity)
        case .failure(let error): refused(error); return nil
        }
    }

    /// Once a minute at most: it's asked for again several times a second.
    private static var refusedAt = Date.distantPast
    private static func refused(_ error: Error) {
        guard Date().timeIntervalSince(refusedAt) > 60 else { return }
        refusedAt = Date()
        DayLog.note("Lyrics card", "iOS refused it: \((error as? ActivityAuthorizationError).map { "\($0)" } ?? "\(type(of: error))")")
    }

    var alive: Bool { activity.activityState == .active || activity.activityState == .stale }
    var shows: LyricsActivity.Shown? { activity.content.state }
    func update(_ state: LyricsActivity.Shown, stale: Date) async { await activity.update(ActivityContent(state: state, staleDate: stale)) }
    func end() async { await activity.end(nil, dismissalPolicy: .immediate) }
}
