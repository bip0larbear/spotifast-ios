import XCTest

/// Fast drags and heavy screens must not run the phone out of memory or keep
/// it busy. The app reports its own memory (as iOS counts it toward closing an
/// app) and CPU through a test-only label (`-meter`). Budgets are set for the
/// smallest iPhones the app runs on (3 GB of memory: iPhone XR, XS, SE 2nd
/// generation), with room to spare.
final class ResourceTests: XCTestCase {
    private var app: XCUIApplication!
    private let miniTitle = "Queue song 1 with a fairly long title"

    /// Most the app may use at any point, in MB.
    private let peakBudget = 250.0
    /// Most it may grow from doing the same thing a second time (a leak), in MB.
    private let leakBudget = 15.0
    /// CPU a moment after a fast drag stops: it must settle, not keep working.
    private let settledCPU = 35.0

    override func setUp() {
        executionTimeAllowance = 480
        continueAfterFailure = true
        app = XCUIApplication()
        app.launchArguments = ["-demo", "-meter"]
    }

    private func launch() {
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["tab-Home"].waitForExistence(timeout: 10))
    }

    // MARK: Reading the meter

    private func meter() -> (memory: Double, cpu: Double) {
        let label = app.staticTexts["resourceMeter"]
        guard label.waitForExistence(timeout: 3) else {
            XCTFail("no resource meter")
            return (0, 0)
        }
        let parts = label.label.split(separator: " ")
        guard parts.count == 4, let m = Double(parts[1]), let c = Double(parts[3]) else { return (0, 0) }
        return (m, c)
    }

    /// CPU once things should have calmed down: the lowest of a few readings.
    private func settled() -> Double {
        var lowest = Double.infinity
        for _ in 0..<4 { usleep(600_000); lowest = min(lowest, meter().cpu) }
        return lowest
    }

    private func report(_ what: String, _ before: Double, _ after: Double, cpu: Double) {
        print(String(format: "Resources %@: memory %.0f MB -> %.0f MB, CPU after %.0f%%", what, before, after, cpu))
    }

    private func checkAlive(_ what: String) {
        XCTAssertEqual(app.state, .runningForeground, "\(what): the app closed")
    }

    // MARK: The next song while the lyrics are open

    /// On a phone memory went from 230 MB to 3 GB for a moment as the next
    /// song began over open lyrics, and iOS closed the app. The peak counts,
    /// not what is left after.
    func testTheNextSongOverOpenLyrics() {
        for theme in ["moving-glass", "midnight"] {
            app.launchArguments = ["-demo", "-meter", "-demoArt", "-demoPlaying", "-demoLyrics", "-demoLate", "-demoAt", "180000", "-singLevel", "0", "-theme", theme]
            launch()
            func peak() -> Double { Double(app.staticTexts["resourceMeter"].value as? String ?? "") ?? 0 }
            app.text(miniTitle).firstMatch.tapMini(in: app)
            XCTAssertTrue(app.buttons["closeNowPlaying"].waitForExistence(timeout: 8))
            let shut = peak()
            let words = app.buttons["lyricsButton"], card = app.buttons["lyricsCard"]
            if words.exists { words.tap() } else { card.tapHere(in: app) }
            let sing = app.buttons["singButton"]
            XCTAssertTrue(sing.waitForExistence(timeout: 6), "\(theme): the lyrics don't open")
            sing.tap(); sleep(2)
            let before = peak()
            for _ in 0..<6 {
                let next = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'forward' OR label == 'Next' OR identifier == 'nextButton'")).allElementsBoundByIndex.first { $0.isHittable }
                XCTAssertNotNil(next, "\(theme): no way to the next song")
                next?.tap(); sleep(2)
            }
            let after = peak()
            print(String(format: "Resources %@ lyrics: peak %.0f MB shut, %.0f MB open, %.0f MB after six songs", theme, shut, before, after))
            checkAlive(theme)
            XCTAssertGreaterThan(before, 1, "no peak read")
            XCTAssertLessThan(after, before + 60, "\(theme): the next song's lyrics take far more memory for a moment")
        }
    }

    /// The same with the player open and a video behind it, on each kind of page.
    func testTheNextSongOverAVideo() {
        for (theme, video) in [("spotifast", true), ("midnight", true), ("ember-night", false), ("moving-glass", false)] {
            app.launchArguments = ["-demo", "-meter", "-demoArt", "-demoPlaying", "-demoLyrics", "-demoLate", "-demoAt", "180000", "-theme", theme] + (video ? ["-demoCanvas", "-canvasShown", "YES"] : [])
            launch()
            func peak() -> Double { Double(app.staticTexts["resourceMeter"].value as? String ?? "") ?? 0 }
            app.text(miniTitle).firstMatch.tapMini(in: app)
            XCTAssertTrue(app.buttons["closeNowPlaying"].waitForExistence(timeout: 8))
            sleep(3)
            let before = peak()
            for _ in 0..<8 {
                let next = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'forward' OR label == 'Next' OR identifier == 'nextButton'")).allElementsBoundByIndex.first { $0.isHittable }
                if let next { next.tap() } else {
                    // The uploads' page has none: a swipe does it.
                    app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.4)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.4)))
                }
                sleep(2)
            }
            XCTAssertFalse(app.text(miniTitle).exists, "\(theme): the songs never changed")
            let after = peak()
            print(String(format: "Resources %@ player: peak %.0f MB, %.0f MB after eight songs", theme, before, after))
            checkAlive(theme)
            XCTAssertGreaterThan(before, 1, "no peak read")
            XCTAssertLessThan(after, before + 80, "\(theme): the next song takes far more memory for a moment")
        }
    }

    // MARK: Fast speed drags

    func testFastSpeedDragsStayLight() {
        launch()
        app.text(miniTitle).firstMatch.tapMini(in: app)
        XCTAssertTrue(app.buttons["closeNowPlaying"].waitForExistence(timeout: 5))
        app.openSpeed()
        let slider = app.sliders["speedSlider"]
        XCTAssertTrue(slider.waitForExistence(timeout: 5), "no speed slider")
        sleep(1)
        let start = meter().memory
        var after = [Double]()
        for round in 0..<2 {
            for _ in 0..<15 {
                let left = slider.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.5))
                let right = slider.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5))
                left.press(forDuration: 0.01, thenDragTo: right, withVelocity: 3000, thenHoldForDuration: 0)
                right.press(forDuration: 0.01, thenDragTo: left, withVelocity: 3000, thenHoldForDuration: 0)
            }
            checkAlive("speed drags round \(round + 1)")
            after.append(meter().memory)
        }
        let cpu = settled()
        report("fast speed drags", start, after.last ?? 0, cpu: cpu)
        XCTAssertLessThan(after.max() ?? 0, peakBudget, "memory past the budget")
        XCTAssertLessThan((after.last ?? 0) - (after.first ?? 0), leakBudget, "memory kept growing with each round of drags")
        XCTAssertLessThan(cpu, settledCPU, "CPU stayed busy after the drags stopped")
        // Still answers: the sheet closes on the first tap.
        app.navigationBars["Playback speed"].buttons["Close"].tap()
        XCTAssertTrue(app.buttons["closeNowPlaying"].waitForExistence(timeout: 4), "the app stopped answering")
    }

    // MARK: Fast EQ drags

    func testFastEqualizerDragsStayLight() {
        launch()
        app.text(miniTitle).firstMatch.tapMini(in: app)
        XCTAssertTrue(app.buttons["closeNowPlaying"].waitForExistence(timeout: 5))
        app.openSpeed()
        sleep(1)
        let eq = app.buttons["Equalizer"].firstMatch
        app.scrollOn(to: eq, pages: 1)
        eq.tap()
        sleep(1)
        let bands = app.otherElements["eqBands"].sliders
        XCTAssertGreaterThan(bands.count, 0, "no equalizer sliders")
        let start = meter().memory
        var after = [Double]()
        for round in 0..<2 {
            for i in 0..<bands.count {
                let band = bands.element(boundBy: i)
                let top = band.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.03))
                let bottom = band.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.97))
                for _ in 0..<3 {
                    bottom.press(forDuration: 0.01, thenDragTo: top, withVelocity: 3000, thenHoldForDuration: 0)
                    top.press(forDuration: 0.01, thenDragTo: bottom, withVelocity: 3000, thenHoldForDuration: 0)
                }
            }
            checkAlive("equalizer drags round \(round + 1)")
            after.append(meter().memory)
        }
        let cpu = settled()
        report("fast equalizer drags", start, after.last ?? 0, cpu: cpu)
        XCTAssertLessThan(after.max() ?? 0, peakBudget, "memory past the budget")
        XCTAssertLessThan((after.last ?? 0) - (after.first ?? 0), leakBudget, "memory kept growing with each round of drags")
        XCTAssertLessThan(cpu, settledCPU, "CPU stayed busy after the drags stopped")
    }

    // MARK: A big library

    func testScrollingABigLikedSongsList() {
        launch()
        let liked = app.text("Liked Songs").firstMatch
        XCTAssertTrue(liked.waitForExistence(timeout: 5))
        liked.tapHere(in: app)
        sleep(2)
        let start = meter().memory
        var after = [Double]()
        for round in 0..<2 {
            for _ in 0..<12 { app.swipeUp(velocity: .fast) }
            for _ in 0..<12 { app.swipeDown(velocity: .fast) }
            checkAlive("Liked Songs scroll round \(round + 1)")
            after.append(meter().memory)
        }
        let cpu = settled()
        report("scrolling 600 Liked Songs", start, after.last ?? 0, cpu: cpu)
        XCTAssertLessThan(after.max() ?? 0, peakBudget, "memory past the budget")
        XCTAssertLessThan((after.last ?? 0) - (after.first ?? 0), leakBudget, "memory kept growing with each scroll")
        XCTAssertLessThan(cpu, settledCPU, "CPU stayed busy after scrolling stopped")
    }

    // MARK: Themes

    func testSwitchingThemes() {
        launch()
        app.buttons["settingsButton"].tap()
        app.buttons["themesRow"].tap()
        sleep(1)
        let start = meter().memory
        var after = [Double]()
        for round in 0..<2 {
            let tiles = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'theme-'"))
            for i in 0..<min(tiles.count, 12) {
                let tile = tiles.element(boundBy: i)
                if tile.exists, tile.isHittable { tile.tap() } else { app.scrollOn() }
            }
            for _ in 0..<4 { app.scrollBack() }
            checkAlive("theme switching round \(round + 1)")
            after.append(meter().memory)
        }
        let cpu = settled()
        report("switching themes", start, after.last ?? 0, cpu: cpu)
        XCTAssertLessThan(after.max() ?? 0, peakBudget, "memory past the budget")
        XCTAssertLessThan((after.last ?? 0) - (after.first ?? 0), leakBudget, "memory kept growing with each round of themes")
        XCTAssertLessThan(cpu, settledCPU, "CPU stayed busy after switching stopped")
    }

    // MARK: Playing a while

    /// Now Playing open for a minute: the Disc spin, the seek bar and lyrics
    /// timing all run. CPU must stay modest and memory flat.
    func testNowPlayingForAMinute() {
        launch()
        app.text(miniTitle).firstMatch.tapMini(in: app)
        XCTAssertTrue(app.buttons["closeNowPlaying"].waitForExistence(timeout: 5))
        sleep(2)
        let start = meter().memory
        var cpus = [Double]()
        for _ in 0..<12 { sleep(5); cpus.append(meter().cpu) }
        let end = meter().memory
        let average = cpus.reduce(0, +) / Double(max(1, cpus.count))
        print(String(format: "Resources Now Playing for a minute: memory %.0f MB -> %.0f MB, CPU average %.0f%%", start, end, average))
        checkAlive("a minute of Now Playing")
        XCTAssertLessThan(end, peakBudget, "memory past the budget")
        XCTAssertLessThan(end - start, leakBudget, "memory grew while just playing")
        XCTAssertLessThan(average, 60, "Now Playing keeps the CPU too busy")
    }
}
