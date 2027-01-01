import XCTest
import SwiftUI
@testable import Spotifast

/// A theme's light and dark looks are one choice; Appearance picks the look.
final class ThemeFamilyTests: XCTestCase {
    func testEveryBuiltInThemeShowsOnce() {
        let tiles = Theme.families(Theme.builtIn)
        let ids = tiles.flatMap { $0.map(\.id) }
        XCTAssertEqual(Set(ids).count, Theme.builtIn.count, "a theme is missing or listed twice")
        XCTAssertEqual(ids.count, Theme.builtIn.count)
        for looks in tiles where looks.count > 1 {
            XCTAssertEqual(Set(looks.map(\.scheme)), [.light, .dark], "\(looks[0].familyName) needs one light and one dark look")
        }
        XCTAssertEqual(tiles.filter { $0.count > 1 }.map { $0[0].familyName }, ["Ember", "Studio"])
    }

    func testAppearancePicksTheLook() {
        XCTAssertEqual(Theme.current("ember", appearance: .light).id, "ember-day")
        XCTAssertEqual(Theme.current("ember", appearance: .dark).id, "ember-night")
        XCTAssertEqual(Theme.current("ember", appearance: .auto, system: .light).id, "ember-day")
        XCTAssertEqual(Theme.current("studio", appearance: .auto, system: .dark).id, "studio-night")
    }

    func testAChosenLookAndSingleThemesStayPut() {
        // An exact look (an older saved choice) stays that look.
        XCTAssertEqual(Theme.current("ember-night", appearance: .light).id, "ember-night")
        XCTAssertEqual(Theme.current("midnight", appearance: .light).id, "midnight")
        XCTAssertEqual(Theme.current("soundcloud-day", appearance: .dark).id, "ember-day")
    }
}

/// A theme of your own with a light and a dark look.
final class TwoLooksTests: XCTestCase {
    private func both() -> ThemeSpec {
        var s = ThemeSpec(from: .spotifast, id: "custom-two", name: "Mine · too")
        s.twoLooks = true
        return s
    }

    func testOneThemeTwoLooks() {
        let looks = both().looks()
        XCTAssertEqual(looks.map(\.scheme), [.dark, .light])
        XCTAssertEqual(looks.map(\.family), ["custom-two", "custom-two"])
        XCTAssertEqual(looks.map(\.familyName), ["Mine · too", "Mine · too"], "the name lost a part")
        XCTAssertEqual(looks.map { ThemeSpec.kept($0.id) }, ["custom-two", "custom-two"])
        XCTAssertEqual(Set(looks.map(\.id)).count, 2)
        XCTAssertEqual(looks[0].background, Theme.spotifast.background)
        XCTAssertEqual(looks[1].seekBar, .wave, "only the colours differ")
        XCTAssertEqual(ThemeSpec(from: .spotifast, id: "x", name: "X").looks().map(\.id), ["x"], "one look stays as it was")
    }

    func testTurningThereAndBackChangesNothing() {
        let start = both()
        var s = start
        s.turn()
        XCTAssertEqual(s.dark, false)
        XCTAssertNotEqual(s.background, start.background)
        // Either side up, the app gets the same two looks.
        XCTAssertEqual(s.looks().map(\.background), start.looks().map(\.background))
        s.turn()
        XCTAssertEqual(s, start)
    }

    func testTheOtherLookCanBeRead() {
        for theme in Theme.builtIn {
            var s = ThemeSpec(from: theme, id: "t", name: "T")
            s.twoLooks = true
            for look in s.looks() where look.scheme != theme.scheme {
                XCTAssertGreaterThan(look.text.contrast(with: look.background), 7, theme.id)
                XCTAssertGreaterThan(look.dim.contrast(with: look.background), 4.5, theme.id)
                XCTAssertGreaterThan(look.dim.contrast(with: look.tile), 4, theme.id)
                XCTAssertGreaterThanOrEqual(look.switchOn.contrast(with: look.background), 3, theme.id)
            }
        }
    }

    func testALightSetPaintsTheLightLook() {
        let start = both()
        var s = start
        Palette.all.first { $0.name == "Latte" }!.paint(&s)
        XCTAssertEqual(s.looks().map(\.scheme), [.dark, .light])
        XCTAssertEqual(s.looks()[0].background, start.looks()[0].background, "the dark look was painted over")
    }

    func testCopyingABuiltInFamilyKeepsBothLooks() {
        let copy = ThemeSpec(from: .named("ember"), id: "c", name: "C", both: true)
        XCTAssertEqual(copy.looks().map(\.background), [Theme.emberNight.background, Theme.emberDay.background])
        XCTAssertNil(ThemeSpec(from: .named("ember"), id: "c", name: "C").other, "a look picked by itself stays one")
    }

    func testBothLooksAndTheTextSizeAreShared() throws {
        var s = both()
        s.textSize = "large"
        s.font = "narrow"
        let back = try ThemeFile.read(ThemeFile.text(for: s)).get()
        XCTAssertEqual(back.ignored, [])
        XCTAssertEqual(back.spec.other, s.other)
        XCTAssertEqual(back.spec.theme()?.textSize, .large)
        XCTAssertEqual(back.spec.theme()?.fontWidth, .condensed)
        let bad = ThemeFile.text(for: s).replacingOccurrences(of: s.other!.background, with: "http://x")
        XCTAssertNil(try ThemeFile.read(bad).get().spec.other, "a look with something that isn't a colour came in")
    }

    func testTextSizesStayWithinReason() {
        XCTAssertEqual(TextSize.regular.category(on: .medium), .medium)
        XCTAssertEqual(TextSize.large.category(on: .large), .extraExtraLarge)
        XCTAssertEqual(TextSize.large.category(on: .extraExtraExtraLarge), .extraExtraExtraLarge)
        XCTAssertEqual(TextSize.small.category(on: .extraSmall), .extraSmall)
        // Somebody who needs very big words keeps them.
        for size in TextSize.allCases { XCTAssertEqual(size.category(on: .accessibilityLarge), .accessibilityLarge) }
    }
}

/// The editor can make every look a built-in theme has: writing a theme
/// down (ThemeSpec) and reading it back keeps every option.
final class EditorCoversEveryOptionTests: XCTestCase {
    func testEveryBuiltInOptionSurvivesTheEditor() {
        for t in Theme.builtIn {
            guard let back = ThemeSpec(from: t, id: "x", name: t.name).theme() else { XCTFail("\(t.id) didn't come back"); continue }
            XCTAssertEqual(back.seekBar, t.seekBar, t.id)
            XCTAssertEqual(back.layout, t.layout, t.id)
            XCTAssertEqual(back.discStyle, t.discStyle, t.id)
            XCTAssertEqual(back.playButton, t.playButton, t.id)
            XCTAssertEqual(back.glass, t.glass, t.id)
            XCTAssertEqual(back.titleSpot, t.titleSpot, t.id)
            XCTAssertEqual(back.titleTags, t.titleTags, t.id)
            XCTAssertEqual(back.titleTicker, t.titleTicker, t.id)
            XCTAssertFalse(t.titleColoured, "\(t.id): built-in titles stay as they were")
            XCTAssertEqual(back.artBlur, t.artBlur, t.id)
            XCTAssertEqual(back.menus, t.menus, t.id)
            XCTAssertEqual(back.chrome, t.chrome, t.id)
            XCTAssertEqual(back.liveLyric, t.liveLyric, t.id)
            XCTAssertEqual(back.waveScroll, t.waveScroll, t.id)
            XCTAssertEqual(back.artDrift, t.artDrift, t.id)
            XCTAssertEqual(back.waveBubbles, t.waveBubbles, t.id)
            XCTAssertEqual(back.visualizer, t.visualizer, t.id)
            XCTAssertEqual(t.visualizer, .none, "\(t.id): only by choice")
            XCTAssertEqual(back.fontDesign, t.fontDesign, t.id)
            XCTAssertEqual(back.tintsFromCover, t.tintsFromCover, t.id)
        }
    }
}


/// "Album colour": any colour of a theme can follow the song's cover.
final class AlbumColourTests: XCTestCase {
    private func spec(accent: String = "#1DB954", background: String = "#121212") -> ThemeSpec {
        var s = ThemeSpec(id: "t", name: "T", background: background, tile: "#2A2A2A", text: "#FFFFFF", dim: "#A7A7A7", accent: accent)
        s.dark = true
        return s
    }

    func testAlbumColourMakesAThemeThatFollowsTheCover() {
        let theme = spec(accent: CoverRole.album).theme()
        XCTAssertNotNil(theme, "an album colour shouldn't break the theme")
        XCTAssertEqual(theme?.coverRoles, [.accent])
        let red = theme!.followingCover(UIColor(red: 0.8, green: 0.1, blue: 0.1, alpha: 1))
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(red.switchOn).getRed(&r, green: &g, blue: &b, alpha: &a)
        XCTAssertGreaterThan(r, g + 0.3, "the accent should be the cover's red")
        XCTAssertEqual(red.background, theme!.background, "only the album colours change")
    }

    private func picture(_ parts: [(share: Int, r: UInt8, g: UInt8, b: UInt8)]) -> [UInt8] { parts.flatMap { p in (0..<p.share).flatMap { _ in [p.r, p.g, p.b, 255] } } }
    private func hue(_ colour: UIColor) -> (h: CGFloat, s: CGFloat) {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        colour.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return (h, s)
    }

    /// A plain dark edge gives the page its very colour; a busy, a pale or a half plain one gives none.
    func testThePageMeltsIntoAPlainDarkCover() throws {
        func cover(_ edge: (UInt8, UInt8, UInt8), other: (UInt8, UInt8, UInt8)? = nil) -> [UInt8] {
            (0..<32).flatMap { y in (0..<32).flatMap { x -> [UInt8] in
                let rim = x == 0 || y == 0 || x == 31 || y == 31
                let c: (UInt8, UInt8, UInt8) = !rim ? (240, 115, 80) : y == 31 ? (other ?? edge) : edge
                return [c.0, c.1, c.2, 255]
            } }
        }
        let teal = try XCTUnwrap(BrightColour.edge(cover((16, 75, 75)), side: 32))
        XCTAssertEqual(CalmColours.parts(teal).bright, 75.0 / 255, accuracy: 0.01)
        XCTAssertNotNil(BrightColour.edge(cover((20, 20, 20)), side: 32))
        XCTAssertNil(BrightColour.edge(cover((242, 235, 219)), side: 32), "too light for white words")
        // Cream is a page of its own, with dark words and a button that can be seen on it.
        let cream = try XCTUnwrap(BrightColour.paper(cover((242, 235, 219)), side: 32))
        XCTAssertEqual(CalmColours.parts(cream).bright, 242.0 / 255, accuracy: 0.01)
        XCTAssertNotNil(BrightColour.paper(cover((250, 250, 250)), side: 32))
        XCTAssertNil(BrightColour.paper(cover((16, 75, 75)), side: 32)); XCTAssertNil(BrightColour.paper(cover((128, 128, 128)), side: 32))
        for bright in [UIColor.systemPink, .yellow, .cyan, .white, .gray] {
            let look = Theme.named("cover").onPaper(cream, bright: bright)
            XCTAssertTrue(look.lightPlaying)
            func clear(_ colour: Color) -> CGFloat { (CalmColours.lightness(cream) + 0.05) / (CalmColours.lightness(UIColor(colour)) + 0.05) }
            XCTAssertGreaterThan(clear(look.text), 10); XCTAssertGreaterThan(clear(look.switchOn), 3.1)
        }
        XCTAssertNil(BrightColour.edge(cover((16, 75, 75), other: (90, 20, 20)), side: 32), "its foot is another colour")
        XCTAssertNil(BrightColour.edge([], side: 32))
    }

    /// Over the dark player a light theme keeps its own accent, never Midnight's green, and always light enough to see.
    func testLightThemesKeepTheirAccentOnDark() {
        for look in (Theme.builtIn + Gallery.packed().compactMap { $0.theme() }).filter({ $0.scheme != .dark }) {
            let dark = look.onDark
            XCTAssertEqual(dark.scheme, .dark, look.id)
            XCTAssertNotEqual(dark.switchOn, Theme.midnight.switchOn, look.id)
            XCTAssertGreaterThan(CalmColours.lightness(UIColor(dark.switchOn)), 0.15, "\(look.id): hard to see on dark")
        }
        XCTAssertEqual(Theme.midnight.onDark, Theme.midnight)
    }

    func testTheNextLineCanBeReadAhead() {
        XCTAssertEqual(GlideLyrics.blur(0, clear: false), 0)
        XCTAssertEqual(GlideLyrics.blur(1, clear: false), 2.2, accuracy: 0.01)
        XCTAssertLessThan(GlideLyrics.blur(1, clear: true), 0.5)
        XCTAssertGreaterThan(GlideLyrics.blur(2, clear: true), 1)
        XCTAssertEqual(GlideLyrics.blur(-7, clear: true), 4)
    }

    /// A cream cover ends in a clean line; one as dark as its page sinks into it.
    func testACoverSinksOnlyIntoItsOwnColour() {
        func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> UIColor { UIColor(red: r / 255, green: g / 255, blue: b / 255, alpha: 1) }
        let purple = c(64, 33, 99), cream = c(242, 235, 219), hills = c(32, 20, 50)
        XCTAssertTrue(BrightColour.sinks(Array(repeating: hills, count: 32), into: purple))
        XCTAssertFalse(BrightColour.sinks(Array(repeating: cream, count: 32), into: c(48, 75, 97)))
        XCTAssertFalse(BrightColour.sinks(Array(repeating: hills, count: 24) + Array(repeating: cream, count: 8), into: purple), "a light corner was smeared")
        XCTAssertFalse(BrightColour.sinks([], into: purple))
        XCTAssertEqual(CoverSinks.stops(top: false, foot: false).map(\.location), [0, 1])
        let both = CoverSinks.stops(top: true, foot: true).map(\.location)
        XCTAssertEqual(both, both.sorted())
        for (up, down) in zip(both, both.reversed()) { XCTAssertEqual(up, 1 - down, accuracy: 0.001, "one end is harder than the other") }
        let pixels: [UInt8] = (0..<16).flatMap { at -> [UInt8] in at < 4 ? [255, 0, 0, 255] : [0, 0, 255, 255] }
        XCTAssertEqual(BrightColour.row(0, pixels, side: 4), Array(repeating: c(255, 0, 0), count: 4))
        XCTAssertEqual(BrightColour.row(3, pixels, side: 4), Array(repeating: c(0, 0, 255), count: 4))
        XCTAssertEqual(BrightColour.row(4, pixels, side: 4), [])
    }

    /// The small clear thing on a cover, not the most of it.
    func testTheBrightColourStandsOut() {
        let sun = hue(BrightColour.of(picture([(500, 70, 40, 140), (300, 200, 90, 130), (100, 255, 217, 122)])))
        XCTAssertEqual(sun.h, 0.12, accuracy: 0.05, "the yellow sun over purple hills")
        XCTAssertLessThan(hue(BrightColour.of(picture([(500, 30, 30, 30), (500, 240, 240, 240)]))).s, 0.1, "a grey cover got a colour")
        XCTAssertLessThan(hue(BrightColour.of([])).s, 0.1)
        XCTAssertLessThan(hue(BrightColour.of(picture([(995, 120, 120, 120), (5, 255, 0, 0)]))).s, 0.1, "a speck is no colour of the cover")
    }

    /// A teal cover with an orange shape is teal, not the grey of the two mixed.
    func testThePageTakesTheCoversMainColour() throws {
        let sea = hue(try XCTUnwrap(BrightColour.main(picture([(550, 15, 74, 77), (200, 240, 115, 79), (250, 247, 227, 196)]))))
        XCTAssertEqual(sea.h, 0.51, accuracy: 0.04); XCTAssertGreaterThan(sea.s, 0.6)
        XCTAssertNil(BrightColour.main(picture([(500, 20, 20, 20), (500, 240, 240, 240)])))
        XCTAssertNil(BrightColour.main([]))
        // Pale covers have a pale colour, not a white button.
        XCTAssertGreaterThan(hue(BrightColour.of(picture([(600, 242, 235, 219), (150, 219, 158, 158), (250, 158, 181, 201)]))).s, 0.12)
        // ... and a page with a hue: the blue there is most of, not grey-brown.
        let pale = hue(CalmColours.ground(try XCTUnwrap(BrightColour.main(picture([(600, 242, 235, 219), (150, 219, 158, 158), (250, 158, 181, 201)]))), rich: true).top)
        XCTAssertEqual(pale.h, 0.58, accuracy: 0.05); XCTAssertGreaterThan(pale.s, 0.4)
        // Plain cream is a deep sand; grey stays grey, and dark.
        XCTAssertGreaterThan(hue(CalmColours.ground(UIColor(red: 0.95, green: 0.92, blue: 0.83, alpha: 1), rich: true).top).s, 0.4)
        let grey = CalmColours.ground(UIColor(white: 0.6, alpha: 1), rich: true).top
        XCTAssertLessThan(hue(grey).s, 0.02); XCTAssertLessThan(CalmColours.lightness(grey), 0.12)
        // A black cover with a small red sign isn't a red page.
        XCTAssertNil(BrightColour.main(picture([(850, 15, 15, 15), (150, 220, 30, 30)])))
        for (hue, strong) in stride(from: CGFloat(0), to: 1, by: 0.05).flatMap({ [($0, CGFloat(1)), ($0, 0.12)] }) {
            let ground = CalmColours.ground(UIColor(hue: hue, saturation: strong, brightness: 1, alpha: 1), rich: true)
            for colour in [ground.top, ground.foot] { XCTAssertGreaterThan(1.05 / (CalmColours.lightness(colour) + 0.05), 4.5, "hue \(hue)") }
        }
    }

    /// Whatever the cover: the mark's dark triangle, and the mark on the page.
    func testTheMarkIsClearOnEveryCover() {
        for hue in stride(from: CGFloat(0), to: 1, by: 0.05) {
            for (s, b) in [(CGFloat(0), CGFloat(0)), (0.3, 1), (1, 1), (0.6, 0.4), (1, 0.4)] {
                let cover = UIColor(hue: hue, saturation: s, brightness: b, alpha: 1)
                let look = Theme.colorStripes.followingCover(cover, bright: BrightColour.clearOnDark(cover))
                let lit = Theme.cover.followingCover(cover, bright: BrightColour.clearOnDark(cover))
                XCTAssertEqual(lit.background, Theme.cover.background, "the room stays dark")
                XCTAssertGreaterThan(lit.switchOn.contrast(with: lit.background), 5, "the speed's mark: hue \(hue), \(s), \(b)")
                XCTAssertGreaterThan(look.switchOn.contrast(with: Color(red: 0.047, green: 0.059, blue: 0.051)), 5, "hue \(hue), \(s), \(b)")
                XCTAssertGreaterThan(CalmColours.lightness(UIColor(look.switchOn)) + 0.05, 1.7 * (CalmColours.lightness(CalmColours.ground(cover).foot) + 0.05), "hue \(hue), \(s), \(b)")
                XCTAssertGreaterThan(look.text.contrast(with: look.tile), 7)
                XCTAssertGreaterThan(look.dim.contrast(with: look.background), 4.5)
            }
        }
    }

    func testTheSpotifastThemeCanBeCopiedAndShared() throws {
        let spec = ThemeSpec(from: .colorStripes, id: "own-t", name: "T")
        let back = try XCTUnwrap(ThemeFile.read(ThemeFile.text(for: spec)).get().spec.theme())
        XCTAssertEqual(back.playButton, .mark)
        XCTAssertTrue(back.coverEdges && back.calmPlayer && back.queueInside && back.markRow)
        XCTAssertEqual(back.home, .bands)
        // The app's name is the PC app's too: no theme is called only that.
        XCTAssertFalse(Theme.builtIn.contains { $0.name == "Spotifast" })
        XCTAssertEqual(Set(Theme.builtIn.map(\.name)).count, Theme.builtIn.count, "two themes with one name")
        XCTAssertFalse(Theme.builtIn.contains { $0.markRow }, "the other themes keep their rows")
        XCTAssertEqual(back.coverRoles, [.background, .tile, .accent])
        let glow = try XCTUnwrap(ThemeFile.read(ThemeFile.text(for: ThemeSpec(from: .cover, id: "own-g", name: "G"))).get().spec.theme())
        XCTAssertTrue(glow.litRoom && glow.ruledRow && glow.calmPlayer && glow.queueInside && glow.homeWash)
        XCTAssertEqual(glow.home, .now); XCTAssertEqual(glow.playButton, .bare); XCTAssertEqual(glow.coverRoles, [.accent])
        XCTAssertFalse(Theme.builtIn.contains { ($0.litRoom || $0.speedLine) && $0.id != "cover" })
        // White words on a pale page that is lit from behind couldn't be read.
        var pale = ThemeSpec(from: .studioDay, id: "own-p", name: "P"); pale.litRoom = true
        XCTAssertEqual(pale.theme()?.litRoom, false)
        XCTAssertEqual(Theme.current("nothing-saved").id, "midnight", "the default changes only once its judges passed it")
        XCTAssertFalse(Theme.builtIn.contains { $0.coverEdges })
    }

    /// The artist, the times and the bands' small words: the cover's own colour, always readable on its ground.
    func testSmallWordsAreClearOnEveryCover() {
        for hue in stride(from: CGFloat(0), to: 1, by: 0.05) {
            for (s, b) in [(CGFloat(0), CGFloat(0)), (0, 1), (0.3, 1), (1, 1), (0.6, 0.4), (1, 0.4)] {
                let cover = UIColor(hue: hue, saturation: s, brightness: b, alpha: 1)
                let words = CalmColours.lightness(CalmColours.lit(cover)) + 0.05, ground = CalmColours.lightness(CalmColours.plain(cover)) + 0.05
                XCTAssertGreaterThan(words / ground, 4.5, "hue \(hue), \(s), \(b)")
            }
        }
    }

    func testFixedColoursIgnoreTheCover() {
        let theme = spec().theme()!
        XCTAssertTrue(theme.coverRoles.isEmpty)
        XCTAssertEqual(theme.followingCover(.red), theme)
    }

    func testAlbumBackgroundStaysDarkOnADarkTheme() {
        let theme = spec(background: CoverRole.album).theme()!.followingCover(UIColor(red: 1, green: 0.9, blue: 0.2, alpha: 1))
        XCTAssertLessThan(theme.background.luminance, 0.05, "white text needs a deep background")
    }

    func testEditingKeepsAlbumColours() {
        let theme = spec(accent: CoverRole.album).theme()!
        XCTAssertEqual(ThemeSpec(from: theme, id: "t", name: "T").accent, CoverRole.album)
    }

    func testThemeFilesKeepAlbumColours() {
        XCTAssertEqual(ThemeFile.hex("album"), "album")
        XCTAssertEqual(ThemeFile.hex(" Album "), "album")
        XCTAssertNil(ThemeFile.hex("albums"))
    }
}
