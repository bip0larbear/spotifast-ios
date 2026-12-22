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
