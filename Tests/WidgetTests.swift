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
