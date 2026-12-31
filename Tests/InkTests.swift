import XCTest
import SwiftUI
@testable import Spotifast

/// Icons and text on an accent-coloured fill (the big round play button, the
/// list page's play button, the speed pills) must show on every theme. A
/// theme with a white accent drew a white play icon on a white circle.
final class InkTests: XCTestCase {
    private func contrast(_ a: Color, _ b: Color) -> Double {
        let (x, y) = (a.luminance, b.luminance)
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    func testKeepsTheDesignsChoiceWhenItShows() {
        let green = Color(red: 0.11, green: 0.73, blue: 0.33)
        let orange = Color(red: 1, green: 0.33, blue: 0)
        XCTAssertEqual(green.ink(preferring: .black), .black)
        XCTAssertEqual(orange.ink(preferring: .white), .white)
    }

    func testFlipsWhenItWouldBarelyShow() {
        XCTAssertEqual(Color.white.ink(preferring: .white), .black)
        XCTAssertEqual(Color(white: 0.9).ink(preferring: .white), .black)
        XCTAssertEqual(Color.black.ink(preferring: .black), .white)
        XCTAssertEqual(Color(white: 0.08).ink(preferring: .black), .white)
    }

    func testEveryThemeIconShowsOnItsAccent() {
        for theme in Theme.all {
            for preferred in [Color.white, Color.black] {
                let ink = theme.switchOn.ink(preferring: preferred)
                XCTAssertGreaterThanOrEqual(contrast(ink, theme.switchOn), 2.0,
                    "\(theme.name): icon on the accent barely shows (preferring \(preferred == .white ? "white" : "black"))")
            }
        }
    }

    /// The small player is light only where the whole player is; the built-in themes stay as they were.
    func testTheSmallPlayerMatchesALightTheme() throws {
        for theme in Theme.builtIn { XCTAssertFalse(theme.miniLight, theme.name) }
        let ridge = try XCTUnwrap(Gallery.packed().first { $0.name == "Blue ridge" }?.theme())
        XCTAssertTrue(ridge.miniLight)
        XCTAssertGreaterThan(contrast(ridge.miniInk, ridge.tile), 4.5)
    }

    /// Any accent at all, as a shared theme could pick: never below 2:1.
    func testAnyAccentGetsAReadableIcon() {
        for r in stride(from: 0.0, through: 1.0, by: 0.1) {
            for g in stride(from: 0.0, through: 1.0, by: 0.1) {
                for b in stride(from: 0.0, through: 1.0, by: 0.1) {
                    let fill = Color(red: r, green: g, blue: b)
                    for preferred in [Color.white, Color.black] {
                        XCTAssertGreaterThanOrEqual(contrast(fill.ink(preferring: preferred), fill), 2.0, "fill \(r) \(g) \(b)")
                    }
                }
            }
        }
    }
}
