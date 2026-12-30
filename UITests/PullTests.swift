import XCTest

/// A pull down closes what a pull down should close: Now Playing in every
/// theme, whatever was done there before, and every sheet over it. A quick
/// flick counts as much as a long pull.
final class PullTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() { executionTimeAllowance = 600; continueAfterFailure = true; app = XCUIApplication() }
    override func tearDown() { XCUIDevice.shared.orientation = .portrait }

    private var close: XCUIElement { app.buttons["closeNowPlaying"] }

    private func launch(_ theme: String, _ more: [String] = []) {
        XCUIDevice.shared.orientation = .portrait
        app.terminate()
        app.launchArguments = ["-demo", "-demoArt", "-demoPlaying", "-demoLyrics", "-demoAt", "52000", "-theme", theme, "-singLevel", "0"] + more
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["miniPlayer"].firstMatch.waitForExistence(timeout: 12), "\(theme): no small player")
    }

    private func open() {
        app.text("Queue song 1 with a fairly long title").firstMatch.tapMini(in: app)
        XCTAssertTrue(close.waitForExistence(timeout: 8), "Now Playing didn't open")
        sleep(1)
    }

    private func at(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate { app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)) }

    /// As a thumb does it: short and quick.
    private func flick(_ x: CGFloat = 0.5, _ y: CGFloat = 0.3, by: CGFloat = 190) {
        let from = at(x, y)
        from.press(forDuration: 0.02, thenDragTo: from.withOffset(CGVector(dx: 6, dy: by)), withVelocity: 1600, thenHoldForDuration: 0)
    }
    private func pull(_ x: CGFloat = 0.5, _ y: CGFloat = 0.2) {
        at(x, y).press(forDuration: 0.05, thenDragTo: at(x, min(0.95, y + 0.6)), withVelocity: .default, thenHoldForDuration: 0.05)
    }

    private func gone(_ what: String, _ element: XCUIElement? = nil) {
        let element = element ?? close
        guard !element.waitForNonExistence(timeout: 4) else { return }
        XCTFail("still open: \(what)")
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "pull-" + what.replacingOccurrences(of: " ", with: "-"); shot.lifetime = .keepAlways; add(shot)
        // On to the next one from the app's own pages.
        if close.exists { close.tap(); _ = close.waitForNonExistence(timeout: 4) }
    }

    // MARK: Every theme

    private func everyTheme(_ themes: [String]) {
        for theme in themes {
            launch(theme)
            open(); flick(); gone("\(theme), a flick")
            // The ring round the disc is its timeline: held there, the song moves.
            open(); pull(0.5, theme == "disc" ? 0.33 : 0.2); gone("\(theme), a pull")
        }
    }
    func testEveryThemeA() { everyTheme(["midnight", "spotifast", "ember-night", "ember-day", "studio-night", "studio-day", "photocopy", "redblack", "glass", "disc"]) }
    func testEveryThemeB() { everyTheme(["moving-glass", "sunday-paper", "night-train", "record-club", "arcade", "seafoam", "just-words", "rose-garden", "concrete"]) }
    func testEveryThemeC() { everyTheme(["tape-deck", "pinned-up", "still-water", "one-hand", "ticket-stub", "notebook", "two-inks", "departures", "blueprint"]) }
    func testAPlayerThatGrows() { for theme in ["midnight", "glass", "disc"] { launch(theme, ["-demoGrow"]); open(); flick(); gone("\(theme) grown, a flick"); open(); pull(0.5, theme == "disc" ? 0.33 : 0.2); gone("\(theme) grown, a pull") } }
    func testOverACanvas() { for theme in ["midnight", "moving-glass"] { launch(theme, ["-demoCanvas", "-canvasShown", "YES"]); open(); sleep(3); flick(); gone("\(theme) canvas, a flick"); open(); sleep(8); pull(); gone("\(theme) canvas left alone, a pull") } }

    // MARK: After something else

    /// One thing done in the player, then a flick.
    private func after(_ theme: String, _ what: String, _ act: () -> Void) {
        open()
        act()
        sleep(1)
        flick(); gone("\(theme) after \(what)")
    }

    private func afterEverything(_ theme: String) {
        launch(theme)
        let words = app.buttons["lyricsButton"], queue = app.buttons["queueButton"], sing = app.buttons["singButton"]
        after(theme, "lyrics") { words.tapHere(in: app); sleep(2); words.tapHere(in: app) }
        after(theme, "lyrics closed by the small cover") { words.tapHere(in: app); sleep(2); app.buttons["queueNow"].firstMatch.tap() }
        after(theme, "the queue") { queue.tapHere(in: app); sleep(2); queue.tapHere(in: app) }
        after(theme, "lyrics, then the queue") { words.tapHere(in: app); sleep(1); queue.tapHere(in: app); sleep(1); queue.tapHere(in: app) }
        after(theme, "lyrics twice, fast") { for _ in 0..<4 { words.tapHere(in: app) } }
        after(theme, "the speed bubble") { app.buttons["speedButton"].firstMatch.tap(); sleep(1); at(0.5, 0.25).tap() }
        after(theme, "a skip") { app.buttons["nextButton"].firstMatch.tap(); sleep(1); app.buttons["previousButton"].firstMatch.tap(); app.buttons["previousButton"].firstMatch.tap() }
        after(theme, "Karaoke") {
            words.tapHere(in: app)
            guard sing.waitForExistence(timeout: 6) else { return XCTFail("no Karaoke") }
            sing.tap(); sleep(3); words.tapHere(in: app)
        }
    }
    func testAfterEverything() { afterEverything("moving-glass") }

    func testAfterItsSide() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .phone, "an iPad has its own wide page")
        for theme in ["moving-glass", "midnight"] {
            launch(theme)
            after(theme, "its side") { XCUIDevice.shared.orientation = .landscapeLeft; sleep(2); XCUIDevice.shared.orientation = .portrait; sleep(2) }
            after(theme, "lyrics on its side") {
                XCUIDevice.shared.orientation = .landscapeLeft; sleep(2)
                app.buttons["lyricsButton"].firstMatch.tap(); sleep(1)
                XCUIDevice.shared.orientation = .portrait; sleep(2)
                if app.buttons["closeLyrics"].exists { app.buttons["closeLyrics"].tap() } else if app.buttons["queueNow"].firstMatch.exists { app.buttons["queueNow"].firstMatch.tap() }
            }
            open()
            XCUIDevice.shared.orientation = .landscapeLeft; sleep(2)
            flick(0.7, 0.2); gone("\(theme) on its side")
            XCUIDevice.shared.orientation = .portrait; sleep(2)
        }
    }

    /// Wherever the finger lands, and with the lists open inside.
    func testFromAnywhere() {
        for theme in ["moving-glass", "midnight"] {
            launch(theme)
            // Not from the timeline: held there, the song moves.
            for y in [0.09, 0.2, 0.45, 0.52] { open(); flick(0.35, y); gone("\(theme) from \(y)") }
            // Ones too short to count first, one after the other.
            open()
            for _ in 0..<4 { flick(0.5, 0.3, by: 34); usleep(200_000) }
            XCTAssertTrue(close.exists, "\(theme): a small one closed it")
            flick(); gone("\(theme) after small pulls")
        }
        launch("moving-glass")
        open(); app.buttons["queueButton"].tapHere(in: app); sleep(2); flick(0.5, 0.07, by: 260); gone("by the handle over the queue")
        open(); app.buttons["lyricsButton"].tapHere(in: app); sleep(2); flick(0.5, 0.07, by: 260); gone("by the handle over the words")
    }

    /// Closed any way, the app under it still answers, and the player opens
    /// again. Closed under a finger, it left the whole app deaf (iOS 18).
    func testItOpensAgainEveryTime() {
        launch("moving-glass")
        for n in 1...5 {
            for (button, name) in [("queueButton", "queue"), ("lyricsButton", "words"), ("", "cover")] {
                open()
                guard close.exists else { return XCTFail("round \(n), \(name): it doesn't open any more") }
                if !button.isEmpty { app.buttons[button].tapHere(in: app); sleep(1) }
                flick(0.5, 0.07, by: 260); gone("round \(n), by the handle over the \(name)")
            }
            open()
            guard close.exists else { return XCTFail("round \(n): it doesn't open any more") }
            pull(); gone("round \(n), a pull")
        }
    }

    func testProbeWays() {
        func say(_ what: String) {
            let text = app.staticTexts["probeState"].firstMatch
            print("WAYS \(what): close=\(close.exists) \(text.exists ? text.label : "no probe")")
        }
        let ways: [(String, [String])] = [("drag", []), ("tap", []), ("drag-nohold", ["-probeNoHold", "YES"]), ("timer", ["-probeTimer", "YES"]),
                                          ("timer-nohold", ["-probeTimer", "YES", "-probeNoHold", "YES"]), ("drag-fold", ["-probeFold", "YES"])]
        for (name, more) in ways {
            launch("moving-glass", more)
            open()
            app.buttons["queueButton"].tapHere(in: app); sleep(1)
            if name.hasPrefix("drag") { flick(0.5, 0.07, by: 260) } else if name == "tap" { at(0.5, 0.07).tap() } else { sleep(4) }
            sleep(3); say("\(name) closed")
            app.buttons["tab-Library"].firstMatch.tap(); sleep(1)
            say("\(name) RESULT tab=\(app.buttons["tab-Library"].firstMatch.isSelected)")
        }
    }

    func testProbeState() {
        launch("moving-glass")
        func say(_ what: String) {
            let text = app.staticTexts["probeState"].firstMatch
            print("PROBE \(what): \(text.exists ? text.label : "no probe") close=\(close.exists)")
        }
        for (button, name) in [("queueButton", "queue"), ("lyricsButton", "words"), ("", "cover")] {
            app.terminate(); launch("moving-glass"); say("\(name) fresh")
            open()
            if !button.isEmpty { app.buttons[button].tapHere(in: app); sleep(1) }
            flick(0.5, 0.07, by: 260); say("\(name) closing"); sleep(3); say("\(name) closed")
            for n in 1...3 {
                app.text("Queue song 1 with a fairly long title").firstMatch.tapMini(in: app); sleep(2); say("\(name) tap \(n)")
                if close.exists { break }
            }
            guard !close.exists else { continue }
            app.buttons["tab-Library"].firstMatch.tap(); sleep(1); say("\(name) other tab, selected=\(app.buttons["tab-Library"].firstMatch.isSelected)")
            app.buttons["miniPlay"].firstMatch.tap(); sleep(1); say("\(name) play tapped")
            app.text("Queue song 1 with a fairly long title").firstMatch.tapMini(in: app); sleep(2); say("\(name) last tap")
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); shot.name = "pull-probe-\(name)"; shot.lifetime = .keepAlways; add(shot)
        }
    }

    // MARK: Sheets

    func testSheetsOverThePlayer() {
        for theme in ["midnight", "moving-glass"] {
            launch(theme); open()
            let sheets: [(String, () -> Void, XCUIElement)] = [
                ("speed", { self.app.openSpeed() }, app.navigationBars["Playback speed"])]
            for (name, show, bar) in sheets {
                show(); sleep(1)
                let from = bar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
                from.press(forDuration: 0.02, thenDragTo: from.withOffset(CGVector(dx: 0, dy: app.frame.height * 0.7)), withVelocity: .fast, thenHoldForDuration: 0)
                gone("\(theme) \(name) sheet", bar)
                XCTAssertTrue(close.exists, "\(theme): the player went with the \(name) sheet")
            }
            if theme == "midnight" {
                app.buttons["queueButton"].tapHere(in: app); sleep(1)
                let bar = app.navigationBars["Queue"], from = bar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2))
                from.press(forDuration: 0.02, thenDragTo: from.withOffset(CGVector(dx: 0, dy: app.frame.height * 0.75)), withVelocity: .fast, thenHoldForDuration: 0)
                gone("queue sheet", bar)
            }
            flick(); gone("\(theme) after its sheets")
        }
    }
}
