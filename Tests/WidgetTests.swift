import MediaPlayer
import XCTest
@testable import Spotifast

/// The widgets' links into the app, and what the lyrics activity sends.
final class WidgetTests: XCTestCase {
    func testAWidgetCanOnlyOpenItsOwnPlaces() {
        for link in WidgetLink.allCases { XCTAssertEqual(WidgetLink(link.url), link) }
        for bad in ["spotifast://auth?code=x", "spotifast://widget/", "spotifast://widget/other", "spotifast://widget/liked/more",
                    "https://widget/liked", "spotifast://liked"] {
            XCTAssertNil(WidgetLink(URL(string: bad)!), bad)
        }
    }

    private let lines = ["one", "two", "three"].enumerated().map { LyricLine(id: $0.offset, ms: Double($0.offset) * 1000, text: $0.element) }

    func testTheLineBeingSungAndTheNext() {
        func state(_ at: Int?, _ lines: [LyricLine]) -> [String] {
            let s = LyricsActivity.state(title: "T", artist: "A", lines: lines, at: at, playing: true)
            return [s.line, s.next]
        }
        XCTAssertEqual(state(nil, lines), ["", "one"], "before the first line")
        XCTAssertEqual(state(0, lines), ["one", "two"])
        XCTAssertEqual(state(2, lines), ["three", ""])
        XCTAssertEqual(state(nil, []), ["", ""], "no lyrics")
        let long = LyricsActivity.state(title: String(repeating: "x", count: 9000), artist: "", lines: [], at: nil, playing: true)
        XCTAssertLessThan(try! JSONEncoder().encode(long).count, 4096)
    }

    func testOnlyChangesAreSentAndNotTooOften() {
        let now = Date()
        let a = LyricsActivity.state(title: "T", artist: "A", lines: lines, at: 0, playing: true)
        let b = LyricsActivity.state(title: "T", artist: "A", lines: lines, at: 1, playing: true)
        var paused = a; paused.playing = false
        func sends(_ s: LyricsAttributes.ContentState, _ shown: LyricsAttributes.ContentState?, _ ago: TimeInterval) -> Bool {
            LyricsActivity.sends(s, after: shown, sentAt: now.addingTimeInterval(-ago), now: now)
        }
        XCTAssertTrue(sends(a, nil, 1000))
        XCTAssertFalse(sends(a, a, 10), "nothing changed")
        XCTAssertTrue(sends(b, a, 2))
        XCTAssertFalse(sends(b, a, 0.3), "too soon")
        XCTAssertTrue(sends(a, a, 70), "a long gap in the words: still alive")
        XCTAssertFalse(sends(paused, paused, 70))
        XCTAssertTrue(LyricsActivity.sends(a, after: a, sentAt: now.addingTimeInterval(-4), lost: true, now: now), "iOS left it out")
        XCTAssertFalse(LyricsActivity.sends(a, after: a, sentAt: now.addingTimeInterval(-1), lost: true, now: now), "still on its way")
    }

    /// Drawn half a second after it's sent, so it's sent half a second early.
    func testALineIsSentAheadOfTheSinging() {
        XCTAssertEqual(LyricsActivity.aim(10_000, speed: 1, playing: true), 10_500)
        XCTAssertEqual(LyricsActivity.aim(10_000, speed: 0.5, playing: true), 10_250, "a slowed song")
        XCTAssertEqual(LyricsActivity.aim(10_000, speed: 1, playing: false), 10_000)
    }

    func testWordsAreAskedForAgainWhenNoneCame() {
        let now = Date()
        var lookup = LyricsActivity.Lookup()
        XCTAssertTrue(lookup.asks(for: "a", known: false, now: now))
        XCTAssertFalse(lookup.asks(for: "a", known: false, now: now.addingTimeInterval(5)))
        XCTAssertTrue(lookup.asks(for: "a", known: false, now: now.addingTimeInterval(25)))
        XCTAssertFalse(lookup.asks(for: "a", known: true, now: now.addingTimeInterval(60)))
        XCTAssertTrue(lookup.asks(for: "b", known: false, now: now.addingTimeInterval(61)), "the next song, at once")
        for i in 1...6 { _ = lookup.asks(for: "b", known: false, now: now.addingTimeInterval(61 + Double(i) * 30)) }
        XCTAssertFalse(lookup.asks(for: "b", known: false, now: now.addingTimeInterval(900)), "not for ever")
    }

    @MainActor private final class FakeCard: LyricsPanel {
        var alive = true
        var got: [String] = []
        var shows: LyricsActivity.Shown?
        /// iOS never answers.
        var hangs = false
        init(_ state: LyricsActivity.Shown) { shows = state; got = [state.line] }
        func update(_ state: LyricsActivity.Shown, stale: Date) async {
            if hangs { try? await Task.sleep(for: .seconds(600)); return }
            guard alive else { return }
            shows = state; got.append(state.line)
        }
        func end() async { alive = false }
    }

    @MainActor private final class Phone {
        var cards: [FakeCard] = []
        var open = true
        var refuses = false
        var at = Date()
        lazy var lyrics = LyricsActivity(request: { [unowned self] state, _ in
            guard !refuses else { return nil }
            cards.append(FakeCard(state))
            return cards.last
        }, inFront: { [unowned self] in open })

        func sing(_ line: String, playing: Bool = true) async {
            at += 2
            lyrics.show(.init(title: "T", artist: "A", line: line, next: "", playing: playing), now: at)
            for _ in 0..<20 { await Task.yield() }
        }
        func leave() { open = false; lyrics.left(now: at) }
        func comeBack() { lyrics.cameBack(); open = true }
    }

    /// The lines worked the first time and stood still once the app had been
    /// opened: iOS stops taking updates for that card.
    @MainActor func testOpeningTheAppPutsUpANewCardAndTheLinesGoOn() async {
        let phone = Phone()
        await phone.sing("1")
        phone.leave()
        await phone.sing("2")
        XCTAssertEqual(phone.cards.map(\.got), [["1", "2"]])
        for round in 1...3 {
            phone.comeBack()
            await phone.sing("open \(round)")
            XCTAssertEqual(phone.cards.count, round + 1, "still the card from before")
            XCTAssertEqual(phone.cards.filter(\.alive).count, 1, "the old card stayed up beside it")
            await phone.sing("still open")
            XCTAssertEqual(phone.cards.count, round + 1, "one new card for each time it's opened")
            phone.leave()
            await phone.sing("away \(round)")
            XCTAssertEqual(phone.cards.last?.got, ["open \(round)", "still open", "away \(round)"])
        }
    }

    @MainActor func testOpenedWhilePausedItGoesOnToo() async {
        let phone = Phone()
        await phone.sing("1")
        phone.leave()
        await phone.sing("1", playing: false)
        phone.comeBack()
        await phone.sing("1", playing: false)
        XCTAssertEqual(phone.cards.count, 2)
        phone.leave()
        await phone.sing("2")
        XCTAssertEqual(phone.cards.last?.got, ["1", "2"])
    }

    /// Refused a new one, the old one is kept and still told.
    @MainActor func testWithoutANewCardTheOldOneStays() async {
        let phone = Phone()
        await phone.sing("1")
        phone.leave(); phone.comeBack()
        phone.refuses = true
        await phone.sing("2")
        XCTAssertEqual(phone.cards.map(\.got), [["1", "2"]])
        XCTAssertTrue(phone.cards[0].alive)
    }

    /// One update iOS never answered held back every line after it.
    @MainActor func testAnUpdateThatNeverComesBackDoesNotStopTheRest() async {
        let phone = Phone()
        await phone.sing("1")
        phone.leave()
        phone.cards[0].hangs = true
        await phone.sing("2")
        phone.cards[0].hangs = false
        for line in ["3", "4", "5", "6"] { await phone.sing(line) }
        XCTAssertEqual(phone.cards[0].got.last, "6")
    }

    /// Never put up from the background, where iOS refuses it.
    @MainActor func testNoCardIsPutUpWhileTheAppIsAway() async {
        let phone = Phone()
        phone.open = false
        await phone.sing("1")
        XCTAssertTrue(phone.cards.isEmpty)
    }

    /// Apple's player (Lock Screen, Control Center, CarPlay, the watch) gets the
    /// song back when it was lost, by itself and when the app is opened or left.
    @MainActor func testApplesPlayerIsToldAgain() {
        let center = MPNowPlayingInfoCenter.default(), before = center.nowPlayingInfo
        defer { center.nowPlayingInfo = before }
        let model = AppModel(sample: ())
        func title() -> String? { center.nowPlayingInfo?[MPMediaItemPropertyTitle] as? String }
        model.tellSystemAgain()
        let told = title()
        XCTAssertNotNil(told)
        center.nowPlayingInfo = nil
        model.keepSystemPlayerRight(now: Date().addingTimeInterval(5))
        XCTAssertEqual(title(), told, "cleared, and left empty")
        center.nowPlayingInfo = [MPMediaItemPropertyTitle: "another"]
        model.tellSystemAgain()
        XCTAssertEqual(title(), told, "not told again on opening or leaving")
    }

    /// iOS left the card alone while another app was open, and an old line stayed.
    func testALineTheCardIsLeftWithGoesAfterTheNextIsDue() {
        XCTAssertEqual(LyricsActivity.lasts(nextIn: 4), 9)
        XCTAssertEqual(LyricsActivity.lasts(nextIn: 300), LyricsActivity.stale)
        XCTAssertEqual(LyricsActivity.lasts(nextIn: nil), LyricsActivity.stale, "the last line, or paused")
        XCTAssertEqual(LyricsActivity.lasts(nextIn: -3), 5)
    }

    /// Whatever app is open, iOS takes news for its own player.
    @MainActor func testTheLineInApplesPlayer() async {
        let center = MPNowPlayingInfoCenter.default(), before = center.nowPlayingInfo
        let lyrics = LyricsStore.shared
        defer { center.nowPlayingInfo = before; UserDefaults.standard.removeObject(forKey: PlayerLine.key) }
        XCTAssertFalse(PlayerLine.on, "off until someone wants it")
        let model = AppModel(sample: ())
        model.playing = true
        await lyrics.load(model: model)
        XCTAssertTrue(lyrics.isFor(model.uri) && lyrics.synced)
        let timed = lyrics.lines.filter { !$0.text.isEmpty }
        func shown() -> String? { center.nowPlayingInfo?[MPMediaItemPropertyTitle] as? String }
        model.tellSystemAgain()
        let song = shown()

        model.followLine(at: timed[1].ms! + 1)
        XCTAssertEqual(shown(), song, "switched off")
        UserDefaults.standard.set(true, forKey: PlayerLine.key)
        for line in timed.prefix(3) {
            model.followLine(at: line.ms! + 1)
            XCTAssertEqual(shown(), line.text)
            XCTAssertTrue((center.nowPlayingInfo?[MPMediaItemPropertyArtist] as? String)?.contains(model.title) == true, "the song's name is gone")
        }
        model.playing = false
        model.followLine(at: timed[1].ms! + 1)
        XCTAssertEqual(shown(), song, "paused: the song's own name")
        model.playing = true
        model.followLine(at: timed[1].ms! + 1)
        UserDefaults.standard.set(false, forKey: PlayerLine.key)
        model.followLine(at: timed[1].ms! + 1)
        XCTAssertEqual(shown(), song, "switched off again, the line stayed")
        lyrics.reload(model: model)
    }

    /// Looked at once a second while music plays: must cost nothing.
    @MainActor func testLookingAtApplesPlayerIsQuick() {
        let center = MPNowPlayingInfoCenter.default()
        _ = center.nowPlayingInfo
        let start = Date()
        for _ in 0..<200 { _ = center.nowPlayingInfo }
        let each = Date().timeIntervalSince(start) / 200 * 1000
        print("Apple's player, one look: \(each) ms")
        XCTAssertLessThan(each, 2)
    }

    /// The Island stays free until someone asks for this.
    func testItIsOffUntilSwitchedOn() {
        XCTAssertNil(UserDefaults.standard.object(forKey: LyricsActivity.key))
    }
}

/// Every icon offered is in the app, or iOS refuses it.
final class AppIconTests: XCTestCase {
    func testEveryIconIsOfferedOnce() {
        XCTAssertEqual(AppIcon.groups.flatMap(\.icons).map(\.rawValue).sorted(), AppIcon.allCases.map(\.rawValue).sorted())
    }

    func testEveryBuiltInThemeHasItsIcon() {
        for theme in Theme.builtIn { XCTAssertNotNil(AppIcon.matching(theme), theme.name) }
    }

    func testEveryIconIsInTheApp() {
        let icons = (Bundle.main.object(forInfoDictionaryKey: "CFBundleIcons") as? [String: Any])?["CFBundleAlternateIcons"] as? [String: Any] ?? [:]
        for icon in AppIcon.allCases {
            XCTAssertNotNil(UIImage(named: icon.preview), icon.rawValue)
            if let file = icon.file { XCTAssertNotNil(icons[file], file) }
        }
    }
}
