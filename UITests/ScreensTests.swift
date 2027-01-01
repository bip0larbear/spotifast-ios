import XCTest

/// Walks every main screen with made-up data (`-demo`) and saves a screenshot
/// of each, at the top and scrolled to the bottom. The "Screens" workflow
/// runs this on a small and a large iPhone and uploads the pictures, so
/// layout problems (rows under the mini player, clipped text) can be seen.
/// It never fails on a missing button: it notes it in checks.txt and goes on.
final class ScreensTests: XCTestCase {
    private var app: XCUIApplication!
    private var notes: [String] = []
    private var count = 0

    override func setUp() {
        // The walk through every screen is one long test; 10 minutes, not the usual 7.
        executionTimeAllowance = 600
        continueAfterFailure = true
        app = XCUIApplication()
        app.launchArguments = ["-demo"]
        // The light-mode run sets SCREENS_THEME (via TEST_RUNNER_SCREENS_THEME).
        if let theme = ProcessInfo.processInfo.environment["SCREENS_THEME"], !theme.isEmpty {
            app.launchArguments += ["-theme", theme]
        }
        app.launch()
    }

    func testEveryScreen() {
        _ = app.buttons["tab-Home"].waitForExistence(timeout: 10)
        sleep(1)

        shot("home-top")
        scrollToBottom()
        shot("home-bottom")

        tap(app.buttons["tab-Library"], "Library tab")
        shot("library-top")
        scrollToBottom(times: 12)
        shot("library-bottom")
        let last = app.text("Last playlist")
        clearOfBar(last, "Library last row")
        if last.exists && last.isHittable {
            last.tap()
        } else {
            scrollToTop()
            tap(app.text("Playlist 1"), "Playlist 1")
        }
        sleep(1)
        shot("playlist-top")
        scrollToBottom(times: 10)
        shot("playlist-bottom")
        clearOfBar(app.text("Last playlist song 60 with a fairly long title"), "Playlist last song")
        back()

        scrollToTop()
        tap(app.buttons["Albums"], "Albums chip")
        sleep(1)
        shot("library-albums")
        tap(app.buttons["Playlists"], "Playlists chip")

        tap(app.buttons["tab-Search"], "Search tab")
        shot("search-empty")
        let field = app.searchFields.firstMatch
        if field.waitForExistence(timeout: 3) {
            field.tap()
            field.typeText("demo\n")
            sleep(2)
            shot("search-results")
            tap(app.buttons["Songs"].firstMatch, "Songs chip")
            sleep(1)
            scrollToBottom()
            shot("search-bottom")
            clearOfBar(app.text("Found song 10 with a fairly long title"), "Search last song")
        } else {
            note("Search: no search field")
        }

        tap(app.buttons["tab-Home"], "Home tab")
        let mini = app.text("Queue song 1 with a fairly long title").firstMatch
        XCTAssertTrue(mini.waitForExistence(timeout: 4), "no mini player")
        // Its middle may sit under the heart while the title slides along.
        mini.tapMini(in: app)
        sleep(1)
        shot("nowplaying")

        tap(app.buttons["speedButton"], "speed button")
        sleep(1)
        shot("speed-bubble")
        tap(app.buttons["speedMore"], "speed More")
        sleep(1)
        shot("speed-sheet")
        let eq = app.buttons["Equalizer"].firstMatch
        // Under the presets.
        app.scrollOn(to: eq, pages: 4)
        tap(eq, "Equalizer row")
        sleep(1)
        shot("equalizer")
        clearInside(app.otherElements["eqBands"], "Equalizer bands")
        for chip in ["Flat", "Bass boost", "Treble boost", "Vocal", "Loudness", "Late night"] {
            clearInside(app.buttons[chip].firstMatch, "Equalizer preset \(chip)")
        }
        tapBack("Equalizer back")
        sleep(1)
        tap(app.navigationBars["Playback speed"].buttons["Close"], "speed Close")
        // Let the sheet finish closing before the next tap; every later picture depends on it.
        if !gone(app.navigationBars["Playback speed"]) {
            note("FAIL speed sheet didn't close on the first Close tap")
            tap(app.navigationBars["Playback speed"].buttons["Close"], "speed Close again")
        }
        sleep(1)

        let lyricsCard = app.text("Lyrics").firstMatch
        _ = lyricsCard.waitForExistence(timeout: 4)
        // The card peeks at the bottom (scroll down for more), but its top
        // must be on screen with every theme, even on the smallest phone.
        XCTAssertLessThanOrEqual(lyricsCard.frame.minY + 40, app.frame.maxY,
                                 "Lyrics card is cut off at the bottom of Now Playing: \(lyricsCard.frame) on a \(app.frame.height) pt screen")
        tap(lyricsCard, "lyrics card")
        sleep(1)
        shot("lyrics")
        tap(app.buttons["closeLyrics"], "close lyrics")

        tap(app.buttons["queueButton"], "queue button")
        sleep(1)
        shot("queue-top")
        scrollToBottom(times: 10)
        shot("queue-bottom")
        tap(app.navigationBars["Queue"].buttons["Close"], "queue Close")

        tap(app.buttons["closeNowPlaying"], "close Now Playing")
        sleep(1)
        tap(app.buttons["settingsButton"], "settings button")
        sleep(1)
        shot("settings-top")
        tap(app.buttons["accountRow"], "Account row")
        sleep(1)
        shot("account-top")
        tapBack("Account back")
        for page in ["nowPlaying", "sound", "playback", "lyrics", "car", "devices", "siri", "storage"] {
            let row = app.buttons["settings-\(page)"]
            app.scrollOn(to: row, pages: 3)
            tap(row, "\(page) row")
            sleep(1)
            shot("settings-\(page)")
            tapBack("\(page) back")
        }
        for _ in 0..<3 where !app.buttons["themesRow"].isHittable { app.scrollBack() }
        tap(app.buttons["themesRow"], "Themes row")
        sleep(1)
        shot("themes-top")
        tap(app.buttons["newTheme"], "New theme")
        sleep(1)
        shot("theme-editor-top")
        tap(app.buttons["template-ember-night"], "Ember template")
        sleep(1)
        shot("theme-editor-template")
        scrollToBottom(times: 6)
        shot("theme-editor-bottom")
        tapBack("editor back")
        sleep(1)
        scrollToBottom(times: 4)
        shot("themes-bottom")
        tapBack("Themes back")
        scrollToBottom(times: 10)
        shot("settings-bottom")
        tap(app.buttons["developerRow"], "Developer row")
        sleep(1)
        shot("developer-top")

        let checks = XCTAttachment(string: notes.joined(separator: "\n"))
        checks.name = "\(device)-checks"
        checks.lifetime = .keepAlways
        add(checks)
    }

    // MARK: Helpers

    private var device: String {
        ProcessInfo.processInfo.environment["SIMULATOR_DEVICE_NAME"] ?? "iPhone"
    }

    private func shot(_ name: String) {
        count += 1
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "\(device)-\(String(format: "%02d", count))-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func note(_ text: String) { notes.append(text) }

    /// An element must sit fully on screen, left to right.
    private func clearInside(_ element: XCUIElement, _ what: String) {
        guard element.exists else { note("FAIL \(what): not found"); return }
        let screen = app.windows.firstMatch.frame
        let ok = element.frame.minX >= screen.minX - 1 && element.frame.maxX <= screen.maxX + 1
        note("\(ok ? "OK" : "FAIL") \(what): x \(Int(element.frame.minX))–\(Int(element.frame.maxX)) of \(Int(screen.width))")
    }

    /// After scrolling to the bottom, the last row must sit above the mini player
    /// (whose song title is known), or it can't really be tapped.
    private func clearOfBar(_ row: XCUIElement, _ what: String) {
        let mini = app.text("Queue song 1 with a fairly long title").firstMatch
        guard row.exists else { note("FAIL \(what): not found"); return }
        guard mini.exists else { note("\(what): no mini player to compare"); return }
        let clear = row.frame.maxY <= mini.frame.minY - 8
        note("\(clear ? "OK" : "FAIL") \(what): bottom \(Int(row.frame.maxY)), mini player top \(Int(mini.frame.minY))")
    }

    private func gone(_ element: XCUIElement, _ seconds: TimeInterval = 4) -> Bool {
        let wait = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element)
        return XCTWaiter().wait(for: [wait], timeout: seconds) == .completed
    }

    private func tap(_ element: XCUIElement, _ what: String) {
        if element.waitForExistence(timeout: 4) {
            element.tapHere(in: app)
        } else {
            note("Couldn't tap \(what) (exists \(element.exists))")
            // Every picture after a missed tap would show the wrong screen.
            XCTFail("Couldn't tap \(what)")
        }
    }

    /// The visible back button: a sheet's own bar, not a hidden one behind it.
    private func tapBack(_ what: String) {
        let backs = app.buttons.matching(identifier: "BackButton")
        _ = backs.firstMatch.waitForExistence(timeout: 4)
        if let visible = backs.allElementsBoundByIndex.last(where: { $0.isHittable }) {
            visible.tap()
        } else if let shown = backs.allElementsBoundByIndex.last(where: { $0.exists && $0.frame.minY > 0 }) {
            shown.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        } else {
            tap(app.navigationBars.buttons.firstMatch, what)
        }
    }

    private func scrollToBottom(times: Int = 6) {
        for _ in 0..<times { app.swipeUp(velocity: .fast) }
        sleep(1)
    }

    private func scrollToTop() {
        for _ in 0..<12 { app.swipeDown(velocity: .fast) }
        sleep(1)
    }

    private func back() {
        let button = app.navigationBars.buttons.element(boundBy: 0)
        if button.exists { button.tap() } else { note("No back button") }
        sleep(1)
    }
}
