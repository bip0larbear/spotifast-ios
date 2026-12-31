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
    /// At the top the finger rests a moment first: a quick one there pulls down
    /// Notification Center on the smallest iPhone, and it takes every tap after.
    private func byHandle(_ off: CGFloat = 0) {
        let from = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: app.frame.midX + 20, dy: close.frame.midY + off))
        from.press(forDuration: 0.25, thenDragTo: from.withOffset(CGVector(dx: 4, dy: 240)), withVelocity: 1200, thenHoldForDuration: 0)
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
    func testEveryThemeA() { everyTheme(["midnight", "cover", "spotifast", "ember-night", "ember-day", "studio-night", "studio-day", "photocopy", "redblack", "glass", "disc"]) }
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
        open(); app.buttons["queueButton"].tapHere(in: app); sleep(2); byHandle(); gone("by the handle over the queue")
        open(); app.buttons["lyricsButton"].tapHere(in: app); sleep(2); byHandle(); gone("by the handle over the words")
    }

    /// Closed any way, the player opens again.
    func testItOpensAgainEveryTime() {
        launch("moving-glass")
        for n in 1...5 {
            for (button, name) in [("queueButton", "queue"), ("lyricsButton", "words"), ("", "cover")] {
                open()
                guard close.exists else { return XCTFail("round \(n), \(name): it doesn't open any more") }
                if !button.isEmpty { app.buttons[button].tapHere(in: app); sleep(1) }
                byHandle(); gone("round \(n), by the handle over the \(name)")
            }
            open()
            guard close.exists else { return XCTFail("round \(n): it doesn't open any more") }
            pull(); gone("round \(n), a pull")
        }
    }

    /// A thumb rarely meets the handle itself: over it and a little under it
    /// count too, and the list under it stays where it is.
    func testAroundTheHandle() {
        launch("moving-glass")
        for button in ["queueButton", "lyricsButton"] {
            for off in [CGFloat(0), 12, 26] {
                open()
                guard close.exists else { return XCTFail("\(button) \(off): it doesn't open any more") }
                app.buttons[button].tapHere(in: app); sleep(1)
                byHandle(off)
                gone("\(button), \(Int(off)) from the handle")
            }
        }
    }

    /// The words between the times open their bubble; the song stays put.
    func testTheWordsBetweenTheTimes() {
        for theme in ["moving-glass", "midnight"] {
            launch(theme)
            open()
            let words = theme == "midnight" ? app.text("Lyrics").firstMatch : app.buttons["lyricsButton"]
            words.tapHere(in: app)
            let sing = app.buttons["singButton"]
            guard sing.waitForExistence(timeout: 8) else { XCTFail("\(theme): no Karaoke"); continue }
            sleep(1); sing.tap(); sleep(3)
            if theme == "midnight" { app.buttons["closeLyrics"].tapHere(in: app) } else { words.tapHere(in: app) }
            sleep(1)
            func second() -> Int {
                let parts = (app.descendants(matching: .any)["Song position"].firstMatch.value as? String ?? "").split(separator: ":").compactMap { Int($0) }
                return parts.reduce(0) { $0 * 60 + $1 }
            }
            for name in theme == "midnight" ? ["singWord"] : ["singWord", "speedButton"] {
                let word = app.buttons[name].firstMatch
                guard word.waitForExistence(timeout: 5) else { XCTFail("\(theme): no \(name)"); continue }
                let before = second()
                // Its upper part, toward the timeline.
                word.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.3)).tap()
                XCTAssertTrue(app.buttons["speedKaraoke"].firstMatch.waitForExistence(timeout: 5), "\(theme): \(name) opened nothing")
                let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); shot.name = "words-\(theme)-\(name)"; shot.lifetime = .keepAlways; add(shot)
                at(0.5, 0.12).tap(); sleep(1)
                XCTAssertLessThan(abs(second() - before), 15, "\(theme): \(name) moved the song")
            }
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); shot.name = "words-\(theme)"; shot.lifetime = .keepAlways; add(shot)
        }
    }

    // MARK: From the timeline

    /// The timeline that shows (a disc keeps a hidden flat one too).
    private var timeline: XCUIElement? {
        app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Song position'")).allElementsBoundByIndex.max { $0.frame.height < $1.frame.height }
    }
    private func position() -> Int {
        let parts = (timeline?.value as? String ?? "").split(separator: ":").compactMap { Int($0) }
        return parts.reduce(0) { $0 * 60 + $1 }
    }

    /// A swipe up or down that starts on it belongs to the page and leaves the
    /// song where it is; along it, or a tap, moves the song.
    private func fromTheTimeline(_ themes: [String]) {
        for theme in themes {
            launch(theme); open()
            guard let bar = timeline else { XCTFail("\(theme): no timeline"); continue }
            // The top of the ring; the middle of a flat one.
            let spot = CGVector(dx: 0.72, dy: 0.5)
            func from() -> XCUICoordinate { theme == "disc" ? bar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.03)) : bar.coordinate(withNormalizedOffset: spot) }
            func drag(_ x: CGFloat, _ y: CGFloat, _ speed: XCUIGestureVelocity) {
                let a = from(); a.press(forDuration: 0.02, thenDragTo: a.withOffset(CGVector(dx: x, dy: y)), withVelocity: speed, thenHoldForDuration: 0)
                sleep(1)
            }
            let before = position()
            drag(3, theme == "disc" ? -40 : -170, 900)
            XCTAssertLessThan(abs(position() - before), 12, "\(theme): a swipe up moved the song")
            app.terminate(); launch(theme); open()
            let again = position()
            // A low timeline has less than that under it: a finger stops at the edge.
            drag(-3, min(230, app.windows.firstMatch.frame.maxY - from().screenPoint.y - 14), 1500)
            gone("\(theme), down from the timeline")
            open()
            XCTAssertLessThan(abs(position() - again), 20, "\(theme): a swipe down moved the song")
            // Along it still moves the song: slowly, quickly, and with a tap.
            for (x, speed) in [(-60.0, 250.0), (-70, 1600)] {
                let was = position()
                drag(CGFloat(x), 0, XCUIGestureVelocity(speed))
                XCTAssertTrue(close.exists, "\(theme): a drag along closed the player")
                XCTAssertGreaterThan(abs(position() - was), 4, "\(theme): \(speed) along didn't move the song")
                drag(CGFloat(-x), 0, 250)
            }
            if theme != "ember-day", theme != "night-train" {
                bar.coordinate(withNormalizedOffset: theme == "disc" ? CGVector(dx: 0.5, dy: 0.03) : CGVector(dx: 0.12, dy: 0.5)).tap(); sleep(1)
                let there = position()
                XCTAssertTrue(theme == "disc" ? (60...95).contains(there) : (8...40).contains(there), "\(theme): a tap went to \(there)")
            }
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); shot.name = "timeline-\(theme)"; shot.lifetime = .keepAlways; add(shot)
        }
    }
    func testFromTheTimelineA() { fromTheTimeline(["midnight", "cover", "spotifast", "photocopy", "disc"]) }
    func testFromTheTimelineB() { fromTheTimeline(["moving-glass", "studio-day", "ember-day", "glass"]) }

    /// The microphone, off, is only a button: a swipe that starts on it turns nothing on.
    func testASwipeFromTheMicrophone() {
        launch("midnight"); open()
        app.text("Lyrics").firstMatch.tapHere(in: app)
        let sing = app.buttons["singButton"]
        guard sing.waitForExistence(timeout: 8) else { XCTFail("no Karaoke"); return }
        sleep(1)
        let from = sing.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        from.press(forDuration: 0.02, thenDragTo: from.withOffset(CGVector(dx: -4, dy: -160)), withVelocity: 1200, thenHoldForDuration: 0)
        sleep(1)
        XCTAssertEqual(sing.value as? String, "Off", "a swipe turned Karaoke on")
        sing.tap()
        XCTAssertTrue((sing.value as? String ?? "").hasPrefix("On"), "a tap doesn't")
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
