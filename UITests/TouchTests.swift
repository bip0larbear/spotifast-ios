import XCTest

/// Uses the app the way a thumb does, not the way code reads: taps next to
/// buttons, drags that start on a header, fast flicks, swipes on rows. Every
/// check here is a real test: if one breaks, the Screens run fails.
/// Runs with made-up data (`-demo`), so no Spotify account is needed.
final class TouchTests: XCTestCase {
    private var app: XCUIApplication!
    private let miniTitle = "Queue song 1 with a fairly long title"

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-demo"]
        app.launch()
        XCTAssertTrue(app.buttons["tab-Home"].waitForExistence(timeout: 10))
    }

    // MARK: Helpers

    private func openNowPlaying() {
        let mini = app.staticTexts[miniTitle].firstMatch
        XCTAssertTrue(mini.waitForExistence(timeout: 5), "mini player missing")
        mini.tap()
        XCTAssertTrue(app.buttons["closeNowPlaying"].waitForExistence(timeout: 5), "Now Playing didn't open")
    }

    /// A thumb pull: press at a point, then drag down fast.
    private func pullDown(from point: XCUICoordinate, by distance: CGFloat = 320, fast: Bool = true) {
        point.press(forDuration: 0.05, thenDragTo: point.withOffset(CGVector(dx: 0, dy: distance)),
                    withVelocity: fast ? .fast : .slow, thenHoldForDuration: 0)
    }

    private func screen(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
    }

    private func gone(_ element: XCUIElement, _ seconds: TimeInterval = 3) -> Bool {
        let wait = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element)
        return XCTWaiter().wait(for: [wait], timeout: seconds) == .completed
    }

    private func openLyrics() {
        openNowPlaying()
        let card = app.staticTexts["Lyrics"].firstMatch
        if !card.isHittable { app.swipeUp() }
        card.tap()
        XCTAssertTrue(app.buttons["closeLyrics"].waitForExistence(timeout: 5), "full lyrics didn't open")
    }

    // MARK: Full-screen lyrics (the owner: tapping by the chevron acted on the lyrics)

    func testLyricsChevronAndTheSpaceAroundItClose() {
        openLyrics()
        app.buttons["closeLyrics"].tap()
        XCTAssertTrue(gone(app.buttons["closeLyrics"]), "chevron didn't close lyrics")

        // A sloppy tap just right of the chevron, between it and the title.
        app.staticTexts["Lyrics"].firstMatch.tap()
        XCTAssertTrue(app.buttons["closeLyrics"].waitForExistence(timeout: 5))
        let chevron = app.buttons["closeLyrics"].frame
        // the owner's case: it must close, not act on the lyrics.
        screen(0, 0).withOffset(CGVector(dx: chevron.maxX + 6, dy: chevron.midY)).tap()
        XCTAssertTrue(gone(app.buttons["closeLyrics"]), "a tap just beside the chevron didn't close lyrics")
    }

    func testLyricsPullDownFromHeaderCloses() {
        openLyrics()
        let chevron = app.buttons["closeLyrics"].frame
        // Start the pull on the title area, like a thumb would.
        pullDown(from: screen(0.5, 0).withOffset(CGVector(dx: 0, dy: chevron.midY)))
        XCTAssertTrue(gone(app.buttons["closeLyrics"]), "pulling the lyrics header down didn't close it")
        XCTAssertTrue(app.buttons["closeNowPlaying"].exists, "should be back on Now Playing")
    }

    // MARK: Now Playing and queue close by pulling down

    func testNowPlayingPullDownCloses() {
        openNowPlaying()
        pullDown(from: screen(0.5, 0.25))
        XCTAssertTrue(gone(app.buttons["closeNowPlaying"]), "pulling Now Playing down didn't close it")
        XCTAssertTrue(app.staticTexts[miniTitle].firstMatch.exists)
    }

    func testNowPlayingChevronCloses() {
        openNowPlaying()
        app.buttons["closeNowPlaying"].tap()
        XCTAssertTrue(gone(app.buttons["closeNowPlaying"]))
    }

    func testQueueClosesByButtonAndByPull() {
        openNowPlaying()
        app.buttons["queueButton"].tap()
        let close = app.navigationBars["Queue"].buttons["Close"]
        XCTAssertTrue(close.waitForExistence(timeout: 5), "queue didn't open")
        close.tap()
        XCTAssertTrue(gone(app.navigationBars["Queue"]), "Close didn't close the queue")

        app.buttons["queueButton"].tap()
        XCTAssertTrue(app.navigationBars["Queue"].waitForExistence(timeout: 5))
        pullDown(from: app.navigationBars["Queue"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)), by: 500)
        XCTAssertTrue(gone(app.navigationBars["Queue"]), "pulling the queue down didn't close it")
    }

    func testQueueEditShowsOneDoneButton() {
        openNowPlaying()
        app.buttons["queueButton"].tap()
        let bar = app.navigationBars["Queue"]
        XCTAssertTrue(bar.waitForExistence(timeout: 5))
        bar.buttons["Edit"].tap()
        XCTAssertEqual(bar.buttons.matching(identifier: "Done").count, 1, "two Done buttons in edit mode")
        bar.buttons["Done"].tap()
        XCTAssertTrue(bar.buttons["Edit"].exists)
    }

    // MARK: Lists reach above the mini player

    func testLastLibraryRowCanBeTapped() {
        app.buttons["tab-Library"].tap()
        for _ in 0..<12 { app.swipeUp(velocity: .fast) }
        let last = app.staticTexts["Last playlist"]
        XCTAssertTrue(last.waitForExistence(timeout: 3))
        let mini = app.staticTexts[miniTitle].firstMatch
        XCTAssertLessThan(last.frame.maxY, mini.frame.minY, "last playlist is under the mini player")
        last.tap()
        XCTAssertTrue(app.staticTexts["Last playlist song 1 with a fairly long title"].waitForExistence(timeout: 5),
                      "tapping the last playlist didn't open it")
    }

    func testHomeBottomIsAboveMiniPlayer() {
        for _ in 0..<6 { app.swipeUp(velocity: .fast) }
        let mini = app.otherElements["miniPlayer"].firstMatch.frame
        let tabTop = app.buttons["tab-Home"].frame.minY
        let below = app.staticTexts.allElementsBoundByIndex.filter {
            $0.isHittable && !$0.label.isEmpty && !mini.contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY))
                && $0.frame.maxY > mini.minY + 4 && $0.frame.minY < tabTop
        }
        XCTAssertTrue(below.isEmpty, "Home content under the mini player: \(below.map(\.label))")
    }

    // MARK: Swipe a song right to queue it, then find it in the queue

    func testSwipeRightQueuesTheSong() {
        app.buttons["tab-Library"].tap()
        // Home and Library both have a "Playlist 2"; tap the visible one.
        app.staticTexts.matching(identifier: "Playlist 2").allElementsBoundByIndex.first { $0.isHittable }!.tap()
        let song = app.staticTexts["Playlist 2 song 3 with a fairly long title"]
        XCTAssertTrue(song.waitForExistence(timeout: 5))
        let start = song.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 220, dy: 4)), withVelocity: .default, thenHoldForDuration: 0.1)
        sleep(1)
        openNowPlaying()
        app.buttons["queueButton"].tap()
        XCTAssertTrue(app.navigationBars["Queue"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Playlist 2 song 3 with a fairly long title"].waitForExistence(timeout: 3),
                      "swiped song isn't in the queue")
    }

    // MARK: Speed sheet: own presets only, deletable, one Done

    func testPresetsSaveDeleteAndOneDone() {
        openNowPlaying()
        app.buttons["speedButton"].tap()
        XCTAssertTrue(app.buttons["Save as preset…"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Nightcore"].exists, "built-in presets should be gone")

        app.buttons["Save as preset…"].tap()
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        field.typeText("Mine")
        app.alerts.buttons["Save"].tap()
        let mine = app.staticTexts["Mine"]
        XCTAssertTrue(mine.waitForExistence(timeout: 3), "saved preset not listed")

        app.buttons["Edit"].tap()
        XCTAssertEqual(app.buttons.matching(identifier: "Done").count, 1, "two Done buttons in edit mode")
        app.buttons["Done"].tap()

        app.cells.containing(.staticText, identifier: "Mine").firstMatch.swipeLeft()
        XCTAssertTrue(app.buttons["Delete"].waitForExistence(timeout: 3), "swipe left on a preset shows no Delete")
        app.buttons["Delete"].tap()
        XCTAssertTrue(gone(mine), "preset couldn't be deleted")
    }

    // MARK: Output device shows like Spotify's

    func testMiniPlayerShowsOutputDevice() {
        let mini = app.otherElements["miniPlayer"].firstMatch
        XCTAssertTrue(mini.waitForExistence(timeout: 5))
        let device = mini.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Demo AirPods Pro'")).firstMatch
        XCTAssertTrue(device.exists, "mini player doesn't show the device")
    }
}
