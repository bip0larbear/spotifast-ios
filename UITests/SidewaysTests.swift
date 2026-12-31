import XCTest

/// Now Playing on a phone on its side: the cover on the left, one column on the
/// right, in every theme; every other page stays upright.
final class SidewaysTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() { executionTimeAllowance = 600; continueAfterFailure = true; app = XCUIApplication() }
    override func tearDown() { XCUIDevice.shared.orientation = .portrait }

    private func open(_ theme: String, _ more: [String] = []) throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .phone, "an iPad has its own wide page")
        XCUIDevice.shared.orientation = .portrait
        app.terminate()
        app.launchArguments = ["-demo", "-demoArt", "-demoPlaying", "-demoLyrics", "-demoAt", "52000", "-theme", theme, "-singLevel", "0"] + more
        app.launch()
        app.text("Queue song 1 with a fairly long title").firstMatch.tapMini(in: app)
        XCTAssertTrue(app.buttons["closeNowPlaying"].waitForExistence(timeout: 8))
        sleep(1)
    }

    private func turn(_ way: UIDeviceOrientation) { XCUIDevice.shared.orientation = way; sleep(2) }
    private var onSide: Bool { let f = app.windows.firstMatch.frame; return f.width > f.height }

    private func keep(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "side-" + name; shot.lifetime = .keepAlways; add(shot)
    }

    /// All of it on the screen, in the right half, and nothing over anything else.
    private func looksRight(_ what: String, open: Bool = false) {
        XCTAssertTrue(onSide, "\(what): the page didn't turn")
        let window = app.windows.firstMatch.frame
        let ids = ["lyricsButton", "outputPicker", "queueButton"] + ["previousButton", "playPause", "nextButton"] + (open ? [] : ["speedButton", "likeButton"])
        var frames: [(String, CGRect)] = []
        for id in ids {
            let b = app.buttons[id].firstMatch
            guard b.waitForExistence(timeout: 4) else { XCTFail("\(what): no \(id)"); continue }
            let f = b.frame
            XCTAssertTrue(window.contains(f), "\(what): \(id) is cut off (\(f) in \(window))")
            XCTAssertGreaterThan(f.midX, window.width * 0.4, "\(what): \(id) isn't in the column")
            frames.append((id, f))
        }
        for (i, a) in frames.enumerated() {
            for b in frames[(i + 1)...] where a.1.insetBy(dx: 8, dy: 8).intersects(b.1.insetBy(dx: 8, dy: 8)) { XCTFail("\(what): \(a.0) lies over \(b.0)") }
        }
        let cover = app.descendants(matching: .any)["nowPlayingCover"].firstMatch
        if cover.exists {
            XCTAssertLessThan(cover.frame.maxX, window.width * 0.5, "\(what): the cover isn't on the left")
            XCTAssertLessThan(abs(cover.frame.midY - window.midY), 6, "\(what): the cover isn't in the middle")
            // Its frame has the room the next cover slides in through, so it is wider and higher than what shows.
            XCTAssertTrue((0.25...0.5).contains(cover.frame.width / window.width), "\(what): the cover's size (\(cover.frame))")
        }
    }

    /// With the list open: pause is there, and more than one song to come.
    private func pausesInTheQueue(_ theme: String) {
        let play = app.buttons["playPause"].firstMatch, was = play.label
        play.tap(); sleep(1)
        XCTAssertNotEqual(play.label, was, "\(theme): can't pause with the queue open")
        play.tap()
        let last = app.text("Queue song 3 with a fairly long title").firstMatch
        XCTAssertTrue(last.exists && last.frame.maxY < app.buttons["queueButton"].firstMatch.frame.minY, "\(theme): only one song shows")
    }

    private func themes(_ list: [String]) throws {
        for theme in list {
            try open(theme)
            turn(.landscapeLeft)
            keep(theme)
            looksRight(theme)
            let play = app.buttons["playPause"].firstMatch, was = play.label
            play.tap()
            XCTAssertTrue(NSPredicate(format: "label != %@", was).evaluate(with: play) || play.label != was, "\(theme): play does nothing")
        }
    }

    func testEveryKindOfThemeA() throws { try themes(["moving-glass", "midnight", "ember-day"]) }
    func testEveryKindOfThemeB() throws { try themes(["cover", "spotifast", "glass", "pinned-up"]) }

    /// "…" really opens on every page, the app's sheet or iOS's menu.
    private func more(_ list: [String]) throws {
        for theme in list {
            try open(theme, ["-sideLooks", "YES"])
            turn(.landscapeLeft)
            sleep(1)
            // The posts on a feed behind the page have a … too.
            let own = app.buttons.matching(identifier: "moreButton")
            let more = (own.count > 0 ? own : app.buttons.matching(NSPredicate(format: "label == 'More'"))).allElementsBoundByIndex.last { app.windows.firstMatch.frame.contains($0.frame) && $0.frame.width > 20 }
            guard let more else { XCTFail("\(theme): no …"); continue }
            app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: more.frame.midX, dy: more.frame.midY)).tap()
            let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'action-' OR label BEGINSWITH 'Save in playlist' OR label BEGINSWITH 'Go to a'")).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 5), "\(theme): … doesn't open")
            keep("more-\(theme)")
        }
    }

    func testMoreOpensA() throws { try more(["ember-night", "studio-day", "photocopy", "redblack", "disc", "spotifast", "ticket-stub"]) }
    func testMoreOpensB() throws { try more(["notebook", "two-inks", "departures", "blueprint", "record-club", "arcade", "tape-deck", "studio-night"]) }

    /// The pages built round a thing: nothing cut off, nothing over anything else, and it plays.
    private func pages(_ list: [String]) throws {
        for theme in list {
            try open(theme, ["-sideLooks", "YES"])
            keep("own-\(theme)-up")
            turn(.landscapeLeft)
            sleep(1)
            keep("own-\(theme)")
            let window = app.windows.firstMatch.frame
            XCTAssertTrue(onSide, theme)
            var frames: [(String, CGRect)] = []
            let filled = ["disc", "ticket-stub"].contains(theme)
            if filled { XCTAssertTrue(app.buttons["sideWords"].firstMatch.waitForExistence(timeout: 5), "\(theme): the room under the title is empty") }
            for id in ["lyricsButton", "outputPicker", "queueButton", "previousButton", "playPause", "nextButton", "speedButton", "likeButton", "moreButton"] + (filled ? ["sideWords"] : []) {
                // As a menu it goes by its name alone.
                let menus = app.buttons.matching(NSPredicate(format: "identifier == %@ OR label == 'More'", id))
                let b = id == "moreButton" ? menus.allElementsBoundByIndex.first { $0.isHittable } ?? menus.firstMatch : app.buttons[id].firstMatch
                guard b.waitForExistence(timeout: 4) else { XCTFail("\(theme): no \(id)"); continue }
                XCTAssertTrue(window.contains(b.frame), "\(theme): \(id) is cut off (\(b.frame))")
                // iOS's own menu says no even where it opens; testMoreOpens taps it for real.
                if id != "moreButton" { XCTAssertTrue(b.isHittable, "\(theme): \(id) can't be touched") }
                frames.append((id, b.frame))
            }
            for (i, a) in frames.enumerated() {
                for b in frames[(i + 1)...] where a.1.insetBy(dx: 8, dy: 8).intersects(b.1.insetBy(dx: 8, dy: 8)) { XCTFail("\(theme): \(a.0) \(a.1) lies over \(b.0) \(b.1)") }
            }
            let play = app.buttons["playPause"].firstMatch, was = play.label
            play.tap(); sleep(1)
            XCTAssertNotEqual(play.label, was, "\(theme): play does nothing")
            play.tap()
            app.buttons["queueButton"].tap(); sleep(1)
            keep("own-\(theme)-queue")
            looksRight("\(theme) queue", open: true)
            pausesInTheQueue(theme)
            app.buttons["queueButton"].tap(); sleep(1)
            XCTAssertTrue(app.buttons["playPause"].firstMatch.isHittable, "\(theme): the page didn't come back")
        }
    }

    /// A song without words tells what comes next there; a tap opens the queue.
    func testNextSongWhereTheWordsWouldBe() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom != .phone, "an iPad has its own wide page")
        XCUIDevice.shared.orientation = .portrait
        app.launchArguments = ["-demo", "-demoArt", "-demoPlaying", "-theme", "disc"]
        app.launch()
        app.text("Queue song 1 with a fairly long title").firstMatch.tapMini(in: app)
        XCTAssertTrue(app.buttons["closeNowPlaying"].waitForExistence(timeout: 8))
        turn(.landscapeLeft)
        let next = app.buttons["sideWords"].firstMatch
        XCTAssertTrue(next.waitForExistence(timeout: 20), "nothing where the words would be")
        XCTAssertTrue(next.label.contains("Queue song 2"), next.label)
        keep("disc-next")
        next.tap()
        XCTAssertTrue(app.buttons["queueCrossfade"].waitForExistence(timeout: 5), "the queue didn't open")
    }

    /// Songs with a video on those pages: everything is still there to press.
    func testOwnPagesWithAVideo() throws {
        for theme in ["ember-night", "studio-night", "photocopy", "redblack", "disc"] {
            try open(theme, ["-demoCanvas", "-canvasShown", "YES"])
            turn(.landscapeLeft)
            sleep(1)
            keep("own-\(theme)-canvas")
            let window = app.windows.firstMatch.frame
            for id in ["lyricsButton", "outputPicker", "queueButton", "previousButton", "playPause", "nextButton", "likeButton"] {
                let b = app.buttons[id].firstMatch
                XCTAssertTrue(b.waitForExistence(timeout: 4) && window.contains(b.frame) && b.isHittable, "\(theme) with a video: \(id) can't be touched")
            }
        }
    }

    func testOwnPagesA() throws { try pages(["ember-night", "studio-day", "photocopy", "redblack"]) }
    func testOwnPagesB() throws { try pages(["disc", "spotifast", "ticket-stub", "notebook"]) }
    func testOwnPagesC() throws { try pages(["two-inks", "departures", "blueprint", "record-club"]) }
    func testOwnPagesD() throws { try pages(["studio-night", "arcade", "tape-deck", "ember-day"]) }

    /// History on the left, the queue on the right: a tap plays one.
    func testTheShelfPlaysWhatYouTap() throws {
        try open("spotifast", ["-sideLooks", "YES"])
        turn(.landscapeLeft)
        let next = app.buttons["shelf-next1"].firstMatch
        XCTAssertTrue(next.waitForExistence(timeout: 5), "no songs to come")
        XCTAssertTrue(app.buttons["shelf-heard7"].exists, "nothing heard before")
        let middle = app.windows.firstMatch.frame.midX
        XCTAssertEqual(app.buttons["nowPlayingCover"].firstMatch.frame.midX, middle, accuracy: 6, "the song playing isn't in the middle")
        // Looked at, not played: its name shows, and it goes back by itself.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.3)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.62, dy: 0.3)))
        sleep(1)
        keep("own-shelf-looking")
        let playing = app.buttons["shelfBack"]
        XCTAssertTrue(playing.exists && playing.label.contains("Queue song 1"), "it doesn't say what is playing")
        XCTAssertFalse(app.buttons["likeButton"].exists, "a like button for which song?")
        XCTAssertGreaterThan(abs(app.buttons["nowPlayingCover"].firstMatch.frame.midX - middle), 40, "the flick moved nothing")
        sleep(9)
        XCTAssertEqual(app.buttons["nowPlayingCover"].firstMatch.frame.midX, middle, accuracy: 6, "it didn't go back to the song playing")
        let said = next.label
        next.tap(); sleep(2)
        keep("own-shelf-tapped")
        let title = said.components(separatedBy: ", ").first ?? said
        XCTAssertTrue(app.text(title).firstMatch.waitForExistence(timeout: 5), "\(title) didn't play")
        XCTAssertEqual(app.buttons["nowPlayingCover"].firstMatch.frame.midX, middle, accuracy: 6, "the song tapped didn't come to the middle")
    }

    /// The queue, the words and Sing in the column, then upright again.
    func testQueueWordsAndSing() throws {
        for theme in ["moving-glass", "midnight"] {
            try open(theme)
            turn(.landscapeLeft)
            app.buttons["queueButton"].tap()
            sleep(1)
            keep("\(theme)-queue")
            looksRight("\(theme) queue", open: true)
            pausesInTheQueue(theme)
            XCTAssertTrue(app.buttons["queueShuffle"].isHittable && app.buttons["queueRepeat"].isHittable && app.buttons["queueCrossfade"].isHittable, "\(theme): no pills")
            XCTAssertTrue(app.text("Queue song 2 with a fairly long title").firstMatch.exists, "\(theme): no songs to come")
            app.buttons["lyricsButton"].tap()
            sleep(1)
            keep("\(theme)-words")
            looksRight("\(theme) words", open: true)
            let sing = app.buttons["singButton"]
            XCTAssertTrue(sing.waitForExistence(timeout: 5) && sing.isHittable, "\(theme): no Sing")
            sing.tap()
            // Time enough to be refused.
            sleep(4)
            XCTAssertEqual(sing.value as? String, "On, voice at 0%", "\(theme): Karaoke didn't start")
            let at = sing.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
            at.press(forDuration: 0.1, thenDragTo: at.withOffset(CGVector(dx: 0, dy: -40)), withVelocity: .slow, thenHoldForDuration: 0.5)
            keep("\(theme)-sing")
            XCTAssertNotEqual(sing.value as? String, "On, voice at 0%", "\(theme): the drag moved nothing")
            // Upright with the words open: they are still there.
            turn(.portrait)
            keep("\(theme)-words-up")
            XCTAssertFalse(onSide)
            XCTAssertTrue(app.buttons["singButton"].waitForExistence(timeout: 5), "\(theme): the words closed on turning up")
            // And on its side again, from the words over the whole page.
            turn(.landscapeRight)
            XCTAssertTrue(app.buttons["singButton"].waitForExistence(timeout: 5), "\(theme): the words closed on turning")
            looksRight("\(theme) words again", open: true)
            app.buttons["lyricsButton"].tap()
            sleep(1)
            looksRight("\(theme) after the words")
            // The same with the queue.
            app.buttons["queueButton"].tap()
            sleep(1)
            turn(.portrait)
            XCTAssertTrue(app.text("Queue song 2 with a fairly long title").firstMatch.waitForExistence(timeout: 5), "\(theme): the queue closed on turning up")
            keep("\(theme)-queue-up")
            turn(.landscapeLeft)
            XCTAssertTrue(app.buttons["queueCrossfade"].waitForExistence(timeout: 5), "\(theme): the queue closed on turning")
            looksRight("\(theme) queue again", open: true)
        }
    }

    func testCanvasHasTheCoversPlace() throws {
        for theme in ["midnight", "moving-glass"] {
            try open(theme, ["-demoCanvas", "-canvasShown", "YES"])
            turn(.landscapeLeft)
            sleep(1)
            keep("\(theme)-canvas")
            looksRight("\(theme) canvas")
            let video = app.descendants(matching: .any)["canvasArea"].firstMatch, window = app.windows.firstMatch.frame
            XCTAssertTrue(video.exists, "\(theme): no video")
            if video.exists { XCTAssertTrue(window.contains(video.frame.insetBy(dx: 20, dy: 0)) && video.frame.maxX < window.width * 0.5, "\(theme): the video isn't on the left (\(video.frame))") }
            app.buttons["lyricsButton"].tap()
            sleep(1)
            keep("\(theme)-canvas-words")
        }
    }

    /// Speed, a part to repeat and where it plays: sheets that fit, scroll and close.
    func testSheets() throws {
        try open("midnight")
        turn(.landscapeLeft)
        app.buttons["speedButton"].firstMatch.tap()
        XCTAssertTrue(app.buttons["speed-1.25"].waitForExistence(timeout: 5), "no speed bubble")
        sleep(1)
        keep("speed-bubble")
        XCTAssertTrue(app.buttons["speed-1.25"].isHittable && app.buttons["speedMore"].isHittable, "the bubble is cut off")
        app.buttons["speedMore"].tap()
        let bar = app.navigationBars["Playback speed"]
        XCTAssertTrue(bar.waitForExistence(timeout: 5))
        sleep(1)
        keep("speed")
        XCTAssertTrue(app.sliders["speedSlider"].isHittable, "the speed can't be reached")
        let part = app.text("Repeat a part").firstMatch
        app.scrollOn(to: part, pages: 6)
        XCTAssertTrue(part.isHittable, "no Repeat a part")
        part.tap()
        XCTAssertTrue(app.staticTexts["partFrom"].waitForExistence(timeout: 5))
        sleep(1)
        keep("part")
        for name in ["spanPlay", "spanNow", "partStop"] { XCTAssertTrue(app.buttons[name].isHittable, "\(name) can't be reached") }
        app.navigationBars["Repeat a part"].buttons.firstMatch.tap()
        XCTAssertTrue(bar.buttons["Close"].waitForExistence(timeout: 5))
        bar.buttons["Close"].tap()
        sleep(1)
        keep("part-pill")
        XCTAssertTrue(app.buttons["partPill"].isHittable, "nothing says a part repeats")
        app.buttons["outputPicker"].tap()
        sleep(1)
        keep("devices")
        let top = app.windows.firstMatch.frame.height
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98)))
        sleep(1)
        XCTAssertTrue(app.buttons["queueButton"].isHittable, "the devices can't be closed (\(top))")
    }

    /// Only Now Playing turns: closing it stands the app up, and other pages stay up.
    func testOnlyNowPlayingTurns() throws {
        for theme in ["midnight", "moving-glass"] {
            try open(theme)
            turn(.landscapeLeft)
            XCTAssertTrue(onSide, "\(theme): it doesn't turn")
            app.buttons["closeNowPlaying"].tap()
            sleep(2)
            keep("\(theme)-closed")
            XCTAssertFalse(onSide, "\(theme): the app stayed on its side")
            XCTAssertTrue(app.buttons["tab-Home"].isHittable)
            app.buttons["tab-Library"].tap()
            sleep(1)
            XCTAssertFalse(onSide, "\(theme): Library turned")
            // Opened with the phone still held that way.
            app.text("Queue song 1 with a fairly long title").firstMatch.tapMini(in: app)
            sleep(2)
            XCTAssertTrue(onSide, "\(theme): opened on its side, it stayed upright")
            // Pulled down, from the cover.
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.2))
            from.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.95)))
            sleep(2)
            XCTAssertFalse(onSide, "\(theme): still on its side after the pull")
            XCTAssertTrue(app.buttons["tab-Home"].isHittable, "\(theme): the pull didn't close it")
        }
    }
}
