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

/// The editor can make every look a built-in theme has: writing a theme
/// down (ThemeSpec) and reading it back keeps every option.
final class EditorCoversEveryOptionTests: XCTestCase {
    func testEveryBuiltInOptionSurvivesTheEditor() {
        for t in Theme.builtIn {
            guard let back = ThemeSpec(from: t, id: "x", name: t.name).theme() else { XCTFail("\(t.id) didn't come back"); continue }
            XCTAssertEqual(back.seekBar, t.seekBar, t.id)
            XCTAssertEqual(back.layout, t.layout, t.id)
            XCTAssertEqual(back.playButton, t.playButton, t.id)
            XCTAssertEqual(back.glass, t.glass, t.id)
            XCTAssertEqual(back.titleSpot, t.titleSpot, t.id)
            XCTAssertEqual(back.titleTags, t.titleTags, t.id)
            XCTAssertEqual(back.titleTicker, t.titleTicker, t.id)
            XCTAssertEqual(back.artBlur, t.artBlur, t.id)
            XCTAssertEqual(back.menus, t.menus, t.id)
            XCTAssertEqual(back.chrome, t.chrome, t.id)
            XCTAssertEqual(back.liveLyric, t.liveLyric, t.id)
            XCTAssertEqual(back.waveScroll, t.waveScroll, t.id)
            XCTAssertEqual(back.artDrift, t.artDrift, t.id)
            XCTAssertEqual(back.waveBubbles, t.waveBubbles, t.id)
            XCTAssertEqual(back.fontDesign, t.fontDesign, t.id)
            XCTAssertEqual(back.tintsFromCover, t.tintsFromCover, t.id)
        }
    }
}
