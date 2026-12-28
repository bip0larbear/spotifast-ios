import UIKit
import XCTest
@testable import Spotifast

/// A page held at its end while a finger is on it.
@MainActor final class ScrollEndsTests: XCTestCase {
    /// Under a finger, and with an end that runs away from it: every move
    /// takes more off the bottom, as a bar folding away does.
    private final class Shifting: UIScrollView {
        var runs = false
        override var isTracking: Bool { true }
        override var adjustedContentInset: UIEdgeInsets { UIEdgeInsets(top: 0, left: 0, bottom: runs ? -contentOffset.y : 0, right: 0) }
    }

    private func page(runs: Bool) -> Shifting {
        let page = Shifting(frame: CGRect(x: 0, y: 0, width: 300, height: 600))
        page.contentSize = CGSize(width: 300, height: 2000)
        page.runs = runs
        ScrollEnds.watch(page)
        return page
    }

    /// This closed the app on Search (build 246).
    func testAnEndThatMovesDoesNotGoRoundAndRound() {
        let page = page(runs: true)
        for y in stride(from: 100.0, through: 3000, by: 100) { page.contentOffset.y = y }
        XCTAssertLessThan(page.contentOffset.y, 3000)
    }

    func testAPageStopsALittlePastItsEnd() {
        let page = page(runs: false)
        page.contentOffset.y = 900
        XCTAssertEqual(page.contentOffset.y, 900)
        page.contentOffset.y = 2400
        XCTAssertEqual(page.contentOffset.y, 1400 + ScrollEnds.give, accuracy: 1)
    }
}
