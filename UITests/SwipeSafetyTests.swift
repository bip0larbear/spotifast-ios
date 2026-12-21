import XCTest

/// A swipe that starts on a button must never press it. On every screen, this
/// starts a short drag on every button, in all four directions, and checks
/// that nothing happened: no toast, no screen opened or closed, no button
/// changed (like, play, shuffle, repeat, chips, switches). Short and slow
/// drags, below what skips a song, closes a screen or queues a row, so only
/// a button wrongly firing can change anything.
final class SwipeSafetyTests: XCTestCase {
    private var app: XCUIApplication!
    private let miniTitle = "Queue song 1 with a fairly long title"

    override func setUp() {
        continueAfterFailure = true
        app = XCUIApplication()
        app.launchArguments = ["-demo"]
    }

    private func launch() {
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["tab-Home"].waitForExistence(timeout: 10))
    }

    /// Buttons behave the same on every phone; one size keeps the run short.
    override func setUpWithError() throws {
        try super.setUpWithError()
        let size = UIScreen.main.bounds.width
        try XCTSkipIf(size > 400, "Swipe safety runs on the small phone")
    }

    // MARK: Screens

    func testHome() { launch(); walk("Home") }

    func testLibrary() {
        launch()
        app.buttons["tab-Library"].tap()
        walk("Library")
    }

    func testPlaylist() {
        launch()
        app.buttons["tab-Library"].tap()
        let row = app.staticTexts["Playlist 1"].firstMatch
        (row.waitForExistence(timeout: 3) ? row : app.buttons.containing(.staticText, identifier: "Playlist 1").firstMatch).tap()
        sleep(1)
        walk("Playlist")
    }

    func testSearch() {
        launch()
        app.buttons["tab-Search"].tap()
        let field = app.searchFields.firstMatch
        if field.waitForExistence(timeout: 3) { field.tap(); field.typeText("demo\n"); sleep(2) }
        walk("Search")
    }

    func testNowPlaying() {
        openNowPlaying()
        walk("Now Playing")
    }

    func testSpeedSheet() {
        openNowPlaying()
        app.buttons["speedButton"].tap()
        sleep(1)
        walk("Speed")
    }

    func testEqualizer() {
        openNowPlaying()
        app.buttons["speedButton"].tap()
        sleep(1)
        let eq = app.buttons["Equalizer"].firstMatch
        if !eq.isHittable { app.swipeUp() }
        eq.tap()
        sleep(1)
        walk("Equalizer")
    }

    func testQueue() {
        openNowPlaying()
        app.buttons["queueButton"].tap()
        sleep(1)
        walk("Queue")
    }

    func testSettings() {
        launch()
        app.buttons["settingsButton"].tap()
        sleep(1)
        walk("Settings")
    }

    private func openNowPlaying() {
        launch()
        app.staticTexts[miniTitle].firstMatch.tap()
        XCTAssertTrue(app.buttons["closeNowPlaying"].waitForExistence(timeout: 5))
        sleep(1)
    }

    // MARK: The walk

    /// What a button press could change, leaving out where things are
    /// (a drag may scroll the page, which is fine).
    private func state() -> [String: String] {
        var s: [String: String] = [:]
        s["toast"] = app.otherElements["toast"].exists ? "shown" : "none"
        s["bars"] = Set(app.navigationBars.allElementsBoundByIndex.map(\.identifier)).sorted().joined(separator: "|")
        for id in ["closeNowPlaying", "closeLyrics", "queueButton", "speedButton", "settingsButton"] {
            s[id] = app.buttons[id].exists ? "yes" : "no"
        }
        for id in ["likeButton", "playPause", "miniPlay"] where app.buttons[id].exists {
            s[id] = app.buttons[id].label
        }
        for b in app.buttons.allElementsBoundByIndex.prefix(80) where b.exists {
            let key = b.identifier.isEmpty ? b.label : b.identifier
            guard !key.isEmpty else { continue }
            s["sel:" + key] = b.isSelected ? "1" : "0"
        }
        for t in app.switches.allElementsBoundByIndex where t.exists {
            s["switch:" + t.label] = (t.value as? String) ?? ""
        }
        return s
    }

    /// Keys whose change counts: ones present both before and after.
    private func changed(_ a: [String: String], _ b: [String: String]) -> [String] {
        a.keys.filter { key in
            guard let x = a[key], let y = b[key] else { return false }
            return x != y
        }.sorted()
    }

    private func walk(_ screen: String, limit: Int = 30) {
        // Wait for toasts from opening the screen to go.
        sleep(2)
        var seen = Set<String>()
        var tried = 0
        let buttons = app.buttons.allElementsBoundByIndex
        for button in buttons where tried < limit {
            guard button.exists, button.isHittable else { continue }
            let name = button.identifier.isEmpty ? button.label : button.identifier
            guard !name.isEmpty, !seen.contains(name), name != "Sheet Grabber" else { continue }
            // The tab bar and the back button change screen on a tap by design; still try them.
            seen.insert(name)
            tried += 1
            for (dx, dy) in [(50.0, 0.0), (-50.0, 0.0), (0.0, 50.0), (0.0, -50.0)] {
                guard button.exists, button.isHittable else { break }
                // A swipe right from the left edge is iOS's own "go back"; that's meant to work.
                if dx > 0, button.frame.midX < 40 { continue }
                let before = state()
                let start = button.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: dx, dy: dy)),
                            withVelocity: .slow, thenHoldForDuration: 0.05)
                usleep(700_000)
                let after = state()
                let diff = changed(before, after)
                if !diff.isEmpty {
                    let shot = XCTAttachment(screenshot: app.screenshot())
                    shot.name = "swipe-fired-\(screen)-\(name)"
                    shot.lifetime = .keepAlways
                    add(shot)
                    XCTFail("\(screen): a swipe (\(Int(dx)), \(Int(dy))) starting on \"\(name)\" changed \(diff.joined(separator: ", "))")
                    return
                }
                // A drag may have scrolled the page: put it back roughly where it was.
                if dy != 0 { start.withOffset(CGVector(dx: dx, dy: dy)).press(forDuration: 0.05, thenDragTo: start, withVelocity: .slow, thenHoldForDuration: 0.05) }
            }
        }
        XCTAssertGreaterThan(tried, 0, "\(screen): no buttons found to try")
        print("Swipe safety \(screen): \(tried) buttons tried, none fired")
    }
}
