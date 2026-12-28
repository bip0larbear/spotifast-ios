import XCTest

/// Nobody waits on the app itself. Made-up music, no network: this times the
/// app's own work. A test phone on a shared Mac is far slower than a real one,
/// so the budgets catch a change that slows the app, not tenths of a second.
final class SpeedTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = true
        app = XCUIApplication()
        app.launchArguments = ["-demo"]
    }

    /// The best of three: a busy Mac can slow one, not make one fast.
    private func best(_ what: String, budget: TimeInterval, _ once: () -> TimeInterval) {
        let times = (0..<3).map { _ in once() }
        print("Speed \(what): " + times.map { String(format: "%.2f s", $0) }.joined(separator: ", "))
        XCTAssertLessThan(times.min() ?? 99, budget, "\(what) got slow")
    }

    private func time(until element: XCUIElement, _ act: () -> Void) -> TimeInterval {
        act()
        let start = Date()
        XCTAssertTrue(element.waitForExistence(timeout: 15), "never came: \(element)")
        return Date().timeIntervalSince(start)
    }

    func testOpeningTheApp() {
        best("opening the app", budget: 4) {
            app.terminate()
            return time(until: app.buttons["tab-Home"]) { app.launch() }
        }
    }

    func testOpeningNowPlaying() {
        app.launch()
        let mini = app.text("Queue song 1 with a fairly long title").firstMatch
        XCTAssertTrue(mini.waitForExistence(timeout: 10))
        let close = app.buttons["closeNowPlaying"]
        best("opening Now Playing", budget: 2.5) {
            let took = time(until: close) { mini.tapMini(in: app) }
            close.tap()
            _ = close.waitForNonExistence(timeout: 5)
            return took
        }
    }

    /// Closed and opened again as fast as a thumb can: it may miss one tap while
    /// it still slides away, but never ends up open for the app and gone for you.
    func testNowPlayingReopensRightAfterClosing() {
        app.launch()
        let mini = app.text("Queue song 1 with a fairly long title").firstMatch
        XCTAssertTrue(mini.waitForExistence(timeout: 10))
        let close = app.buttons["closeNowPlaying"]
        let place = mini.frame
        mini.tapMini(in: app)
        for round in 1...5 {
            XCTAssertTrue(close.waitForExistence(timeout: 10), "round \(round): it isn't open")
            // Both places first: looking them up between the taps would give it time.
            let up = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 60, dy: place.midY))
            close.tap()
            up.tap()
            if !close.waitForExistence(timeout: 3) { mini.tapMini(in: app) }
        }
        XCTAssertTrue(close.waitForExistence(timeout: 10), "it's stuck")
    }

    func testOpeningSixHundredLikedSongs() {
        app.launch()
        let first = app.text("Liked Songs song 1 with a fairly long title").firstMatch
        best("opening 600 Liked Songs", budget: 3) {
            let liked = app.text("Liked Songs").firstMatch
            XCTAssertTrue(liked.waitForExistence(timeout: 10))
            let took = time(until: first) { liked.tapHere(in: app) }
            app.buttons["BackButton"].firstMatch.tap()
            _ = first.waitForNonExistence(timeout: 5)
            return took
        }
    }
}
