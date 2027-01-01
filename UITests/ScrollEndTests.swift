import XCTest

/// Every page, list, menu and sheet ends at its last row: swiping up on and on
/// gives a little and stops, and the page comes to rest at its end. Before, each
/// swipe added to iOS's stretch until the page's top was under the clock with
/// nothing below. The app's hidden meter (`-meter`) says how far past its end
/// the page went.
final class ScrollEndTests: XCTestCase {
    private var app: XCUIApplication!
    private let miniTitle = "Queue song 1 with a fairly long title"
    /// The little give (28) and one step of a fast finger.
    /// Search went 33 for a moment while its big title folded; nobody sees 5.
    // A swipe over an iPad is longer, and gives a few points more.
    private var most: Int { UIDevice.current.userInterfaceIdiom == .pad ? 50 : 42 }

    override func setUp() {
        executionTimeAllowance = 600
        continueAfterFailure = true
        app = XCUIApplication()
    }

    private func launch(_ more: [String] = []) {
        app.terminate()
        app.launchArguments = ["-demo", "-demoArt", "-demoLyrics", "-demoPlaying", "-meter"] + more
        app.launch()
        XCTAssertTrue(app.buttons["tab-Home"].waitForExistence(timeout: 15))
    }

    /// Past its end now, and at the furthest.
    private func meter() -> (over: Int, furthest: Int)? {
        let words = app.staticTexts["scrollMeter"].firstMatch.label.split(separator: " ")
        guard words.count == 4, let over = Int(words[1]), let furthest = Int(words[3]) else { return nil }
        return (over, furthest)
    }

    private var place: String { app.descendants(matching: .any)["Song position"].firstMatch.value as? String ?? "" }

    /// `fits`: a page that may have nothing below; then it stands still.
    private func check(_ screen: String, fits: XCUIElement? = nil, file: StaticString = #filePath, line: UInt = #line) {
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.78))
        let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12))
        let stood = fits?.frame
        // To its end first; then again and again before it can settle.
        for _ in 0..<4 { app.swipeUp(velocity: .fast) }
        for _ in 0..<4 { from.press(forDuration: 0.01, thenDragTo: to, withVelocity: XCUIGestureVelocity(1800), thenHoldForDuration: 0) }
        from.press(forDuration: 0.01, thenDragTo: to, withVelocity: XCUIGestureVelocity(900), thenHoldForDuration: 0.3)
        sleep(2)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "end-\(screen)"; shot.lifetime = .keepAlways
        add(shot)
        guard let read = meter() else {
            if let fits, fits.exists, let stood, abs(fits.frame.minY - stood.minY) <= 1 { return }
            XCTFail("\(screen): nothing was scrolled", file: file, line: line); return
        }
        print("SCROLLEND \(screen): furthest \(read.furthest), at rest \(read.over)")
        XCTAssertLessThanOrEqual(read.furthest, most, "\(screen) could be pushed \(read.furthest) points past its end (\(app.staticTexts["scrollMeter"].firstMatch.value as? String ?? ""))", file: file, line: line)
        XCTAssertLessThanOrEqual(read.over, 1, "\(screen) stayed \(read.over) points past its end", file: file, line: line)
    }

    private func openNowPlaying() {
        let mini = app.text(miniTitle).firstMatch
        XCTAssertTrue(mini.waitForExistence(timeout: 10))
        mini.tapMini(in: app)
        XCTAssertTrue(app.buttons["closeNowPlaying"].waitForExistence(timeout: 8))
        sleep(1)
    }

    private func press(_ e: XCUIElement, _ what: String) -> Bool {
        // A row far down a list isn't there until the page is rolled to it.
        _ = e.waitForExistence(timeout: 4)
        app.scrollOn(to: e, pages: 8)
        guard e.exists else { XCTFail("no \(what)"); return false }
        e.tapHere(in: app)
        sleep(1)
        return true
    }

    func testTabsAndPages() {
        launch(); check("Home")
        app.buttons["tab-Library"].tap(); sleep(1); check("Library")
        launch(); app.buttons["tab-Library"].tap()
        if press(app.text("Playlist 1"), "playlist") { check("Playlist") }
        launch(); app.buttons["tab-Search"].tap(); sleep(1); check("Search")
        let field = app.searchFields.firstMatch
        if field.waitForExistence(timeout: 3) { field.tap(); field.typeText("demo\n"); sleep(2) }
        if press(app.text("Artist 1").firstMatch, "artist") { check("Artist") }
        launch()
        if press(app.buttons["topMusic"], "What you play most") { check("Most played") }
    }

    func testSettingsPages() {
        launch(); app.buttons["settingsButton"].tap(); sleep(1); check("Settings")
        for (id, name) in [("themesRow", "Themes"), ("appIconRow", "App icons"), ("Equalizer", "Equalizer"), ("Developer", "Developer"),
                           ("settings-nowPlaying", "Canvas and visualizer"), ("settings-sound", "Sound quality"), ("settings-storage", "Storage")] {
            launch(); app.buttons["settingsButton"].tap(); sleep(1)
            if press(app.buttons[id].firstMatch, name) { check(name) }
        }
    }

    /// Pictures of every pop-up, to look at; each has to open and close again.
    func testEveryPopUp() {
        for theme in ["ember-day", "studio-day", "photocopy", "cover"] {
            func open(_ id: String, _ name: String, then: ((XCUIApplication) -> Void)? = nil) {
                launch(["-demoArt", "-demoMix", "-demoPlaying", "-theme", theme]); openNowPlaying()
                // As a menu of iOS's it goes by its name alone.
                let button = id == "moreButton" ? app.buttons.matching(NSPredicate(format: "identifier == %@ OR label == 'More'", id)).firstMatch : app.buttons[id].firstMatch
                guard button.waitForExistence(timeout: 5) else { return XCTFail("\(theme): no \(name)") }
                button.tapHere(in: app); sleep(2)
                then?(app); sleep(1)
                picture("pop-\(theme)-\(name)")
            }
            open("moreButton", "menu")
            open("moreButton", "save") { app in
                let row = app.buttons["action-addToPlaylist"].firstMatch
                (row.waitForExistence(timeout: 3) ? row : app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Save in playlist'")).firstMatch).tapHere(in: app); sleep(1)
            }
            open("outputPicker", "devices")
            XCTAssertTrue(app.staticTexts["Play on"].exists, "\(theme): the devices didn't open")
            open("queueButton", "queue")
        }
    }

    func testMenusOverNowPlaying() {
        for (id, name) in [("moreButton", "Song menu"), ("speedButton", "Speed"), ("queueButton", "Queue"), ("outputPicker", "Devices")] {
            launch(); openNowPlaying()
            let button = app.buttons[id].firstMatch
            guard button.waitForExistence(timeout: 5) else { XCTFail("no \(name)"); continue }
            if id == "speedButton" { app.openSpeed() } else { button.tapHere(in: app) }
            sleep(2)
            check(name)
        }
    }

    /// The words roll by the app's own hand: pulled down again and again, the
    /// first line stays on the page.
    func testLyricsStopAtTheFirstLine() {
        launch(); openNowPlaying()
        app.text("Lyrics").firstMatch.tapHere(in: app)
        let first = app.staticTexts["Line 1 of the words being sung"].firstMatch
        XCTAssertTrue(app.buttons["closeLyrics"].waitForExistence(timeout: 8), "the lyrics didn't open")
        XCTAssertTrue(first.waitForExistence(timeout: 8))
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)), to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.88))
        for _ in 0..<4 { from.press(forDuration: 0.05, thenDragTo: to, withVelocity: 1200, thenHoldForDuration: 0) }
        picture("end-lyrics")
        XCTAssertTrue(app.buttons["closeLyrics"].exists, "the lyrics closed")
        XCTAssertLessThan(first.frame.minY, app.frame.height * 0.6, "the words were pulled off the page")
        XCTAssertGreaterThan(first.frame.minY, 0)
    }

    /// In every kind of theme, and over a Canvas.
    func testNowPlayingInEveryTheme() {
        for theme in ["midnight", "cover", "spotifast", "ember-day", "studio-night", "photocopy", "redblack", "glass", "disc"] {
            launch(["-theme", theme]); openNowPlaying()
            let was = place
            check("player-\(theme)", fits: app.descendants(matching: .any)["Song position"].firstMatch)
            XCTAssertEqual(place, was, "\(theme): scrolling moved the song")
            XCTAssertTrue(app.buttons["closeNowPlaying"].exists, "\(theme): Now Playing closed")
        }
        for theme in ["midnight", "photocopy"] {
            launch(["-theme", theme, "-demoCanvas", "-canvasShown", "YES"]); openNowPlaying(); sleep(3); check("canvas-\(theme)")
        }
    }

    func testTheThemeEditors() {
        launch(["-demoFresh", "-newThemeEditor", "YES", "-easyThemeMaker", "NO"])
        app.buttons["settingsButton"].tap(); sleep(1)
        guard press(app.buttons["themesRow"], "Themes"), press(app.buttons["newTheme"], "New theme") else { return }
        // Only its tray rolls, under the phone.
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: 0.9))
        for _ in 0..<8 { from.press(forDuration: 0.01, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -260)), withVelocity: XCUIGestureVelocity(1500), thenHoldForDuration: 0) }
        sleep(2)
        if let read = meter() {
            print("SCROLLEND editor: furthest \(read.furthest), at rest \(read.over)")
            XCTAssertLessThanOrEqual(read.furthest, most)
            XCTAssertLessThanOrEqual(read.over, 1)
        }
    }

    /// Pulling the other way still works: a page's top gives, and Now Playing closes.
    func testTheTopStillPulls() {
        launch(); openNowPlaying()
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12))
        from.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)), withVelocity: XCUIGestureVelocity(1200), thenHoldForDuration: 0)
        XCTAssertTrue(app.buttons["closeNowPlaying"].waitForNonExistence(timeout: 5), "Now Playing didn't close with a pull")
    }

    // MARK: The equalizer's own sounds

    private func type(_ name: String, then button: String) {
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "nowhere to type a name")
        field.tap()
        let old = (field.value as? String) ?? ""
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count + 2) + name)
        app.alerts.buttons[button].tap()
        sleep(1)
    }

    private func picture(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name; shot.lifetime = .keepAlways
        add(shot)
    }

    func testSoundsOfYourOwn() {
        launch(); openNowPlaying()
        app.openSpeed(); sleep(1)
        guard press(app.buttons["Equalizer"].firstMatch, "Equalizer") else { return }
        picture("eq-start")
        XCTAssertFalse(app.buttons["saveSound"].exists, "nothing to save yet")
        let rock = app.buttons["Rock"].firstMatch
        app.scrollOn(to: rock, pages: 3)
        rock.tapHere(in: app)
        XCTAssertTrue(rock.turnsSelected(), "Rock isn't marked")
        let bands = app.otherElements["eqBands"].sliders
        XCTAssertEqual(bands.element(boundBy: 0).value as? String, "5")
        picture("eq-rock")
        let last = app.buttons["Less treble"].firstMatch
        app.scrollOn(to: last, pages: 3)
        XCTAssertTrue(last.isHittable, "the last sound can't be reached")

        func move(_ band: Int, to spot: CGFloat) {
            let e = bands.element(boundBy: band)
            e.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.05, thenDragTo: e.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: spot)))
            usleep(500_000)
        }
        func save(_ name: String) {
            let button = app.buttons["saveSound"]
            XCTAssertTrue(button.waitForExistence(timeout: 3) && button.isHittable, "Save isn't in sight after moving a band")
            button.tapHere(in: app)
            type(name, then: "Save")
        }
        move(0, to: 0.1)
        save("Car")
        let car = app.buttons["ownSound-Car"]
        XCTAssertTrue(car.waitForExistence(timeout: 5), "Car wasn't saved")
        XCTAssertTrue(car.turnsSelected())
        picture("eq-own")
        move(9, to: 0.9)
        save("Headphones")
        let second = app.buttons["ownSound-Headphones"]
        XCTAssertTrue(second.waitForExistence(timeout: 5))
        let treble = bands.element(boundBy: 9).value as? String
        car.tapHere(in: app)
        XCTAssertTrue(car.turnsSelected(), "Car didn't come back")
        XCTAssertNotEqual(bands.element(boundBy: 9).value as? String, treble, "Car plays Headphones' sound")
        // Not onto the other one's name; then a new one.
        app.buttons["renameSound"].tapHere(in: app); type("headphones", then: "Rename")
        XCTAssertTrue(car.exists, "renamed onto another sound")
        app.buttons["renameSound"].tapHere(in: app); type("My car", then: "Rename")
        let renamed = app.buttons["ownSound-My car"]
        XCTAssertTrue(renamed.waitForExistence(timeout: 5), "not renamed")
        app.buttons["deleteSound"].tapHere(in: app)
        XCTAssertTrue(renamed.waitForNonExistence(timeout: 3), "not deleted")
        // The player behind the sheet shows the message too: a finger can only
        // reach the one on the sheet.
        picture("eq-deleted")
        guard let undo = app.buttons.matching(identifier: "toastUndo").allElementsBoundByIndex.last(where: \.isHittable) else { return XCTFail("no Undo to reach") }
        XCTAssertGreaterThan(undo.frame.midY, app.frame.midY, "that's the one behind the sheet")
        undo.tapHere(in: app)
        XCTAssertTrue(renamed.waitForExistence(timeout: 5), "Undo didn't bring it back")
        picture("eq-two-own")
    }
}
