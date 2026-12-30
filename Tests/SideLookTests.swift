import XCTest
import SwiftUI
@testable import Spotifast

final class SideLookTests: XCTestCase {
    /// Only who asks for them gets new pages in the app's own themes, but for those graded good enough.
    func testTheAppsOwnThemesAreAsTheyWere() {
        for theme in Theme.builtIn {
            XCTAssertEqual(theme.sideLook, .split, theme.id)
            XCTAssertEqual(SideLook.of(theme, own: false) == .split, !SideLook.passed.contains(theme.id), theme.id)
        }
        for id in SideLook.own.keys { XCTAssertTrue(Theme.builtIn.contains { $0.id == id }, id) }
        XCTAssertEqual(SideLook.of(.disc, own: true), .disc)
        XCTAssertEqual(SideLook.of(.midnight, own: true), .split)
    }

    func testThemesKeepTheirPage() {
        for look in SideLook.allCases {
            let theme = Theme.midnight.with { $0.sideLook = look }
            XCTAssertEqual(ThemeSpec(from: theme, id: "x", name: "x").theme()?.sideLook, look)
        }
        let all = Theme.builtIn.map { SideLook.of($0, own: true) } + Gallery.packed().compactMap { $0.theme()?.sideLook }
        XCTAssertEqual(Set(all), Set(SideLook.allCases), "a page no theme shows")
    }

    /// Every control on the page of every size of iPhone.
    func testNothingLeavesThePage() {
        let phones: [(CGFloat, CGFloat, CGFloat)] = [(667, 375, 0), (812, 375, 50), (874, 402, 62), (956, 440, 62)]
        for (wide, high, side) in phones {
            let places = SidePlaces(size: CGSize(width: wide - side * 2, height: high - (side > 0 ? 21 : 0)), insets: .init(top: 0, leading: side, bottom: side > 0 ? 21 : 0, trailing: side))
            let grid = SideGrid(at: places)
            for look in SideLook.allCases where look != .split {
                let s = look.spots
                for (x, y) in [(s.like.x, s.like.y), (s.more.x, s.more.y), (s.back, s.buttons), (s.play, s.playY ?? s.buttons), (s.next, s.buttons), (s.words, s.row), (s.route, s.routeY ?? s.row), (s.list, s.row)] {
                    let spot = CGPoint(x: grid.x(x), y: grid.y(y) + places.insets.top)
                    XCTAssertTrue(spot.x >= 14 && spot.x <= places.size.width - 14, "\(look) \(wide): \(spot)")
                    XCTAssertTrue(spot.y >= 22 && spot.y <= high - 22, "\(look) \(wide): \(spot)")
                }
            }
        }
    }

    /// On the smallest phone Play keeps off the bar above it.
    func testPlayStandsClearOfTheBar() {
        let grid = SideGrid(at: SidePlaces(size: CGSize(width: 667, height: 375), insets: .init()))
        let s = SideLook.shelf.spots
        XCTAssertGreaterThan(grid.y(s.buttons) - grid.y(s.seek.midY), 26 + 24)
    }

    func testTheBlocksAreReadLikeLines() {
        let size = CGSize(width: 200, height: 80)
        XCTAssertEqual(SideTrack.place(.blocks, CGPoint(x: 0, y: 5), size), 0, accuracy: 0.001)
        XCTAssertEqual(SideTrack.place(.blocks, CGPoint(x: 100, y: 45), size), 0.625, accuracy: 0.001)
        XCTAssertEqual(SideTrack.place(.blocks, CGPoint(x: 300, y: 300), size), 1, accuracy: 0.001)
        XCTAssertEqual(SideTrack.place(.ticket, CGPoint(x: 50, y: 45), size), 0.25, accuracy: 0.001)
        XCTAssertEqual(SideTrack.place(nil, CGPoint(x: -9, y: 0), size), 0, accuracy: 0.001)
    }

    func testLongTitlesTurnOverInWholeWords() {
        XCTAssertEqual(FlapTitle.rows("Queue song 1 with a fairly long title", columns: 12), ["QUEUE SONG 1", "WITH A", "FAIRLY LONG", "TITLE"])
        XCTAssertEqual(FlapTitle.rows("Supercalifragilistic", columns: 12), ["SUPERCALIFRA", "GILISTIC"])
        XCTAssertEqual(FlapTitle.rows("", columns: 12), [""])
    }

    /// Before the first line and in a break, the one coming; after the last, none.
    @MainActor func testTheLineUnderTheTitle() {
        let lines = [LyricLine(id: 0, ms: 5000, text: " "), LyricLine(id: 1, ms: 9000, text: "one"), LyricLine(id: 2, ms: 14_000, text: ""), LyricLine(id: 3, ms: 30_000, text: "two"), LyricLine(id: 4, ms: 40_000, text: "")]
        func told(_ id: Int?) -> String { SideWords.line(lines, current: id).map { $0.text + ($0.now ? "!" : "") } ?? "-" }
        XCTAssertEqual([nil, 0, 1, 2, 3, 4].map(told), ["one", "one", "one!", "two", "two!", "-"])
        XCTAssertEqual(SideWords.line([], current: nil)?.text, nil)
    }

    /// Clear of a title of two lines, and of what stands under it.
    func testTheRoomUnderTheTitle() throws {
        for look in SideLook.allCases {
            let spots = look.spots
            guard let one = spots.air(under: 1), let two = spots.air(under: spots.lines) else { continue }
            XCTAssertEqual(one.maxY, two.maxY, accuracy: 0.5, look.rawValue)
            XCTAssertGreaterThan(two.height, 24, look.rawValue)
            // The speed's pill is 18 high, in the middle of the disc's empty bar.
            let under = look == .disc ? spots.seek.midY - 9 : try XCTUnwrap(spots.volume).minY
            XCTAssertLessThanOrEqual(two.maxY, under, look.rawValue)
        }
    }

    func testAFlickRestsOnACover() {
        XCTAssertEqual(CoverShelf.rest(from: 8, thrown: 0.4, count: 20), 8)
        XCTAssertEqual(CoverShelf.rest(from: 8, thrown: -2.7, count: 20), 11)
        XCTAssertEqual(CoverShelf.rest(from: 8, thrown: 30, count: 20), 0)
        XCTAssertEqual(CoverShelf.rest(from: 8, thrown: -30, count: 20), 19)
        XCTAssertEqual(CoverShelf.rest(from: 0, thrown: -3, count: 0), 0)
    }

    func testTheShelfHasHistoryLeftAndTheQueueRight() {
        func song(_ n: Int) -> Track { Track(uri: "s\(n)", name: "\(n)", artists: "", album: "", durationMs: 1, cover: nil) }
        let row = ShelfSong.row(heard: (0..<50).map(song), now: song(100), queue: (100..<200).map(song), index: 0)
        XCTAssertEqual(row.count, 71)
        XCTAssertEqual(row[29].uri, "s49"); XCTAssertEqual(row[30].kind, .now); XCTAssertEqual(row[31].uri, "s101")
        XCTAssertEqual(row[31].kind, .next(1))
        XCTAssertEqual(ShelfSong.row(heard: [], now: song(1), queue: [], index: 0).map(\.kind), [.now])
        XCTAssertEqual(ShelfSong.row(heard: [], now: song(1), queue: [song(1)], index: 0).count, 1)
    }
}
