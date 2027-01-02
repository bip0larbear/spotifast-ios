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
        app.launchArguments = ["-demo", "-demoFresh"]
        app.launch()
        XCTAssertTrue(app.buttons["tab-Home"].waitForExistence(timeout: 10))
    }

    // MARK: Helpers

    /// The new theme editor is off for everyone else.
    private func useNewEditor() {
        app.terminate()
        app.launchArguments += ["-newThemeEditor", "YES", "-easyThemeMaker", "NO", "-editorMoreOptions", "YES"]
        app.launch()
        XCTAssertTrue(app.buttons["tab-Home"].waitForExistence(timeout: 10))
    }

    private func openNowPlaying() {
        let mini = app.text(miniTitle).firstMatch
        XCTAssertTrue(mini.waitForExistence(timeout: 5), "mini player missing")
        mini.tapMini(in: app)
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

    private func gone(_ element: XCUIElement, _ seconds: TimeInterval = 5) -> Bool {
        let wait = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element)
        return XCTWaiter().wait(for: [wait], timeout: seconds) == .completed
    }

    private func openLyrics() {
        openNowPlaying()
        let card = app.text("Lyrics").firstMatch
        app.scrollOn(to: card, pages: 1)
        card.tap()
        XCTAssertTrue(app.buttons["closeLyrics"].waitForExistence(timeout: 5), "full lyrics didn't open")
    }

    // MARK: Full-screen lyrics (the owner: tapping by the chevron acted on the lyrics)

    func testLyricsChevronAndTheSpaceAroundItClose() {
        openLyrics()
        app.buttons["closeLyrics"].tap()
        XCTAssertTrue(gone(app.buttons["closeLyrics"]), "chevron didn't close lyrics")

        // A sloppy tap just right of the chevron, between it and the title.
        app.text("Lyrics").firstMatch.tap()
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
        XCTAssertTrue(app.text(miniTitle).firstMatch.exists)
    }

    /// A skip swipe on the cover whose thumb drifts down: it must skip (or do
    /// nothing), and Now Playing must end up fully open, never half pulled down.
    func testSkipSwipeThatDriftsDownLeavesNowPlayingClean() {
        openNowPlaying()
        let close = app.buttons["closeNowPlaying"]
        let before = close.frame
        for (dx, dy) in [(220.0, 90.0), (-220.0, 110.0), (160.0, 140.0)] {
            let cover = screen(0.5, 0.35)
            cover.press(forDuration: 0.05, thenDragTo: cover.withOffset(CGVector(dx: dx, dy: dy)),
                        withVelocity: .fast, thenHoldForDuration: 0)
            sleep(1)
            XCTAssertTrue(close.exists, "Now Playing closed on a sideways swipe (\(dx), \(dy))")
            XCTAssertEqual(close.frame.minY, before.minY, accuracy: 2, "Now Playing stuck part way down after (\(dx), \(dy))")
        }
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "nowplaying-after-skip-swipes"; shot.lifetime = .keepAlways
        add(shot)
    }

    /// Shuffle turns on AND off; repeat goes through all three and back.
    /// Each tap changes the state exactly once.
    func testShuffleAndRepeatTurnOnAndOff() {
        openNowPlaying()
        let shuffle = app.buttons["shuffleButton"], loop = app.buttons["repeatButton"]
        XCTAssertTrue(shuffle.waitForExistence(timeout: 5))
        let start = shuffle.value as? String
        for round in 1...3 {
            shuffle.tap(); usleep(400_000)
            XCTAssertNotEqual(shuffle.value as? String, start, "shuffle didn't change (round \(round))")
            shuffle.tap(); usleep(400_000)
            XCTAssertEqual(shuffle.value as? String, start, "shuffle didn't change back (round \(round))")
        }
        var seen: [String] = []
        for _ in 0..<3 {
            loop.tap(); usleep(400_000)
            seen.append(loop.value as? String ?? "")
        }
        XCTAssertEqual(Set(seen), ["Off", "All", "One"], "repeat should go through every state: \(seen)")
    }

    /// The owner: the playlist page's shuffle turned on but never off. It is a
    /// switch once its list plays, and Now Playing shows the same state.
    func testPlaylistShuffleTurnsOffAndMatchesNowPlaying() {
        app.buttons["tab-Library"].tap()
        let row = app.text("Playlist 1")
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tapHere(in: app)
        let shuffle = app.descendants(matching: .any).matching(identifier: "itemShuffleButton").firstMatch
        if !shuffle.waitForExistence(timeout: 10) {
            let shot = XCTAttachment(screenshot: app.screenshot()); shot.name = "playlist-shuffle-missing"; shot.lifetime = .keepAlways; add(shot)
            XCTFail("playlist shuffle button missing"); return
        }
        shuffle.tap(); usleep(600_000)
        XCTAssertEqual(shuffle.value as? String, "On", "shuffle play didn't turn shuffle on")
        for round in 1...2 {
            shuffle.tap(); usleep(400_000)
            XCTAssertEqual(shuffle.value as? String, "Off", "playlist shuffle didn't turn off (round \(round))")
            shuffle.tap(); usleep(400_000)
            XCTAssertEqual(shuffle.value as? String, "On", "playlist shuffle didn't turn back on (round \(round))")
        }
        shuffle.tap(); usleep(400_000)
        // Off here: Now Playing must agree, and a change there must show here.
        let mini = app.descendants(matching: .any)["miniPlayer"].firstMatch
        XCTAssertTrue(mini.waitForExistence(timeout: 5), "mini player missing")
        mini.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.5)).tap()
        let npShuffle = app.buttons["shuffleButton"]
        XCTAssertTrue(npShuffle.waitForExistence(timeout: 5), "Now Playing didn't open")
        XCTAssertEqual(npShuffle.value as? String, "Off", "Now Playing shows shuffle on after the playlist turned it off")
        npShuffle.tap(); usleep(400_000)
        app.buttons["closeNowPlaying"].tap()
        XCTAssertTrue(gone(app.buttons["closeNowPlaying"]))
        XCTAssertEqual(shuffle.value as? String, "On", "the playlist page didn't follow Now Playing's shuffle")
    }

    // MARK: Equalizer bands (a fast pull on a band, away from its knob, closed the sheet)

    /// Every band, from both ways in: grab it near its top or bottom end, well
    /// away from the knob, and pull fast the other way. The band must move and
    /// the sheet must stay.
    private func checkBandsHoldTheSheet(_ way: String) {
        let bands = app.otherElements["eqBands"]
        XCTAssertTrue(bands.waitForExistence(timeout: 5), "\(way): equalizer didn't open")
        let sliders = bands.sliders
        XCTAssertEqual(sliders.count, 10, "\(way): expected ten bands")
        for i in 0..<sliders.count {
            let band = sliders.element(boundBy: i)
            let before = band.value as? String
            let (from, to) = i % 2 == 0 ? (0.04, 0.96) : (0.96, 0.04)
            band.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: from))
                .press(forDuration: 0.01, thenDragTo: band.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: to)),
                       withVelocity: .fast, thenHoldForDuration: 0)
            usleep(400_000)
            XCTAssertTrue(bands.exists, "\(way): pulling band \(i + 1) closed the equalizer")
            XCTAssertNotEqual(band.value as? String, before, "\(way): band \(i + 1) didn't follow the drag")
        }
        // Back to flat for the next test.
        let flat = app.buttons["Flat"].firstMatch
        if flat.exists { flat.tap() }
    }

    func testEqualizerBandsHoldTheSheetFromNowPlaying() {
        openNowPlaying()
        app.openSpeed()
        let eq = app.buttons["Equalizer"].firstMatch
        // Under the presets: not listed until scrolled to.
        app.scrollOn(to: eq, pages: 4)
        XCTAssertTrue(eq.exists, "no Equalizer in the speed sheet")
        eq.tap()
        checkBandsHoldTheSheet("from Now Playing")
    }

    func testEqualizerBandsHoldTheSheetFromSettings() {
        app.buttons["settingsButton"].firstMatch.tap()
        let eq = app.buttons["Equalizer"].firstMatch
        XCTAssertTrue(eq.waitForExistence(timeout: 5), "no Equalizer in Settings")
        app.scrollOn(to: eq, pages: 4)
        eq.tap()
        checkBandsHoldTheSheet("from Settings")
    }

    /// Held down it's the song as it is; let go, the equalizer is back, and nothing set was lost.
    func testHoldToCompareTheEqualizer() {
        app.buttons["settingsButton"].firstMatch.tap()
        let eq = app.buttons["Equalizer"].firstMatch
        XCTAssertTrue(eq.waitForExistence(timeout: 5), "no Equalizer in Settings")
        app.scrollOn(to: eq, pages: 4)
        eq.tap()
        let hold = app.buttons["holdToCompare"], name = app.staticTexts["soundNow"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        app.buttons["Bass boost"].firstMatch.tap()
        XCTAssertTrue(hold.waitForExistence(timeout: 4), "nothing to compare with")
        let before = name.label
        hold.press(forDuration: 1.5)
        XCTAssertEqual(hold.value as? String, "With", "the sound stayed without the equalizer")
        XCTAssertEqual(name.label, before)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "hold-to-compare"; shot.lifetime = .keepAlways; add(shot)
        // Flat: nothing to compare.
        app.buttons["Flat"].firstMatch.tap()
        XCTAssertTrue(hold.waitForNonExistence(timeout: 4), "a button that does nothing")
    }

    /// The car's text and what a long name looks like with it.
    func testTheCarPageShowsALongName() {
        app.openSettings("car")
        let peek = app.descendants(matching: .any)["carPeek"].firstMatch
        XCTAssertTrue(peek.waitForExistence(timeout: 5), "no preview of the car's screen")
        XCTAssertTrue(peek.label.hasSuffix("…"), "the long name isn't cut: \(peek.label)")
    }

    func testNowPlayingChevronCloses() {
        openNowPlaying()
        app.buttons["closeNowPlaying"].tap()
        XCTAssertTrue(gone(app.buttons["closeNowPlaying"]))
    }

    /// No hidden gestures: every song that can be moved in the queue shows
    /// a drag handle, and a one-time tip says how to move and remove.
    func testQueueShowsDragHandlesAndATipOnce() {
        openNowPlaying()
        app.buttons["queueButton"].tap()
        let tip = app.descendants(matching: .any)["hint-queue"]
        XCTAssertTrue(tip.waitForExistence(timeout: 5), "no tip on how to move songs in the queue")
        let handles = app.images.matching(identifier: "dragHandle")
        XCTAssertGreaterThan(handles.count, 1, "queue rows have no drag handle")
        app.buttons["hintDismiss-queue"].tap()
        XCTAssertTrue(tip.waitForNonExistence(timeout: 3), "the tip didn't go away")
        app.navigationBars.buttons["Close"].tap()
        sleep(1)
        app.buttons["queueButton"].tap()
        XCTAssertTrue(app.images.matching(identifier: "dragHandle").firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(tip.exists, "the tip came back after it was dismissed")
    }

    /// The three lines move a song at once, without holding it first, in the
    /// queue's own page and inside Now Playing; and a message shows once.
    func testSongsMoveByTheirHandles() { movesByHandles("midnight") }
    func testSongsMoveByTheirHandlesInside() { movesByHandles("moving-glass") }

    /// Thrown rather than carried: let go the moment it is over the next row.
    func testAThrownSongLandsWhereItWasLetGo() {
        executionTimeAllowance = 480
        app.terminate()
        app.launchArguments += ["-theme", "moving-glass"]
        app.launch()
        openNowPlaying()
        app.buttons["queueButton"].tap()
        func song(_ n: Int) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Queue song \(n) ")).firstMatch }
        XCTAssertTrue(song(3).waitForExistence(timeout: 6))
        if app.buttons["hintDismiss-queue"].exists { app.buttons["hintDismiss-queue"].tap() }
        sleep(1)
        let two = song(2).frame, row = song(3).frame.midY - two.midY
        let grip = app.images.matching(identifier: "dragHandle").allElementsBoundByIndex.min { abs($0.frame.midY - two.midY) < abs($1.frame.midY - two.midY) }!.frame
        let from = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: grip.midX, dy: two.midY))
        var missed: [Int] = []
        for go in 1...8 {
            let was = song(2).frame.minY < song(3).frame.minY
            from.press(forDuration: 0, thenDragTo: from.withOffset(CGVector(dx: 0, dy: row * 1.1)), withVelocity: 1500, thenHoldForDuration: 0)
            for _ in 0..<12 where (song(2).frame.minY < song(3).frame.minY) == was { usleep(300_000) }
            if (song(2).frame.minY < song(3).frame.minY) == was { missed.append(go) }
        }
        XCTAssertEqual(missed, [], "thrown songs that stayed where they were")
    }

    private func movesByHandles(_ theme: String) {
        executionTimeAllowance = 420
        do {
            app.terminate()
            app.launchArguments += ["-theme", theme]
            app.launch()
            openNowPlaying()
            app.buttons["queueButton"].tap()
            func song(_ n: Int) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Queue song \(n) ")).firstMatch }
            func handle(_ n: Int) -> XCUICoordinate {
                let y = song(n).frame.midY
                let all = app.images.matching(identifier: "dragHandle").allElementsBoundByIndex
                let mine = all.min { abs($0.frame.midY - y) < abs($1.frame.midY - y) }
                return app.place(of: mine ?? all[0])
            }
            XCTAssertTrue(song(3).waitForExistence(timeout: 6), theme)
            if app.buttons["hintDismiss-queue"].exists { app.buttons["hintDismiss-queue"].tap() }
            // Clear of the foot, where a held row makes the list roll.
            let start = app.place(of: song(2))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -min(170, max(60, song(2).frame.minY - app.frame.height * 0.3)))), withVelocity: 200, thenHoldForDuration: 0.4)
            sleep(1)
            keep("move-\(theme)-before")
            let row = song(3).frame.midY - song(2).frame.midY
            // What it looks like on the way.
            let from = handle(2)
            for time in 1...6 {
                DispatchQueue.global().asyncAfter(deadline: .now() + 1.5 + Double(time) * 0.8) {
                    let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
                    shot.name = "move-\(theme)-moving-\(time)"; shot.lifetime = .keepAlways
                    DispatchQueue.main.async { self.add(shot) }
                }
            }
            from.press(forDuration: 0.02, thenDragTo: from.withOffset(CGVector(dx: 0, dy: row * 1.1)), withVelocity: 60, thenHoldForDuration: 1.5)
            keep("move-\(theme)-let-go")
            sleep(1)
            guard song(2).exists, song(3).exists else { return XCTFail("\(theme): the list rolled away") }
            XCTAssertLessThan(song(3).frame.minY, song(2).frame.minY, "\(theme): the handle didn't move the song")
            // Every time, not now and then.
            for go in 1...4 {
                let was = song(2).frame.minY < song(3).frame.minY
                let upper = handle(was ? 2 : 3)
                upper.press(forDuration: 0.02, thenDragTo: upper.withOffset(CGVector(dx: 0, dy: row * 1.1)), withVelocity: go % 2 == 0 ? 60 : 400, thenHoldForDuration: 0.3)
                // A slow phone takes a while to say where its rows are now.
                for _ in 0..<12 where (song(2).frame.minY < song(3).frame.minY) == was { usleep(500_000) }
                XCTAssertNotEqual(song(2).frame.minY < song(3).frame.minY, was, "\(theme): drag \(go) did nothing")
            }
            // Clear of the bar at the foot.
            let lower = app.place(of: song(4))
            lower.press(forDuration: 0.05, thenDragTo: lower.withOffset(CGVector(dx: 0, dy: -min(150, max(40, song(4).frame.minY - app.frame.height * 0.3)))), withVelocity: 200, thenHoldForDuration: 0.4)
            sleep(1)
            // Up again, quickly, among the songs of the playlist.
            let four = song(4).frame.midY
            let low = handle(5)
            low.press(forDuration: 0.02, thenDragTo: low.withOffset(CGVector(dx: 0, dy: four - song(5).frame.midY - 6)), withVelocity: .default, thenHoldForDuration: 0.2)
            for _ in 0..<12 where song(5).frame.minY > song(4).frame.minY { usleep(500_000) }
            XCTAssertLessThan(song(5).frame.minY, song(4).frame.minY, "\(theme): not up again")
            XCTAssertTrue(app.buttons["closeNowPlaying"].exists || app.navigationBars.buttons["Close"].exists, "\(theme): the drag closed the page")
            keep("move-\(theme)-after")
            // A tap on the lines isn't a tap on the song.
            handle(4).tap()
            sleep(1)
            XCTAssertTrue(song(4).exists && song(5).frame.minY < song(4).frame.minY, "\(theme): the handle played the song")
            // Beside the lines the list still scrolls.
            let low3 = song(6).frame.minY
            app.place(of: song(6)).press(forDuration: 0.05, thenDragTo: app.place(of: song(6)).withOffset(CGVector(dx: 0, dy: -90)))
            sleep(1)
            if song(6).exists { XCTAssertLessThan(song(6).frame.minY, low3 - 20, "\(theme): the list doesn't scroll") }
            if app.buttons["queueCrossfade"].isHittable {
                app.buttons["queueCrossfade"].tap()
                XCTAssertTrue(app.descendants(matching: .any)["toast"].firstMatch.waitForExistence(timeout: 2), "\(theme): no message")
                // None when a slow phone took so long that it has faded.
                XCTAssertLessThanOrEqual(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Crossfade on'")).count, 1, "\(theme): the message is there twice")
            }
        }
    }

    /// An artist's name opens the artist: on an album page, the name under
    /// the title.
    func testAlbumHeaderArtistOpensTheArtist() {
        openNowPlaying()
        let more = app.buttons["moreButton"]
        XCTAssertTrue(more.waitForExistence(timeout: 5))
        more.tap()
        let album = app.buttons["action-goToAlbum"]
        XCTAssertTrue(album.waitForExistence(timeout: 3), "no Go to album")
        album.tap()
        let artist = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'albumArtist-'")).firstMatch
        XCTAssertTrue(artist.waitForExistence(timeout: 8), "the album header's artist name isn't a link")
        let name = artist.label
        artist.tap()
        XCTAssertTrue(artist.waitForNonExistence(timeout: 5), "tapping the artist didn't leave the album page")
        XCTAssertTrue(app.staticTexts[name].waitForExistence(timeout: 5), "the artist's page didn't open")
        XCTAssertTrue(app.navigationBars.buttons.firstMatch.waitForExistence(timeout: 3), "no way back to the album")
    }

    /// The output button opens one list: this iPhone's outputs, then your
    /// Spotify devices; picking one hands the song over at once (no extra
    /// tap) and pauses here.
    func testOutputButtonListsPhoneAndSpotifyDevices() {
        openNowPlaying()
        // The device's name is there whole, not as "…".
        // On its button: beside the picture, or under it where there's no room.
        let button = app.buttons["outputPicker"]
        XCTAssertTrue(button.waitForExistence(timeout: 5), "no output button")
        XCTAssertEqual(app.buttons.matching(identifier: "outputPicker").count, 1, "the device is there twice")
        XCTAssertGreaterThan(button.frame.width, 84, "the device's name is cut off")
        button.tap()
        XCTAssertTrue(app.descendants(matching: .any)["phoneOutputs"].waitForExistence(timeout: 5), "no Bluetooth/AirPlay choice for this iPhone")
        let pc = app.buttons["device-demopc"]
        XCTAssertTrue(pc.waitForExistence(timeout: 5), "Spotify devices aren't listed")
        pc.tap()
        XCTAssertFalse(app.buttons["Play on Demo PC"].waitForExistence(timeout: 1), "picking a device asked first; it should just switch")
        XCTAssertTrue(app.text("Playing on Demo PC").firstMatch.waitForExistence(timeout: 5), "no word that it moved")
        // Now Playing turns into the PC's remote, which only shows once this phone stopped.
        XCTAssertTrue(app.buttons["remoteContinueHere"].waitForExistence(timeout: 5), "Spotifast kept playing after handing over")
    }

    /// Another device playing shows in Spotifast's own screens, as Spotify's
    /// remote: the mini player names the device, Now Playing keeps the
    /// theme's page (lyrics, save, shuffle, queue) and adds the device's
    /// volume and Continue here, without speed.
    func testAnotherDevicesPlaybackShowsLive() {
        app.terminate()
        app.launchArguments = ["-demo", "-demoElsewhere"]
        app.launch()
        let mini = app.descendants(matching: .any)["miniElsewhere"]
        XCTAssertTrue(mini.waitForExistence(timeout: 10), "the mini player doesn't say the PC is playing")
        XCTAssertTrue(app.descendants(matching: .any)["Playing on Demo PC"].exists, "the device isn't named")
        app.descendants(matching: .any)["miniPlayer"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).tap()
        XCTAssertTrue(app.buttons["remoteContinueHere"].waitForExistence(timeout: 5), "no Continue here on Now Playing")
        XCTAssertTrue(app.sliders["remoteVolume"].exists, "no volume for the PC")
        XCTAssertFalse(app.buttons["speedButton"].exists, "speed can't work on the PC; it should be hidden")
        XCTAssertTrue(app.descendants(matching: .any)["lyricsCard"].exists || app.descendants(matching: .any)["liveLyric"].exists
                      || app.buttons.matching(NSPredicate(format: "label CONTAINS 'Lyrics'")).count > 0, "no lyrics while it plays on the PC")
    }

    /// A list that never arrives says so and offers Try again, instead of
    /// spinning with no way out; Try again then loads it.
    func testAStuckListOffersTryAgain() {
        app.terminate()
        app.launchArguments = ["-demo", "-demoStuck"]
        app.launch()
        app.buttons["tab-Library"].tap()
        let liked = app.text("Liked Songs").firstMatch
        XCTAssertTrue(liked.waitForExistence(timeout: 5))
        liked.tap()
        let retry = app.buttons["loadingRetry"]
        XCTAssertTrue(retry.waitForExistence(timeout: 15), "the list spins with no way out")
        // On a small iPhone it can sit behind the mini player: scroll to it.
        for _ in 0..<3 where !retry.isHittable { app.swipeUp(); sleep(1) }
        retry.tapHere(in: app)
        for _ in 0..<2 where !app.text("Liked Songs song 1 with a fairly long title").firstMatch.exists { sleep(1) }
        XCTAssertTrue(app.text("Liked Songs song 1 with a fairly long title").firstMatch.waitForExistence(timeout: 8), "Try again didn't load it")
    }

    /// Settings, Themes and the queue showed a few rows in a small card on an iPad,
    /// and the words called it an iPhone.
    func testAnIPadUsesItsRoomAndItsName() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "for an iPad")
        func roomy(_ bar: String) {
            let top = app.navigationBars[bar]
            XCTAssertTrue(top.waitForExistence(timeout: 5), "\(bar) didn't open")
            sleep(1)
            XCTAssertGreaterThan(top.frame.width, app.frame.width * 0.8, "\(bar) is in a small card")
            XCTAssertLessThan(top.frame.minY, app.frame.height * 0.15, "\(bar) starts far down")
            let named = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'your iPhone' OR label CONTAINS 'this iPhone' OR label CONTAINS 'this phone'"))
            XCTAssertEqual(named.count, 0, "\(bar) calls an iPad a phone: \(named.firstMatch.exists ? named.firstMatch.label : "")")
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = "pad-\(bar)"; shot.lifetime = .keepAlways; add(shot)
        }
        app.buttons["settingsButton"].tap()
        roomy("Settings")
        app.buttons["themesRow"].tap()
        roomy("Themes")
        app.navigationBars["Themes"].buttons.firstMatch.tap()
        app.buttons["Done"].tap()
        openNowPlaying()
        app.buttons["queueButton"].tap()
        roomy("Queue")
    }

    /// Sound quality is picked in Settings, for cellular on its own.
    func testSoundQualityCanBePicked() {
        app.openSettings("sound")
        let cellular = app.descendants(matching: .any)["qualityCellular"].firstMatch
        // Clear of the top bar: a row under it counts as hittable, and the
        // tap lands on Done.
        let screen = app.frame
        // On an iPad Settings is a card in the middle: drag on it, not beside it.
        let edge = (app.navigationBars["Sound quality"].frame.minX + 19) / screen.width
        for _ in 0..<10 {
            let y = cellular.exists ? cellular.frame.midY : screen.maxY
            // On a page of its own it is there from the start.
            if cellular.exists, cellular.isHittable { break }
            // The card ends above the foot of an iPad: a tap under it closes it.
            if y > screen.height * 0.25, y < screen.height * 0.7 { break }
            let up = y >= screen.height * 0.7
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: edge, dy: up ? 0.7 : 0.4))
            from.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: edge, dy: up ? 0.4 : 0.7)),
                       withVelocity: .slow, thenHoldForDuration: 0.1)
        }
        XCTAssertTrue(cellular.waitForExistence(timeout: 3), "no quality to pick for cellular")
        // The value at the end of the row opens the menu.
        cellular.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        sleep(1)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "quality-menu"; shot.lifetime = .keepAlways; add(shot)
        let high = app.buttons["High (160 kbps)"].firstMatch
        XCTAssertTrue(high.waitForExistence(timeout: 5), "the menu didn't open")
        high.tap()
        sleep(1)
        XCTAssertTrue(app.text("High (160 kbps)").firstMatch.exists || high.exists, "the pick isn't shown")
        XCTAssertTrue(app.text("Very high (320 kbps)").firstMatch.exists || app.buttons["Very high (320 kbps)"].exists, "Wi-Fi changed with it")
    }

    /// The day log can be shared from Settings.
    func testTheDayLogCanBeShared() {
        app.buttons["settingsButton"].tap()
        let developer = app.buttons["developerRow"]
        app.scrollOn(to: developer, pages: 12)
        developer.tapHere(in: app)
        let share = app.descendants(matching: .any)["shareLog"].firstMatch
        XCTAssertTrue(share.waitForExistence(timeout: 5), "Developer didn't open")
        XCTAssertTrue(share.exists && share.isHittable, "no way to share the log")
    }

    /// Search shows the best match first with a few of each kind, "See all"
    /// opens the rest, and one recent search can be forgotten.
    /// Before you type there's something to tap, and it searches at once.
    func testSearchStartsFromWhatYouPlayed() {
        app.buttons["tab-Search"].tap()
        let names = app.descendants(matching: .any)["playedArtists"].firstMatch
        XCTAssertTrue(names.waitForExistence(timeout: 8), "an empty page")
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "search-start"; shot.lifetime = .keepAlways; add(shot)
        names.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["Songs"].firstMatch.waitForExistence(timeout: 10), "a name didn't search")
    }

    func testSearchShowsTheTopResultAndForgetsOne() {
        app.buttons["tab-Search"].tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("artist 1\n")
        XCTAssertTrue(app.text("Top result").waitForExistence(timeout: 5), "no top result")
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "search-top"; shot.lifetime = .keepAlways; add(shot)
        let all = app.buttons["all-Songs"]
        XCTAssertTrue(all.exists, "no way to see every song")
        all.tapHere(in: app)
        XCTAssertTrue(app.text("Found song 7 with a fairly long title").waitForExistence(timeout: 5), "See all didn't show the rest")
        // Empty the field: the search is in Recent searches, then gone.
        field.tap()
        if app.buttons["Clear text"].exists { app.buttons["Clear text"].tap() }
        let forget = app.buttons["forget-artist 1"]
        XCTAssertTrue(forget.waitForExistence(timeout: 5), "no way to forget one search")
        forget.tap()
        XCTAssertTrue(forget.waitForNonExistence(timeout: 3), "it's still there")
    }

    /// Library as a grid opens the same pages, stays that way, and goes back.
    func testLibraryShowsAGrid() {
        app.buttons["tab-Library"].tap()
        let layout = app.buttons["libraryLayout"]
        XCTAssertTrue(layout.waitForExistence(timeout: 5), "no grid button")
        if app.buttons["cell-demolist1"].exists { layout.tap() }
        layout.tap()
        let cell = app.buttons["cell-demolist1"]
        XCTAssertTrue(cell.waitForExistence(timeout: 5), "no grid")
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "library-grid"; shot.lifetime = .keepAlways; add(shot)
        XCTAssertLessThan(cell.frame.width, app.frame.width / 2, "one cover across isn't a grid")
        cell.tap()
        XCTAssertTrue(app.buttons["itemPlayButton"].waitForExistence(timeout: 5), "a grid cover doesn't open its page")
        app.buttons["tab-Library"].tap()
        XCTAssertTrue(layout.waitForExistence(timeout: 5))
        layout.tap()
        XCTAssertTrue(cell.waitForNonExistence(timeout: 5), "the list didn't come back")
    }

    /// A playlist sorts from the button in its header, and stays that way.
    func testAPlaylistKeepsTheOrderPicked() {
        app.buttons["tab-Library"].tap()
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Playlist 1'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        let sort = app.buttons["itemSort"]
        XCTAssertTrue(sort.waitForExistence(timeout: 5), "no sort button")
        for name in ["Longest first", "Playlist order"] {
            sort.tap()
            let choice = app.buttons[name]
            XCTAssertTrue(choice.waitForExistence(timeout: 5), "\(name) isn't offered")
            choice.tap()
            let set = expectation(for: NSPredicate(format: "value == %@", name), evaluatedWith: sort)
            wait(for: [set], timeout: 5)
            if name == "Longest first" {
                let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
                shot.name = "playlist-sorted"; shot.lifetime = .keepAlways; add(shot)
            }
        }
    }

    /// One tap on an item is enough in every kind of menu. iOS 26 rebuilds an
    /// open menu and lost a tap that came just then (see `SteadyMenus`), so
    /// the taps come at different moments after it opens.
    func testMenusTakeTheFirstTap() {
        app.buttons["tab-Library"].tap()
        let list = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Playlist 2'")).firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 5))
        func choose(_ title: String, after wait: UInt32, _ what: String) {
            let entry = app.buttons[title].firstMatch
            XCTAssertTrue(entry.waitForExistence(timeout: 5), "\(what): no \(title)")
            usleep(wait)
            entry.tap()
            XCTAssertTrue(entry.waitForNonExistence(timeout: 5), "\(what): the tap on \(title) was lost")
            sleep(1)
        }
        let waits: [UInt32] = [0, 400_000, 900_000]
        for wait in waits {
            for title in ["Pin in Library", "Unpin from Library"] {
                list.press(forDuration: 1.0)
                choose(title, after: wait, "a playlist")
            }
        }
        list.tap()
        let song = app.text("Playlist 2 song 1 with a fairly long title")
        XCTAssertTrue(song.waitForExistence(timeout: 5))
        for wait in waits {
            song.press(forDuration: 1.0)
            choose("Add to queue", after: wait, "a song")
            // The "…" at the end of the same row.
            app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: app.frame.width - 32, dy: song.frame.midY)).tap()
            choose("Play next", after: wait, "a song's … button")
        }
    }

    /// Something pinned goes to the top of Library, and back when unpinned.
    func testPinningKeepsAPlaylistAtTheTop() {
        app.buttons["tab-Library"].tap()
        let first = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Playlist 1'")).firstMatch
        let third = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Playlist 3'")).firstMatch
        XCTAssertTrue(third.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(third.frame.minY, first.frame.minY)
        func pin(_ title: String) {
            third.press(forDuration: 1.0)
            XCTAssertTrue(app.buttons[title].waitForExistence(timeout: 5), "no \(title)")
            XCTAssertTrue(app.buttons[title].isEnabled, "\(title) is greyed out")
            app.buttons[title].tap()
            let gone = app.buttons[title].waitForNonExistence(timeout: 5)
            if !gone {
                let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
                shot.name = "menu-stayed"; shot.lifetime = .keepAlways; add(shot)
                print("MENU STAYED \(app.buttons.matching(identifier: title).allElementsBoundByIndex.map { "\($0.frame) hittable \($0.isHittable)" })")
            }
            XCTAssertTrue(gone, "the menu is still open after \(title)")
        }
        pin("Pin in Library")
        let up = expectation(for: NSPredicate { _, _ in third.frame.minY < first.frame.minY }, evaluatedWith: nil)
        wait(for: [up], timeout: 5)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "library-pinned"; shot.lifetime = .keepAlways; add(shot)
        pin("Unpin from Library")
        let down = expectation(for: NSPredicate { _, _ in third.frame.minY > first.frame.minY }, evaluatedWith: nil)
        wait(for: [down], timeout: 5)
    }

    /// Your own playlist can be renamed and deleted from its page; deleting asks first.
    func testYourPlaylistCanBeRenamedAndDeleted() {
        app.buttons["tab-Library"].tap()
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Playlist 2'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        let more = app.buttons["itemMore"]
        XCTAssertTrue(more.waitForExistence(timeout: 5))
        more.tap()
        XCTAssertTrue(app.buttons["Rename"].waitForExistence(timeout: 5), "no Rename")
        app.buttons["Rename"].tap()
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText(" renamed")
        app.alerts.buttons["Save"].tap()
        XCTAssertTrue(app.text("Playlist 2 renamed").waitForExistence(timeout: 5), "the page kept the old name")
        more.tap()
        app.buttons["Delete playlist"].tap()
        XCTAssertTrue(app.text("Delete “Playlist 2 renamed”?").waitForExistence(timeout: 5), "deleted without asking")
        app.buttons["Delete playlist"].firstMatch.tap()
        XCTAssertTrue(app.buttons["libraryLayout"].waitForExistence(timeout: 5), "the page of a deleted playlist stayed")
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Playlist 2 renamed'")).firstMatch.exists)
    }

    /// A playlist of yours in another order: drag, Save, and the page shows it.
    func testAPlaylistCanBePutInAnotherOrder() {
        app.buttons["tab-Library"].tap()
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Playlist 2'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        XCTAssertTrue(app.buttons["itemMore"].waitForExistence(timeout: 5))
        app.buttons["itemMore"].tap()
        XCTAssertTrue(app.buttons["Change order"].waitForExistence(timeout: 5), "no Change order")
        app.buttons["Change order"].tap()
        let handles = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Reorder'"))
        XCTAssertTrue(handles.element(boundBy: 3).waitForExistence(timeout: 5), "nothing to drag")
        XCTAssertFalse(app.navigationBars["Change order"].buttons["Save"].isEnabled, "Save with nothing changed")
        let save = app.navigationBars["Change order"].buttons["Save"]
        // A busy test phone misses a drag now and then.
        for _ in 0..<3 where !save.isEnabled {
            app.place(of: handles.element(boundBy: 0)).press(forDuration: 0.8, thenDragTo: app.place(of: handles.element(boundBy: 3)), withVelocity: .slow, thenHoldForDuration: 0.6)
            sleep(1)
            XCTAssertEqual(app.state, .runningForeground, "the app closed while a song was dragged")
        }
        let on = expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: save)
        wait(for: [on], timeout: 5)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "playlist-order"; shot.lifetime = .keepAlways; add(shot)
        save.tap()
        XCTAssertTrue(app.buttons["itemPlayButton"].waitForExistence(timeout: 5))
        app.swipeUp()
        func song(_ n: Int) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Playlist 2 song \(n) with")).firstMatch }
        let first = song(1), second = song(2)
        XCTAssertTrue(first.waitForExistence(timeout: 5) && second.exists)
        XCTAssertGreaterThan(first.frame.minY, second.frame.minY, "the page kept the old order")
    }

    /// The app closed once on an iPad as a song was dragged, inside iOS's own
    /// drag: every list that can be put in order, again and again.
    func testDraggingSongsAgainAndAgain() {
        executionTimeAllowance = 420
        func drags(_ place: String, _ times: Int) {
            let handles = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Reorder'"))
            XCTAssertTrue(handles.element(boundBy: 2).waitForExistence(timeout: 5), "\(place): nothing to drag")
            // By place, not by row: the list may scroll a little as a row is let go,
            // and a row off the screen can't be asked where it is.
            let spots = (0...2).map { app.place(of: handles.element(boundBy: $0)) }
            for time in 1...times {
                // Slow, quick, and let go at once: iOS starts and stops a drag each time.
                let quick = time % 3
                spots[time % 2].press(forDuration: quick == 0 ? 0.15 : 0.6, thenDragTo: spots[2],
                                      withVelocity: quick == 1 ? .slow : .fast, thenHoldForDuration: quick == 2 ? 0 : 0.3)
                XCTAssertEqual(app.state, .runningForeground, "\(place): the app closed at drag \(time)")
                guard app.state == .runningForeground else { return }
            }
        }
        app.buttons["tab-Library"].tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Playlist 2'")).firstMatch.tap()
        XCTAssertTrue(app.buttons["itemMore"].waitForExistence(timeout: 5))
        app.buttons["itemMore"].tap()
        XCTAssertTrue(app.buttons["Change order"].waitForExistence(timeout: 5))
        app.buttons["Change order"].tap()
        drags("Change order", 15)
        app.navigationBars["Change order"].buttons["Cancel"].tap()
        openNowPlaying()
        app.buttons["queueButton"].tap()
        XCTAssertTrue(app.buttons["Edit"].waitForExistence(timeout: 5))
        app.buttons["Edit"].tap()
        drags("The queue", 12)
    }

    private func keep(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name; shot.lifetime = .keepAlways; add(shot)
    }

    /// Suggestions under the field, your own music, and a "…" on every result.
    func testSearchFinishesWordsAndFindsYourOwnMusic() {
        app.buttons["tab-Search"].tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("Artist")
        let hint = app.buttons["searchHint"].firstMatch
        XCTAssertTrue(hint.waitForExistence(timeout: 6), "no suggestion")
        keep("search-hints")
        hint.tap()
        XCTAssertTrue(hint.waitForNonExistence(timeout: 4), "the suggestions stayed")
        XCTAssertEqual(field.value as? String, "Artist 1")
        XCTAssertTrue(app.buttons["More for Artist 1"].firstMatch.waitForExistence(timeout: 5), "no … on a result")
        app.buttons["Your Library"].firstMatch.tap()
        keep("search-library")
        XCTAssertTrue(app.buttons["More for Artist 1"].firstMatch.waitForExistence(timeout: 5), "a followed artist wasn't found")
    }

    func testAnArtistsLatestReleaseOpens() {
        app.buttons["tab-Library"].tap()
        app.buttons["Artists"].firstMatch.tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Artist 1'")).firstMatch.tap()
        let latest = app.buttons["latestRelease"]
        app.scrollOn(to: latest, pages: 5)
        keep("latest-release")
        latest.tap()
        XCTAssertTrue(app.buttons["itemPlayButton"].waitForExistence(timeout: 5))
    }

    /// The speed, a slider and your presets: nothing twice, no end time on a song.
    func testTheSpeedPageIsPlain() {
        app.text("Queue song 1 with a fairly long title").firstMatch.tapMini(in: app)
        let speed = app.buttons["speedButton"]
        XCTAssertTrue(speed.waitForExistence(timeout: 8))
        app.openSpeed()
        XCTAssertTrue(app.sliders["speedSlider"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["speedFinish"].exists, "an end time on a song")
        XCTAssertFalse(app.images["dragHandle"].exists, "handles outside Edit")
        keep("speed-page")
        app.navigationBars["Playback speed"].buttons["Close"].tap()
        XCTAssertTrue(speed.waitForExistence(timeout: 5))
    }

    /// The bubble on the speed's number: a speed in one tap, a dial on a swipe,
    /// reverb, and gone with a tap beside it. In the small player too.
    func testTheSpeedBubble() {
        executionTimeAllowance = 600
        for theme in ["moving-glass", "midnight", "ember-day", "studio-day"] {
            app.terminate()
            app.launchArguments = ["-demo", "-demoArt", "-demoPlaying", "-theme", theme]
            app.launch()
            app.text("Queue song 1 with a fairly long title").firstMatch.tapMini(in: app)
            let number = app.buttons["speedButton"].firstMatch
            XCTAssertTrue(number.waitForExistence(timeout: 8), "\(theme): no speed")
            sleep(1)
            number.tap()
            let faster = app.buttons["speed-1.25"]
            // A busy test phone loses a tap while the player is still opening.
            if !faster.waitForExistence(timeout: 5) { number.tap() }
            XCTAssertTrue(faster.waitForExistence(timeout: 5), "\(theme): no speeds")
            sleep(1)
            keep("bubble-1-\(theme)")
            theBubbleIsWhole(theme)
            faster.tap()
            sleep(1)
            XCTAssertTrue(faster.isSelected, "\(theme): 1.25 isn't picked")
            keep("bubble-2-\(theme)")
            // To the left is faster.
            let at = faster.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            at.press(forDuration: 0.05, thenDragTo: at.withOffset(CGVector(dx: -90, dy: 0)), withVelocity: .slow, thenHoldForDuration: 0.2)
            let dial = app.descendants(matching: .any)["speedDial"].firstMatch
            XCTAssertTrue(dial.waitForExistence(timeout: 3), "\(theme): a swipe brings no dial")
            let value = Double((dial.value as? String ?? "").replacingOccurrences(of: "×", with: "")) ?? 0
            XCTAssertGreaterThan(value, 1.4, "\(theme): the swipe changed nothing")
            keep("bubble-3-\(theme)")
            app.buttons["Slower"].tap()
            sleep(1)
            XCTAssertLessThan(Double((dial.value as? String ?? "").replacingOccurrences(of: "×", with: "")) ?? 9, value, "\(theme): the tortoise does nothing")
            // Kept from the last start: on or off, it changes.
            let echo = app.buttons["speedReverb"], was = echo.isSelected
            echo.tap()
            sleep(1)
            XCTAssertNotEqual(echo.isSelected, was, "\(theme): Reverb does nothing")
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
            XCTAssertTrue(dial.waitForNonExistence(timeout: 5), "\(theme): a tap beside it doesn't close it")
            XCTAssertTrue(app.buttons["closeNowPlaying"].exists, "\(theme): the player closed with it")
            XCTAssertNotEqual(number.label, "Speed 1×", "\(theme): the number stayed")
            // With "reverb" behind it every other time, its longest: inside the page, and clear of the device.
            let wide = number.frame, device = app.buttons["outputPicker"].firstMatch.frame
            XCTAssertGreaterThanOrEqual(wide.minX, 12, "\(theme): the speed runs off the left edge")
            if device.minX > wide.minX, device.midY > wide.minY, device.midY < wide.maxY { XCTAssertLessThanOrEqual(wide.maxX, device.minX + 1, "\(theme): the speed covers the device") }
            keep("bubble-closed-\(theme)")
        }
        // A sound of your own goes into the row, once; still there after a start.
        app.buttons["speedButton"].firstMatch.tap()
        let keepIt = app.buttons["speedKeep"], chips = app.buttons.matching(NSPredicate(format: "identifier MATCHES 'speed-[0-9.]+(-reverb)?'"))
        XCTAssertTrue(app.buttons["speed-1"].waitForExistence(timeout: 5))
        sleep(1)
        if app.buttons["speedReverb"].isSelected { app.buttons["speedReverb"].tap() }
        app.buttons["speed-1"].tap()
        sleep(1)
        XCTAssertFalse(keepIt.exists, "1 is in the row already")
        app.buttons["speedReverb"].tap()
        XCTAssertTrue(keepIt.waitForExistence(timeout: 5), "no plus for a new sound")
        let before = chips.count
        keepIt.tap()
        let mine = app.buttons["speed-1-reverb"], remove = app.buttons["speedDelete"]
        XCTAssertTrue(mine.waitForExistence(timeout: 5), "the preset isn't in the row")
        XCTAssertTrue(mine.turnsSelected(within: 3))
        XCTAssertEqual(chips.count, before + 1)
        XCTAssertTrue(app.staticTexts["Swipe for more speeds"].exists, "nothing says it can be swiped")
        // Out of the row and back.
        remove.tap()
        XCTAssertTrue(mine.waitForNonExistence(timeout: 5), "a preset can't be deleted")
        XCTAssertEqual(chips.count, before)
        keepIt.tap()
        XCTAssertTrue(mine.waitForExistence(timeout: 5), "it doesn't come back")
        sleep(1)
        keep("bubble-7-preset")
        app.buttons["speed-1"].tap()
        sleep(1)
        XCTAssertFalse(app.buttons["speedReverb"].isSelected, "the preset's echo stayed")
        XCTAssertFalse(mine.isSelected, "still picked")
        mine.tap()
        XCTAssertTrue(mine.turnsSelected(within: 3), "the preset does nothing")
        XCTAssertTrue(app.buttons["speedReverb"].isSelected, "the preset has no echo")
        // Karaoke, from here too: still on once it had time to be refused.
        let karaoke = app.buttons["speedKaraoke"]
        XCTAssertFalse(karaoke.isSelected)
        karaoke.tap()
        sleep(4)
        XCTAssertTrue(karaoke.isSelected, "Karaoke didn't start")
        keep("bubble-8-karaoke")
        karaoke.tap()
        sleep(1)
        XCTAssertFalse(karaoke.isSelected, "Karaoke doesn't end")
        app.terminate(); app.launch()
        app.text("Queue song 1 with a fairly long title").firstMatch.tapMini(in: app)
        XCTAssertTrue(app.buttons["speedButton"].firstMatch.waitForExistence(timeout: 8))
        sleep(1)
        app.buttons["speedButton"].firstMatch.tap()
        XCTAssertTrue(app.buttons["speed-1-reverb"].waitForExistence(timeout: 5), "it's gone after a start")
        app.buttons["speedDelete"].tap()
        XCTAssertTrue(app.buttons["speed-1-reverb"].waitForNonExistence(timeout: 5))
        app.buttons["speedReverb"].tap()
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        sleep(1)
        // The small player's.
        app.buttons["closeNowPlaying"].tap()
        let small = app.buttons["miniSpeed"].firstMatch
        XCTAssertTrue(small.waitForExistence(timeout: 5), "no speed on the small player")
        sleep(1)
        small.tap()
        XCTAssertTrue(app.buttons["speed-1"].waitForExistence(timeout: 5), "no bubble on the small player")
        sleep(1)
        keep("bubble-4-small")
        theBubbleIsWhole("small player")
        app.buttons["speedKaraoke"].tap()
        sleep(4)
        XCTAssertTrue(app.buttons["speedKaraoke"].isSelected, "Karaoke didn't start from the small player")
        app.buttons["speedKaraoke"].tap()
        app.buttons["speed-1"].tap()
        app.buttons["speedMore"].tap()
        XCTAssertTrue(app.navigationBars["Playback speed"].waitForExistence(timeout: 5), "More opens nothing")
    }

    /// The point on the number is as solid as the rest: it was clear glass once.
    private func itsPointIsItsColour(_ theme: String, number: CGRect) {
        let row = app.buttons["speedMore"].frame, last = app.staticTexts["speedWords"].firstMatch.frame
        guard let image = XCUIScreen.main.screenshot().image.cgImage else { return XCTFail("no picture") }
        let scale = CGFloat(image.width) / app.windows.firstMatch.frame.width
        func colour(_ at: CGPoint) -> [Int] {
            var dot = [UInt8](repeating: 0, count: 4)
            guard let one = image.cropping(to: CGRect(x: at.x * scale, y: at.y * scale, width: 1, height: 1)),
                  let context = CGContext(data: &dot, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return [] }
            context.draw(one, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return dot.prefix(3).map(Int.init)
        }
        // Just outside the rows, where the point begins.
        let under = number.midY < row.midY
        let point = colour(CGPoint(x: number.midX, y: under ? row.minY - 4 : last.maxY + 18)), inside = colour(CGPoint(x: row.minX + 2, y: row.minY + 5))
        let off = zip(point, inside).map { abs($0 - $1) }.max() ?? 255
        print("POINT \(theme): \(point) beside \(inside)")
        // Tinted glass takes on some of what is behind each spot.
        XCTAssertLessThan(off, 60, "\(theme): the bubble's point isn't its colour (\(point), \(inside))")
    }

    /// Its first and last row are there: iOS squeezes a bubble without room.
    private func theBubbleIsWhole(_ theme: String) {
        let last = app.staticTexts["speedWords"].firstMatch
        XCTAssertTrue(app.buttons["speedReverb"].isHittable && app.buttons["speedMore"].isHittable && last.exists && last.isHittable, "\(theme): the bubble is cut off")
    }

    /// The names follow the finger and the next song's come in beside them;
    /// a swipe back plays the song before, however far this one is.
    func testTheNamesSlideToTheNextSong() {
        executionTimeAllowance = 600
        for theme in ["moving-glass", "midnight", "glass", "ember-night"] {
            app.terminate()
            app.launchArguments = ["-demo", "-demoArt", "-demoPlaying", "-demoAt", "52000", "-theme", theme]
            app.launch()
            let one = app.text("Queue song 1 with a fairly long title").firstMatch
            one.tapMini(in: app)
            XCTAssertTrue(app.buttons["closeNowPlaying"].waitForExistence(timeout: 8), theme)
            sleep(1)
            // A long title goes round: its second copy waits off the screen, and the small player is behind the page.
            let names = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Queue song 1 '")).allElementsBoundByIndex
            guard let name = names.last(where: { $0.frame.minX < 130 && $0.frame.maxX > 130 && $0.frame.height > 8 && $0.frame.height < 120 && $0.frame.midY < app.windows.firstMatch.frame.height * 0.75 }) else { XCTFail("\(theme): no title (\(names.map(\.frame)))"); continue }
            let at = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 130, dy: name.frame.midY))
            at.press(forDuration: 0.05, thenDragTo: at.withOffset(CGVector(dx: -45, dy: 0)), withVelocity: .slow, thenHoldForDuration: 0.6)
            sleep(1)
            XCTAssertTrue(app.text("Queue song 1 with a fairly long title").exists, "\(theme): a short swipe skipped")
            // From the right of the names: the finger stays on the smallest screen.
            let right = at.withOffset(CGVector(dx: 40, dy: 0))
            right.press(forDuration: 0.05, thenDragTo: right.withOffset(CGVector(dx: -150, dy: 0)))
            XCTAssertTrue(app.text("Queue song 2 with a fairly long title").waitForExistence(timeout: 5), "\(theme): the swipe didn't skip")
            sleep(1)
            keep("names-2-\(theme)")
            // Far enough in that the button would start it over.
            sleep(4)
            let left = at.withOffset(CGVector(dx: -70, dy: 0))
            left.press(forDuration: 0.05, thenDragTo: left.withOffset(CGVector(dx: 150, dy: 0)))
            XCTAssertTrue(app.text("Queue song 1 with a fairly long title").waitForExistence(timeout: 5), "\(theme): the swipe back didn't go back")
        }
    }

    /// The bubble in the manner of each theme, the row and the dial.
    func testTheSpeedBubbleInEveryTheme() {
        executionTimeAllowance = 600
        for theme in ["spotifast", "ember-night", "studio-night", "photocopy", "redblack", "glass", "disc", "one-hand"] {
            app.terminate()
            app.launchArguments = ["-demo", "-demoArt", "-demoPlaying", "-theme", theme]
            app.launch()
            app.text("Queue song 1 with a fairly long title").firstMatch.tapMini(in: app)
            let number = app.buttons["speedButton"].firstMatch
            XCTAssertTrue(number.waitForExistence(timeout: 8), "\(theme): no speed")
            sleep(1)
            number.tap()
            let one = app.buttons["speed-1"]
            XCTAssertTrue(one.waitForExistence(timeout: 5), "\(theme): no speeds")
            sleep(1)
            keep("bubble-row-\(theme)")
            theBubbleIsWhole(theme)
            if theme != "glass" { itsPointIsItsColour(theme, number: number.frame) }
            let at = one.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            at.press(forDuration: 0.05, thenDragTo: at.withOffset(CGVector(dx: -60, dy: 0)), withVelocity: .slow, thenHoldForDuration: 0.2)
            XCTAssertTrue(app.descendants(matching: .any)["speedDial"].firstMatch.waitForExistence(timeout: 3), "\(theme): no dial")
            keep("bubble-dial-\(theme)")
        }
    }

    /// The queue has the song's position and buttons.
    func testTheQueuePlaysAndCloses() {
        let usual = app.launchArguments
        for theme in ["midnight", "ember-night"] {
            app.terminate()
            app.launchArguments = usual + ["-theme", theme]
            app.launch()
            app.text("Queue song 1 with a fairly long title").firstMatch.tapMini(in: app)
            let open = app.buttons["queueButton"]
            XCTAssertTrue(open.waitForExistence(timeout: 8), theme)
            open.tap()
            let play = app.buttons["queuePlay"]
            XCTAssertTrue(play.waitForExistence(timeout: 5), "\(theme): no play button in the queue")
            sleep(1)
            keep("queue-\(theme)")
            let was = play.label
            play.tap()
            XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", was), object: play)], timeout: 5), .completed, "\(theme): Play did nothing")
            app.buttons["queueNext"].tap()
            XCTAssertTrue(app.buttons["queueShuffle"].isHittable && app.buttons["queueRepeat"].isHittable, theme)
            app.navigationBars["Queue"].buttons["Close"].tap()
            XCTAssertTrue(play.waitForNonExistence(timeout: 5), "\(theme): the queue stayed")
            XCTAssertTrue(open.waitForExistence(timeout: 5) && open.isHittable, "\(theme): Now Playing went too")
        }
    }

    /// In the player the queue and the lyrics take the cover's place: the
    /// buttons under them don't move, and the same button closes them.
    func testTheQueueAndLyricsInsideThePlayer() {
        executionTimeAllowance = 600
        app.terminate()
        app.launchArguments += ["-theme", "moving-glass", "-demoLyrics"]
        app.launch()
        app.text("Queue song 1 with a fairly long title").firstMatch.tapMini(in: app)
        let queue = app.buttons["queueButton"], words = app.buttons["lyricsButton"], play = app.buttons["playPause"]
        XCTAssertTrue(queue.waitForExistence(timeout: 8))
        sleep(1)
        keep("inside-0-player")
        let before = [play.frame, queue.frame, words.frame]
        queue.tap()
        let now = app.buttons["queueNow"], shuffle = app.buttons["queueShuffle"]
        XCTAssertTrue(now.waitForExistence(timeout: 5) && shuffle.waitForExistence(timeout: 5), "no queue in the player")
        sleep(1)
        keep("inside-1-queue")
        XCTAssertFalse(app.buttons.matching(identifier: "clearHistory").allElementsBoundByIndex.contains { $0.isHittable }, "it opens on History, not on the song playing")
        XCTAssertEqual([play.frame, queue.frame, words.frame], before, "the buttons moved")
        XCTAssertTrue(now.isHittable && shuffle.isHittable && app.buttons["queueCrossfade"].isHittable && queue.isSelected)
        let was = shuffle.value as? String
        shuffle.tap()
        XCTAssertNotEqual(shuffle.value as? String, was, "Shuffle did nothing")
        shuffle.tap()
        // As a finger does, by place: the list loses its name while it changes.
        func drag(_ from: CGFloat, _ to: CGFloat) {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: from))
                .press(forDuration: 0.02, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: to)), withVelocity: .default, thenHoldForDuration: 0.1)
        }
        // On: the pills and the heading stay, the song playing goes.
        for _ in 0..<3 { drag(0.55, 0.2) }
        sleep(1)
        keep("inside-2-down")
        XCTAssertTrue(app.buttons.matching(identifier: "queueShuffle").allElementsBoundByIndex.contains { $0.isHittable }, "the pills went with the songs")
        XCTAssertTrue(play.isHittable && queue.isSelected, "scrolling closed the queue")
        // Back past the song playing: what played before it.
        let clear = app.buttons.matching(identifier: "clearHistory")
        for _ in 0..<9 where !clear.allElementsBoundByIndex.contains(where: { $0.isHittable }) {
            drag(0.25, 0.55)
            guard queue.exists, queue.isSelected else { XCTFail("scrolling back up closed the player"); return }
        }
        sleep(1)
        keep("inside-3-history")
        XCTAssertTrue(clear.allElementsBoundByIndex.contains { $0.isHittable }, "no History over the song playing")
        XCTAssertTrue(app.buttons["closeNowPlaying"].exists, "scrolling closed the player")
        // From one straight to the other, and closed by the same button.
        words.tap()
        XCTAssertTrue(app.descendants(matching: .any)["insideLyrics"].waitForExistence(timeout: 5), "no lyrics in the player")
        sleep(1)
        keep("inside-4-lyrics")
        XCTAssertEqual([play.frame, queue.frame, words.frame], before, "the buttons moved for the lyrics")
        XCTAssertFalse(queue.isSelected)
        drag(0.25, 0.6)
        sleep(1)
        XCTAssertTrue(app.descendants(matching: .any)["insideLyrics"].exists, "looking back through the lyrics closed the player")
        // The controls step back for it, then return.
        XCTAssertTrue(words.waitForExistence(timeout: 8) && words.isSelected, "the buttons didn't come back")
        words.tap()
        XCTAssertTrue(app.descendants(matching: .any)["insideLyrics"].waitForNonExistence(timeout: 5), "the lyrics stayed")
        XCTAssertTrue(app.descendants(matching: .any)["nowPlayingCover"].waitForExistence(timeout: 5), "the cover didn't come back")
        queue.tap()
        XCTAssertTrue(now.waitForExistence(timeout: 5))
        sleep(1)
        now.tap()
        XCTAssertTrue(now.waitForNonExistence(timeout: 5), "a tap on the small cover didn't bring the big one back")
        sleep(1)
        keep("inside-5-back")
        app.openSpeed()
        XCTAssertTrue(app.sliders["speedSlider"].waitForExistence(timeout: 5), "no way to the speed")
        app.navigationBars["Playback speed"].buttons["Close"].tap()
        // Pulled by its handle, the player still closes with the queue open.
        sleep(1)
        queue.tap()
        XCTAssertTrue(now.waitForExistence(timeout: 5))
        sleep(1)
        let handle = app.buttons["closeNowPlaying"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        handle.press(forDuration: 0.05, thenDragTo: handle.withOffset(CGVector(dx: 0, dy: 400)))
        XCTAssertTrue(queue.waitForNonExistence(timeout: 5), "a pull on the handle doesn't close the player")
    }

    /// The themes that show what the editor can swap, each on Home and playing,
    /// and Glass beside its moving version.
    func testTheShowingThemesOpen() {
        executionTimeAllowance = 600
        let usual = app.launchArguments
        for theme in ["glass", "moving-glass", "tape-deck", "pinned-up", "still-water", "one-hand"] {
            app.terminate()
            app.launchArguments = usual + ["-theme", theme]
            app.launch()
            XCTAssertTrue(app.buttons["tab-Home"].waitForExistence(timeout: 15), theme)
            sleep(1)
            keep("showing-\(theme)-home")
            app.swipeUp()
            sleep(1)
            keep("showing-\(theme)-scrolled")
            // An iPad shows nearly all of Home at once: nothing to scroll away from.
            if theme == "moving-glass", UIDevice.current.userInterfaceIdiom != .pad {
                XCTAssertTrue(app.buttons["foldedTab"].exists, "the bar stayed whole")
                XCTAssertFalse(app.buttons["miniNext"].exists, "no room left for the title")
            }
            app.text("Queue song 1 with a fairly long title").firstMatch.tapMini(in: app)
            XCTAssertTrue(app.buttons["queueButton"].waitForExistence(timeout: 8), "\(theme): Now Playing didn't open")
            sleep(2)
            keep("showing-\(theme)-player")
            // A big Play once lay over Share and the queue in the row under it.
            let play = app.buttons["playPause"].frame
            for other in ["queueButton", "lyricsButton", "shareSong", "shuffleButton", "repeatButton"] where app.buttons[other].exists {
                let frame = app.buttons[other].frame.insetBy(dx: 10, dy: 10)
                XCTAssertFalse(play.insetBy(dx: 4, dy: 4).intersects(frame), "\(theme): Play lies over \(other)")
                XCTAssertTrue(app.buttons[other].isHittable, "\(theme): \(other) can't be reached")
            }
        }
    }

    /// For themes that ask for it: small on the way down, whole at the top or
    /// by a tap on the tab.
    func testTheBarShrinksOnTheWayDown() {
        app.terminate()
        app.launchArguments += ["-demoFold"]
        app.launch()
        app.buttons["tab-Library"].tap()
        XCTAssertTrue(app.buttons["miniPlay"].waitForExistence(timeout: 5))
        app.swipeUp()
        let small = app.buttons["foldedTab"]
        XCTAssertTrue(small.waitForExistence(timeout: 4), "the bar stayed whole")
        sleep(1)
        keep("bar-small")
        XCTAssertFalse(app.buttons["tab-Home"].exists)
        XCTAssertTrue(app.buttons["miniPlay"].isHittable)
        XCTAssertTrue(app.buttons["foldedSearch"].isHittable)
        small.tap()
        XCTAssertTrue(app.buttons["tab-Home"].waitForExistence(timeout: 4), "the tabs didn't come back")
        app.swipeUp()
        XCTAssertTrue(small.waitForExistence(timeout: 4))
        for _ in 0..<4 where !app.buttons["tab-Home"].exists { app.swipeDown() }
        XCTAssertTrue(app.buttons["tab-Home"].waitForExistence(timeout: 4), "the top didn't bring the tabs back")
        keep("bar-whole")
    }

    /// Grows out of the mini player, and a pull down shrinks it back.
    func testThePlayerGrowsOutOfTheMiniPlayer() {
        app.terminate()
        app.launchArguments += ["-demoGrow"]
        app.launch()
        for _ in 0..<2 {
            let mini = app.otherElements["miniPlayer"].firstMatch
            XCTAssertTrue(mini.waitForExistence(timeout: 6))
            app.text("Queue song 1 with a fairly long title").firstMatch.tapMini(in: app)
            XCTAssertTrue(app.buttons["queueButton"].waitForExistence(timeout: 6), "Now Playing didn't open")
            sleep(1)
            keep("grown")
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2))
            from.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)))
            let closed = app.buttons["queueButton"].waitForNonExistence(timeout: 6)
            if !closed { keep("not-closed") }
            XCTAssertTrue(closed, "a pull down didn't close it")
            XCTAssertTrue(app.buttons["tab-Home"].waitForExistence(timeout: 4))
        }
        keep("shrunk-back")
    }

    func testCreditsFromASongsMenu() {
        app.buttons["tab-Library"].tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Playlist 1'")).firstMatch.tap()
        let row = app.text("Playlist 1 song 2 with a fairly long title").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        app.scrollOn()
        app.scrollOn(to: row, pages: 2)
        row.press(forDuration: 1)
        let credits = app.buttons["Credits"].firstMatch
        XCTAssertTrue(credits.waitForExistence(timeout: 5))
        keep("song-menu")
        credits.tap()
        XCTAssertTrue(app.staticTexts["Some Writer"].waitForExistence(timeout: 6))
        keep("credits")
        // No empty page under a few names.
        if #available(iOS 18.0, *), UIDevice.current.userInterfaceIdiom != .pad, app.frame.height > 800 {
            XCTAssertGreaterThan(app.navigationBars["Credits"].frame.minY, app.frame.height * 0.12, "a whole page for a few names")
        }
        app.buttons["creditArtist"].firstMatch.tap()
        XCTAssertTrue(app.buttons["artistFollow"].waitForExistence(timeout: 8), "the artist's page didn't open")
    }

    /// The small player's long title goes round, also after Now Playing covered it.
    func testALongTitleKeepsGoingRound() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "it fits on an iPad")
        app.terminate()
        app.launchArguments += ["-theme", "moving-glass", "-demoArt", "-demoPlaying"]
        app.launch()
        let mini = app.descendants(matching: .any)["miniPlayer"].firstMatch
        XCTAssertTrue(mini.waitForExistence(timeout: 10))
        /// How often it looked different over a lap or so.
        func moves(_ when: String) -> Int {
            let title = mini.staticTexts.matching(NSPredicate(format: "label CONTAINS 'fairly long title'")).firstMatch
            guard title.waitForExistence(timeout: 5) else { XCTFail("no title in the small player \(when)"); return 0 }
            let place = title.frame
            var last = Data(), changes = 0
            for n in 0..<14 {
                let shot = XCUIScreen.main.screenshot()
                let full = shot.image, scale = CGFloat(full.cgImage?.width ?? 1) / app.frame.width
                let part = full.cgImage?.cropping(to: place.applying(CGAffineTransform(scaleX: scale, y: scale)))
                let data = part.flatMap { UIImage(cgImage: $0).pngData() } ?? Data()
                if n > 0, data != last { changes += 1 }
                last = data
                if [3, 7, 11].contains(n) { let a = XCTAttachment(data: data, uniformTypeIdentifier: "public.png"); a.name = "round-\(when)-\(n)"; a.lifetime = .keepAlways; add(a) }
                usleep(500_000)
            }
            return changes
        }
        XCTAssertGreaterThan(moves("first"), 2, "the title stands still")
        app.buttons["tab-Home"].tap()
        mini.tapMini(in: app)
        let close = app.buttons["closeNowPlaying"]
        XCTAssertTrue(close.waitForExistence(timeout: 8))
        sleep(1)
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 6))
        XCTAssertGreaterThan(moves("after"), 2, "the title stands still once Now Playing was open")
    }

    /// Set aside from a row's menu: greyed, listed in Settings, and brought back there.
    func testASongCanBeSetAside() {
        app.terminate()
        app.launchArguments += ["-demoFresh"]
        app.launch()
        app.buttons["tab-Library"].tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Playlist 1'")).firstMatch.tap()
        let row = app.text("Playlist 1 song 2 with a fairly long title").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        // Clear of the mini player, which lies over the foot of the list and
        // doesn't count as covering it.
        app.scrollOn()
        app.scrollOn(to: row, pages: 2)
        row.press(forDuration: 1)
        let aside = app.buttons["Skip in lists"].firstMatch
        XCTAssertTrue(aside.waitForExistence(timeout: 5), "no such choice in the menu")
        aside.tap()
        let month = app.buttons["For 30 days"].firstMatch
        XCTAssertTrue(month.waitForExistence(timeout: 5) && app.buttons["Always"].firstMatch.exists, "no choice of how long")
        sleep(1); keep("song-aside-choices")
        month.tap()
        XCTAssertTrue(app.text("Lists skip it for 30 days").firstMatch.waitForExistence(timeout: 4), "nothing said so")
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "song-aside"; shot.lifetime = .keepAlways; add(shot)
        app.buttons["tab-Home"].tap()
        app.buttons["settingsButton"].firstMatch.tap()
        let listed = app.buttons["asideRow"]
        app.scrollOn(to: listed, pages: 3)
        listed.tap()
        let back = app.buttons["bringBack"]
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        let page = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        page.name = "songs-aside-page"; page.lifetime = .keepAlways; add(page)
        back.tap()
        XCTAssertTrue(back.waitForNonExistence(timeout: 5), "it didn't come back")
    }

    /// Explicit songs can be switched off: they grey out and are skipped.
    func testExplicitSongsCanBeSkipped() {
        app.terminate()
        app.launchArguments += ["-playExplicit", "NO"]
        app.launch()
        app.buttons["tab-Library"].tap()
        // Not Playlist 1: it is the one playing, so its button pauses.
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Playlist 2'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        XCTAssertTrue(app.buttons["itemPlayButton"].waitForExistence(timeout: 5))
        // Demo songs 1, 5, 9… are explicit.
        app.buttons["itemPlayButton"].tap()
        // By the song that plays: the message is up for less time than a slow Mac takes to look.
        let second = app.descendants(matching: .any)["miniPlayer"].firstMatch.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH 'Playlist 2 song 2'")).firstMatch
        XCTAssertTrue(second.waitForExistence(timeout: 10), "played an explicit song")
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "explicit-off"; shot.lifetime = .keepAlways; add(shot)
    }

    /// A part of the song can be repeated from the Speed sheet; a pill says so and turns it off.
    func testAPartOfASongRepeats() {
        app.text(miniTitle).firstMatch.tapMini(in: app)
        XCTAssertTrue(app.buttons["speedButton"].waitForExistence(timeout: 5))
        app.openSpeed()
        let action = app.buttons["repeatPart"]
        app.scrollOn(to: action, pages: 4)
        XCTAssertTrue(action.isHittable, "no Repeat a part")
        action.tap()
        XCTAssertTrue(app.staticTexts["partFrom"].waitForExistence(timeout: 5), "nothing to set")
        app.buttons["Ends at, one second later"].tap()
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "repeat-part"; shot.lifetime = .keepAlways; add(shot)
        app.navigationBars["Repeat a part"].buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Playback speed"].buttons["Close"].waitForExistence(timeout: 5))
        app.navigationBars["Playback speed"].buttons["Close"].tap()
        let pill = app.buttons["partPill"]
        XCTAssertTrue(pill.waitForExistence(timeout: 5), "nothing says a part repeats")
        let again = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        again.name = "repeat-part-pill"; again.lifetime = .keepAlways; add(again)
        pill.tap()
        XCTAssertTrue(app.buttons["partStop"].waitForExistence(timeout: 5))
        app.buttons["partStop"].tap()
        XCTAssertTrue(pill.waitForNonExistence(timeout: 5), "still repeating")
    }

    /// The part is picked on the waveform, or by the words that are sung.
    func testAPartIsPickedByHandAndByItsWords() {
        app.terminate()
        app.launchArguments += ["-demoLyrics"]
        app.launch()
        app.text(miniTitle).firstMatch.tapMini(in: app)
        XCTAssertTrue(app.buttons["speedButton"].waitForExistence(timeout: 8))
        app.openSpeed()
        let action = app.buttons["repeatPart"]
        app.scrollOn(to: action, pages: 4)
        action.tap()
        let from = app.staticTexts["partFrom"], to = app.staticTexts["partTo"]
        XCTAssertTrue(from.waitForExistence(timeout: 5), "nothing to set")
        sleep(1)
        keep("part-page")
        let end = app.descendants(matching: .any)["partHandleTo"].firstMatch
        XCTAssertTrue(end.exists, "no handle")
        let was = to.label, start = from.label
        let grip = end.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5))
        grip.press(forDuration: 0.1, thenDragTo: grip.withOffset(CGVector(dx: 50, dy: 0)))
        XCTAssertNotEqual(to.label, was, "the handle didn't move")
        XCTAssertEqual(from.label, start, "the other end moved too")
        XCTAssertTrue(from.isHittable, "the drag closed or scrolled the page")
        let lines = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'spanLine-'"))
        XCTAssertTrue(lines.firstMatch.waitForExistence(timeout: 5), "no words to pick by")
        app.buttons["Starts at"].firstMatch.tap()
        let seen = lines.allElementsBoundByIndex.filter { $0.isHittable }
        XCTAssertGreaterThan(seen.count, 1, "too few lines in sight")
        seen[0].tap()
        XCTAssertTrue(app.staticTexts["Tap the line it ends with."].waitForExistence(timeout: 3) || !app.staticTexts["spanNote"].exists)
        seen[1].tap()
        XCTAssertTrue(seen[0].isSelected && seen[1].isSelected, "the lines picked aren't marked")
        keep("part-by-words")
        app.buttons["partStop"].tap()
    }

    /// A song can start and end where you pick; the Speed sheet says so and one tap undoes it.
    func testASongStartsAndEndsWhereYouPick() {
        app.text(miniTitle).firstMatch.tapMini(in: app)
        XCTAssertTrue(app.buttons["speedButton"].waitForExistence(timeout: 5))
        app.openSpeed()
        let row = app.buttons["songTrim"]
        app.scrollOn(to: row, pages: 4)
        row.tap()
        XCTAssertTrue(app.staticTexts["trimFrom"].waitForExistence(timeout: 5), "nothing to set")
        XCTAssertFalse(app.buttons["trimOff"].exists)
        app.buttons["Starts at, one second later"].tap()
        XCTAssertEqual(app.staticTexts["trimFrom"].label, "0:01")
        app.buttons["Ends at, one second earlier"].tap()
        app.buttons["Ends at, one second earlier"].tap()
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "start-and-end"; shot.lifetime = .keepAlways; add(shot)
        app.navigationBars["Start and end"].buttons.firstMatch.tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains("0:01"), "the sheet doesn't say the song is cut: \(row.label)")
        row.tap()
        app.buttons["trimOff"].tap()
        XCTAssertEqual(app.staticTexts["trimFrom"].label, "0:00")
        XCTAssertTrue(app.buttons["trimOff"].waitForNonExistence(timeout: 5))
    }

    /// Lyrics share as a picture of the lines picked.
    func testLyricsShareAsAPicture() {
        app.terminate()
        app.launchArguments += ["-demoLyrics"]
        app.launch()
        app.text(miniTitle).firstMatch.tapMini(in: app)
        XCTAssertTrue(app.buttons["closeNowPlaying"].waitForExistence(timeout: 5))
        let card = app.buttons["lyricsCard"].firstMatch
        app.scrollOn(to: card, pages: 4)
        card.tap()
        let share = app.buttons["shareLyrics"]
        XCTAssertTrue(share.waitForExistence(timeout: 5), "no share button on the lyrics")
        share.tap()
        XCTAssertTrue(app.buttons["shareLyricsPicture"].waitForExistence(timeout: 5), "no picture to share")
        // It opens at the line being sung, wherever the song has got to.
        let picked = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'lyric-' AND selected == true"))
        XCTAssertTrue(picked.firstMatch.waitForExistence(timeout: 5), "no line picked")
        let line = Int(picked.firstMatch.identifier.dropFirst("lyric-".count)) ?? 0
        let next = app.buttons["lyric-\(line + 1)"]
        XCTAssertTrue(next.waitForExistence(timeout: 5), "no line after the picked one")
        next.tap()
        XCTAssertTrue(next.turnsSelected(), "the next line wasn't added")
        XCTAssertEqual(picked.count, 2, "two lines should be picked")
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "lyrics-share"; shot.lifetime = .keepAlways; add(shot)
    }

    /// Ember: the art is the play button, the mini player a pill, the words a
    /// button away, and shuffle and repeat are in the queue as well.
    func testEmberPlaysLikeAnUploadPage() {
        continueAfterFailure = true
        func keep(_ name: String) {
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = name; shot.lifetime = .keepAlways; add(shot)
        }
        for theme in ["ember-night", "ember-day"] {
            app.terminate()
            app.launchArguments = ["-demo", "-demoArt", "-demoLyrics", "-demoPlaying", "-theme", theme]
            app.launch()
            XCTAssertTrue(app.buttons["miniDevices"].waitForExistence(timeout: 10), "\(theme): the mini player isn't the pill")
            app.buttons["tab-Library"].tap()
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Playlist 1'")).firstMatch.tap()
            XCTAssertTrue(app.buttons["itemPlayButton"].waitForExistence(timeout: 5)); sleep(1)
            app.swipeUp(); sleep(1)
            keep("\(theme)-list")
            app.buttons["tab-Search"].tap()
            app.searchFields.firstMatch.tap(); app.typeText("song\n"); sleep(2)
            keep("\(theme)-search")
            app.text("Queue song 1 with a fairly long title").firstMatch.tapMini(in: app)
            let art = app.buttons["tapToPlay"]
            XCTAssertTrue(art.waitForExistence(timeout: 5), "\(theme): the art isn't the play button"); sleep(1)
            keep("\(theme)-playing")
            XCTAssertFalse(app.buttons["shuffleButton"].exists, "\(theme): the big buttons show while it plays")
            art.tap()
            XCTAssertTrue(app.buttons["shuffleButton"].waitForExistence(timeout: 5), "\(theme): no buttons while paused"); sleep(1)
            keep("\(theme)-paused")
            app.openSpeed()
            XCTAssertTrue(app.navigationBars["Playback speed"].buttons["Close"].waitForExistence(timeout: 5), "\(theme): speed doesn't open")
            app.navigationBars["Playback speed"].buttons["Close"].tap(); sleep(1)
            app.buttons["queueButton"].tap()
            let shuffle = app.buttons["queueShuffle"]
            XCTAssertTrue(shuffle.waitForExistence(timeout: 5), "\(theme): no shuffle in the queue")
            let was = shuffle.value as? String
            shuffle.tap()
            XCTAssertNotEqual(shuffle.value as? String, was, "\(theme): shuffle in the queue does nothing")
            keep("\(theme)-queue")
            app.navigationBars["Queue"].buttons["Close"].tap(); sleep(1)
            app.buttons["lyricsButton"].tap()
            XCTAssertTrue(app.buttons["closeLyrics"].waitForExistence(timeout: 5), "\(theme): the lyrics don't open")
        }
    }

    /// Glass is a phone's own player and Studio a desktop library: each has
    /// the parts of the kind of app it imitates, and nothing goes missing.
    func testGlassAndStudioLookLikeWhatTheyImitate() {
        continueAfterFailure = true
        func keep(_ name: String) {
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = name; shot.lifetime = .keepAlways; add(shot)
        }
        for theme in ["glass", "studio-day", "studio-night"] {
            app.terminate()
            app.launchArguments = ["-demo", "-demoArt", "-demoLyrics", "-demoPlaying", "-theme", theme]
            app.launch()
            XCTAssertTrue(app.buttons["tab-Library"].waitForExistence(timeout: 10))
            app.buttons["tab-Library"].tap(); sleep(1)
            keep("\(theme)-library")
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Playlist 1'")).firstMatch.tap()
            XCTAssertTrue(app.buttons["itemPlayButton"].waitForExistence(timeout: 5)); sleep(1)
            app.swipeUp(); sleep(1)
            keep("\(theme)-list")
            XCTAssertEqual(app.buttons["miniNext"].exists, theme == "glass", "\(theme): Next on the mini player")
            app.text("Queue song 1 with a fairly long title").firstMatch.tapMini(in: app)
            XCTAssertTrue(app.buttons["closeNowPlaying"].waitForExistence(timeout: 5)); sleep(1)
            keep("\(theme)-playing")
            for id in ["speedButton", "queueButton"] {
                XCTAssertTrue(app.buttons[id].isHittable, "\(theme): \(id) can't be reached")
            }
            if theme == "glass" {
                XCTAssertFalse(app.buttons["shuffleButton"].exists, "glass: shuffle belongs in the queue")
                app.buttons["queueButton"].tap()
                XCTAssertTrue(app.buttons["queueShuffle"].waitForExistence(timeout: 5) && app.buttons["queueRepeat"].exists, "glass: no shuffle and repeat")
                keep("glass-queue")
                app.navigationBars["Queue"].buttons["Close"].tap(); sleep(1)
                app.buttons["lyricsButton"].tap()
                XCTAssertTrue(app.buttons["closeLyrics"].waitForExistence(timeout: 5), "glass: the lyrics don't open")
            } else {
                XCTAssertTrue(app.otherElements["songDisplay"].exists, "\(theme): no display")
                XCTAssertTrue(app.buttons["shuffleButton"].exists, "\(theme): no shuffle")
            }
        }
    }

    /// Home and Now Playing with real covers and a song on, in the themes that come with the app and in the gallery's.
    func testLooksOfTheBuiltInThemes() { looks(["midnight", "spotifast", "ember-night", "ember-day", "studio-night", "studio-day", "photocopy", "redblack", "glass", "disc"]) }
    func testLooksOfTheGalleryA() { looks(["moving-glass", "sunday-paper", "night-train", "record-club", "arcade", "seafoam", "just-words", "rose-garden", "concrete", "tape-deck", "pinned-up"]) }
    func testLooksOfTheGalleryB() { looks(["still-water", "one-hand", "ticket-stub", "notebook", "two-inks", "departures", "blueprint", "night-drive", "rainy-window", "blue-ridge", "dunes", "deep-water", "color-stripes"]) }

    /// The round play button with its glow and without, for the judges.
    func testThePlayButtonWithAndWithoutItsGlow() {
        let themes = ["spotifast", "ember-night", "ember-day", "disc", "seafoam", "night-drive", "rose-garden"]
        looks(themes, home: false)
        looks(themes, home: false, more: ["-demoFlatPlay"], name: "flat")
    }

    private func looks(_ themes: [String], home: Bool = true, more: [String] = [], name: String = "look") {
        continueAfterFailure = true
        func keep(_ name: String) {
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = name; shot.lifetime = .keepAlways; add(shot)
        }
        for theme in themes {
            app.terminate()
            app.launchArguments = ["-demo", "-demoArt", "-demoMix", "-demoPlaying", "-demoFresh", "-demoAt", "52000", "-demoLyrics", "-theme", theme] + more
            app.launch()
            let mini = app.text("Queue song 1 with a fairly long title").firstMatch
            guard mini.waitForExistence(timeout: 12) else { XCTFail("\(theme): no small player"); continue }
            if home { sleep(1); keep("\(name)-\(theme)-home") }
            mini.tapMini(in: app)
            XCTAssertTrue(app.buttons["closeNowPlaying"].waitForExistence(timeout: 8), "\(theme): Now Playing didn't open")
            sleep(1); keep("\(name)-\(theme)-player")
        }
    }

    /// Every page in every theme: a picture of each, the way to the lists and
    /// back, and the tabs still reachable.
    func testPagesInEveryTheme() {
        continueAfterFailure = true
        func keep(_ name: String) {
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = name; shot.lifetime = .keepAlways; add(shot)
        }
        let menus: Set<String> = ["ember-night", "glass", "redblack", "disc"]
        for theme in ["midnight", "ember-night", "studio-day", "glass", "photocopy", "redblack", "disc"] {
            app.terminate()
            app.launchArguments = ["-demo", "-demoArt", "-theme", theme]
            app.launch()
            XCTAssertTrue(app.buttons["tab-Home"].waitForExistence(timeout: 10)); sleep(1)
            keep("page-\(theme)-home")
            app.swipeUp(); sleep(1)
            keep("page-\(theme)-home-down")
            app.buttons["tab-Library"].tap(); sleep(1)
            keep("page-\(theme)-library")
            if menus.contains(theme) {
                let albums = app.buttons["libraryMenu-Albums"]
                XCTAssertTrue(albums.waitForExistence(timeout: 5), "\(theme): no menu in Library")
                albums.tap()
                XCTAssertTrue(app.buttons["libraryLayout"].waitForExistence(timeout: 5), "\(theme): Albums didn't open")
                app.buttons["BackButton"].tap(); sleep(1)
            } else {
                app.buttons["Albums"].firstMatch.tap(); sleep(1)
                app.buttons["Playlists"].firstMatch.tap(); sleep(1)
            }
            let list = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Playlist 1'")).firstMatch
            // Clear of the bars: under them a tap lands on a tab.
            for _ in 0..<4 where list.frame.midY > app.buttons["tab-Library"].frame.minY - 90 { app.swipeUp(velocity: .slow); sleep(1) }
            list.tap()
            let play = app.buttons["itemPlayButton"]
            XCTAssertTrue(play.waitForExistence(timeout: 5) && play.isHittable, "\(theme): no Play on a playlist"); sleep(1)
            XCTAssertTrue(app.buttons["itemShuffleButton"].isHittable && app.buttons["itemMore"].isHittable && app.buttons["itemSort"].isHittable,
                          "\(theme): a playlist's buttons can't all be reached")
            keep("page-\(theme)-playlist")
            app.buttons["tab-Search"].tap()
            app.searchFields.firstMatch.tap(); app.typeText("song\n"); sleep(2)
            keep("page-\(theme)-search")
        }
    }

    /// The editor lays out the pages, and shows the page it changes.
    func testTheEditorLaysOutThePages() {
        app.terminate()
        app.launchArguments = ["-demo", "-demoArt", "-theme", "midnight", "-newThemeEditor", "YES", "-easyThemeMaker", "NO", "-editorMoreOptions", "YES"]
        app.launch()
        app.buttons["settingsButton"].tap()
        app.buttons["themesRow"].tap()
        XCTAssertTrue(app.buttons["newTheme"].waitForExistence(timeout: 5))
        app.swipeUp(); sleep(1)
        let list = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        list.name = "theme-list"; list.lifetime = .keepAlways; add(list)
        // Once: at the top, another would close the sheet.
        app.swipeDown(); sleep(1)
        app.buttons["newTheme"].firstMatch.tap()
        let tool = app.buttons["tool-pages"]
        XCTAssertTrue(tool.waitForExistence(timeout: 8), "no Pages tool")
        tool.tap(); sleep(1)
        for id in ["home-feed", "library-menu", "header-centered", "rows-compact", "bar-floating"] {
            let chip = app.buttons[id]
            XCTAssertTrue(chip.waitForExistence(timeout: 5), "no \(id)")
            chip.tapHere(in: app); sleep(2)
            XCTAssertTrue(chip.isSelected, "\(id) isn't lit")
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = "pages-\(id)"; shot.lifetime = .keepAlways; add(shot)
            // The page shown small keeps its bar to itself (see PreviewBarTests).
            XCTAssertTrue(app.buttons["BackButton"].firstMatch.exists && app.buttons["saveTheme"].isHittable, "\(id): the editor lost its own bar")
        }
    }

    /// Your own picture behind a theme: on every page once saved, fades, and comes off.
    func testYourPictureBehindATheme() {
        app.terminate()
        app.launchArguments = ["-demo", "-demoArt", "-demoPicture", "-theme", "midnight", "-newThemeEditor", "YES", "-easyThemeMaker", "NO", "-editorMoreOptions", "YES"]
        app.launch()
        app.buttons["settingsButton"].tap()
        app.buttons["themesRow"].tap()
        XCTAssertTrue(app.buttons["newTheme"].waitForExistence(timeout: 5))
        app.buttons["newTheme"].firstMatch.tap()
        XCTAssertTrue(app.buttons["tool-background"].waitForExistence(timeout: 8))
        app.buttons["tool-background"].tap()
        app.buttons["bg-picture"].tapHere(in: app)
        // The same simple step as from Start.
        XCTAssertTrue(app.buttons["photoMore"].waitForExistence(timeout: 12), "no step for the photo")
        app.buttons["photoMore"].tap()
        XCTAssertTrue(app.sliders["pictureFade"].waitForExistence(timeout: 8), "no picture came")
        func keep(_ name: String) {
            sleep(1)
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = name; shot.lifetime = .keepAlways; add(shot)
        }
        keep("picture-editor")
        app.buttons["testTheme"].tap()
        XCTAssertTrue(app.buttons["testBack"].waitForExistence(timeout: 8))
        keep("picture-home")
        app.buttons["tab-Library"].firstMatch.tapHere(in: app)
        keep("picture-library")
        app.buttons["testBack"].firstMatch.tapHere(in: app)
        XCTAssertTrue(app.buttons["pictureRemove"].waitForExistence(timeout: 8))
        app.buttons["pictureRemove"].tapHere(in: app)
        XCTAssertTrue(app.sliders["pictureFade"].waitForNonExistence(timeout: 5), "the picture stayed")
    }

    /// A photo makes a whole theme: behind it, colours to match, the cover
    /// small and out of the way; then it can be moved and zoomed.
    func testAPhotoMakesATheme() {
        executionTimeAllowance = 600
        app.terminate()
        app.launchArguments = ["-demo", "-demoArt", "-demoPicture", "-demoPlaying", "-theme", "midnight", "-newThemeEditor", "YES", "-easyThemeMaker", "NO", "-editorMoreOptions", "YES"]
        app.launch()
        app.buttons["settingsButton"].tap()
        app.buttons["themesRow"].tap()
        XCTAssertTrue(app.buttons["newTheme"].waitForExistence(timeout: 5))
        app.buttons["newTheme"].firstMatch.tap()
        XCTAssertTrue(app.buttons["start-photo"].waitForExistence(timeout: 8), "no photo to start from")
        func keep(_ name: String) {
            sleep(2)
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = name; shot.lifetime = .keepAlways; add(shot)
        }
        app.buttons["start-photo"].tap()
        // One simple step first: moods, darker, and it's done or there's more.
        XCTAssertTrue(app.sliders["photoDarker"].waitForExistence(timeout: 12), "no step for the photo")
        XCTAssertTrue(app.buttons["photoUse"].isHittable, "no way to use it as it is")
        keep("photo-place")
        app.buttons["photoCancel"].tap()
        XCTAssertTrue(app.buttons["saveTheme"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["pictureHidesCover"].waitForExistence(timeout: 2), "Cancel kept the photo")
        app.buttons["start-photo"].tap()
        XCTAssertTrue(app.buttons["photoMore"].waitForExistence(timeout: 12))
        app.buttons["photoMore"].tap()
        XCTAssertTrue(app.buttons["saveTheme"].waitForExistence(timeout: 8))
        keep("photo-theme")
        // More of the photo, and back.
        let hides = app.buttons["pictureHidesCover"]
        XCTAssertTrue(hides.isHittable, "the photo's own buttons are out of sight")
        XCTAssertEqual(hides.label, "Show the cover")
        hides.tap(); XCTAssertEqual(hides.label, "Hide the cover")
        keep("photo-with-cover")
        hides.tap(); XCTAssertEqual(hides.label, "Show the cover")
        // The photo as a thing on the page.
        for form in ["taped", "cut", "half", "circle", "full"] {
            let chip = app.buttons["form-\(form)"]
            chip.tapHere(in: app)
            XCTAssertTrue(chip.turnsSelected(), "\(form) wasn't put on"); sleep(2)
            keep("photo-form-\(form)")
        }
        // One more for tomorrow, and back to one.
        app.buttons["photoAddDay"].tapHere(in: app)
        let second = app.buttons["photoDay-0"]
        XCTAssertTrue(second.waitForExistence(timeout: 12), "no second photo")
        sleep(2); keep("photo-days")
        app.buttons["pictureRemove"].tapHere(in: app)
        XCTAssertTrue(second.waitForNonExistence(timeout: 5)); XCTAssertTrue(hides.exists, "the first photo went too")
        // Finished moods made of the photo, each a tap away.
        for mood in ["night", "day", "print", "poster", "plain"] {
            let chip = app.buttons["mood-\(mood)"]
            XCTAssertTrue(chip.waitForExistence(timeout: 8), "no \(mood)")
            chip.tapHere(in: app)
            XCTAssertTrue(chip.turnsSelected(within: 25), "\(mood) wasn't put on")
            keep("mood-\(mood)")
        }
        app.buttons["tool-cover"].tap()
        XCTAssertTrue(app.buttons["layout-none"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["layout-none"].isSelected, "the cover is still in the photo's way")
        // Letters with character, big and in capitals, over a worn page.
        app.buttons["tool-title"].tap()
        for id in ["face-soul", "size-huge", "title-caps", "artist-script"] {
            app.buttons[id].tapHere(in: app); sleep(1)
            XCTAssertTrue(app.buttons[id].isSelected, "\(id) isn't lit")
        }
        app.buttons["tool-background"].tap()
        app.buttons["bg-grain"].tapHere(in: app)
        XCTAssertTrue(app.buttons["bg-grain"].isSelected)
        keep("photo-soul")
        app.bring(app.buttons["pictureMove"], below: app.buttons["tool-background"])
        app.buttons["pictureMove"].tapHere(in: app)
        XCTAssertTrue(app.sliders["pictureZoom"].waitForExistence(timeout: 8), "the picture can't be moved")
        app.sliders["pictureZoom"].slide(to: 0.15)
        keep("photo-move")
        XCTAssertTrue(app.descendants(matching: .any)["pictureBack"].firstMatch.exists, "no way to put it back")
        app.descendants(matching: .any)["pictureDone"].firstMatch.tap()
        XCTAssertTrue(app.buttons["saveTheme"].waitForExistence(timeout: 8))
        app.buttons["editorFullSize"].tap()
        keep("photo-full")
        app.descendants(matching: .any)["fullPreview"].firstMatch.tap()
        XCTAssertTrue(app.buttons["editorUndo"].waitForExistence(timeout: 8))
        // Undo takes back the whole photo in one step too.
        for _ in 0..<45 where app.buttons["editorUndo"].isEnabled { app.buttons["editorUndo"].tap() }
        XCTAssertFalse(app.buttons["editorUndo"].isEnabled, "it never ran out of steps")
        app.buttons["tool-cover"].tap()
        XCTAssertFalse(app.buttons["layout-none"].isSelected, "Undo kept the photo's layout")
    }

    /// The short way: a photo, a mood, a little darker, "Use this", and it's on.
    func testAPhotoThemeInThreeTaps() {
        app.terminate()
        app.launchArguments = ["-demo", "-demoArt", "-demoPicture", "-demoPlaying", "-demoFresh", "-newThemeEditor", "YES", "-easyThemeMaker", "NO"]
        app.launch()
        app.buttons["settingsButton"].tap()
        app.buttons["themesRow"].tap()
        XCTAssertTrue(app.buttons["newTheme"].waitForExistence(timeout: 5))
        app.buttons["newTheme"].firstMatch.tap()
        XCTAssertTrue(app.buttons["start-photo"].waitForExistence(timeout: 8))
        app.buttons["start-photo"].tap()
        let darker = app.sliders["photoDarker"]
        XCTAssertTrue(darker.waitForExistence(timeout: 12), "no step for the photo")
        func keep(_ name: String) {
            sleep(2)
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = name; shot.lifetime = .keepAlways; add(shot)
        }
        for mood in ["plain", "night", "day", "print"] {
            let chip = app.buttons["photoMood-\(mood)"]
            XCTAssertTrue(chip.waitForExistence(timeout: 5), "no \(mood)")
            if !chip.isHittable { app.buttons["photoMood-night"].swipeLeft() }
            chip.tapHere(in: app)
            XCTAssertTrue(chip.turnsSelected(within: 60), "\(mood) wasn't put on"); sleep(3)
            keep("photo-step-\(mood)")
        }
        // Shown by hand, the cover stays in every mood.
        let hides = app.buttons["photoHidesCover"]
        XCTAssertFalse(hides.isSelected); hides.tap(); XCTAssertTrue(hides.turnsSelected())
        app.buttons["photoMood-soft"].tapHere(in: app)
        XCTAssertTrue(app.buttons["photoMood-soft"].turnsSelected(within: 60)); XCTAssertTrue(hides.isSelected, "the mood took the cover away")
        keep("photo-step-with-cover")
        hides.tap(); XCTAssertFalse(hides.isSelected)
        keep("photo-step-soft")
        app.buttons["photoMood-print"].tapHere(in: app); XCTAssertTrue(app.buttons["photoMood-print"].turnsSelected(within: 60))
        darker.slide(to: 0.8)
        XCTAssertTrue(app.buttons["photoMood-print"].isSelected, "darker isn't the same mood any more")
        let stage = app.descendants(matching: .any)["photoStage"].firstMatch
        let from = stage.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: 40)))
        // And back, clear of the title, for the pictures that follow.
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -40)))
        keep("photo-step-darker")
        // The other looks, small extras that stay from look to look, and a mix nobody chose.
        for mood in ["neon", "diary", "loud"] {
            let chip = app.buttons["photoMood-\(mood)"]
            for _ in 0..<4 where !chip.isHittable || chip.frame.maxX > app.frame.maxX { app.buttons["photoMood-print"].exists && app.buttons["photoMood-print"].isHittable ? app.buttons["photoMood-print"].swipeLeft() : app.buttons["photoMood-neon"].swipeLeft() }
            chip.tapHere(in: app)
            XCTAssertTrue(chip.turnsSelected(within: 60), "\(mood) wasn't put on"); sleep(3)
            keep("photo-step-\(mood)")
        }
        let moon = app.buttons["photoExtra-moon"], mix = app.buttons["photoMix"]
        moon.tapHere(in: app); XCTAssertTrue(moon.turnsSelected(within: 60), "no moon")
        for n in 1...3 {
            mix.tapHere(in: app)
            XCTAssertTrue(app.buttons["photoMood-mix-\(n)"].turnsSelected(within: 60), "mix \(n) isn't there"); sleep(1)
            keep("photo-step-mix-\(n)")
        }
        let first = app.buttons["photoMood-mix-1"]
        XCTAssertTrue(first.waitForExistence(timeout: 3), "the first mix is gone")
        first.tapHere(in: app); XCTAssertTrue(first.turnsSelected(within: 60))
        XCTAssertTrue(moon.isSelected, "a mix took the moon away")
        // The moon goes with the finger, and is still the same moon.
        let sky = stage.coordinate(withNormalizedOffset: CGVector(dx: 0.84, dy: 0.16))
        sky.press(forDuration: 0.05, thenDragTo: sky.withOffset(CGVector(dx: -4, dy: 42))); sleep(1)
        XCTAssertTrue(moon.isSelected, "moved, it isn't the moon any more")
        keep("photo-step-moon-moved")
        app.buttons["photoUse"].tap()
        let mine = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'theme-custom-'")).firstMatch
        XCTAssertTrue(mine.waitForExistence(timeout: 10), "Use this didn't save it")
        XCTAssertTrue(mine.isSelected, "it isn't the theme in use")
        keep("photo-step-used")
    }

    /// A new look at every tap, for a theme without a photo; what you keep stays, Undo goes back.
    func testNewMixInTheEditor() {
        func keep(_ name: String) {
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = name; shot.lifetime = .keepAlways; add(shot)
        }
        app.terminate()
        app.launchArguments = ["-demo", "-demoArt", "-demoPlaying", "-demoFresh", "-theme", "midnight", "-newThemeEditor", "YES", "-easyThemeMaker", "NO"]
        app.launch()
        app.buttons["settingsButton"].tap()
        app.buttons["themesRow"].tap()
        XCTAssertTrue(app.buttons["newTheme"].waitForExistence(timeout: 5))
        app.buttons["newTheme"].firstMatch.tap()
        let mix = app.buttons["editorMix"]
        XCTAssertTrue(mix.waitForExistence(timeout: 8))
        for n in 1...4 { mix.tapHere(in: app); sleep(2); keep("editor-mix-\(n)") }
        // The last few stay to go back to.
        let recent = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'recentMix-'"))
        XCTAssertEqual(recent.count, 4)
        recent.element(boundBy: 2).tapHere(in: app)
        XCTAssertTrue(recent.element(boundBy: 2).turnsSelected(), "that mix didn't come back")
        keep("editor-mix-back")
        app.buttons["mixKeep-colours"].tapHere(in: app)
        XCTAssertTrue(app.buttons["mixKeep-colours"].turnsSelected())
        mix.tapHere(in: app); sleep(2)
        keep("editor-mix-kept")
        XCTAssertTrue(app.buttons["Undo"].firstMatch.isEnabled, "no way back")
        app.buttons["Undo"].firstMatch.tapHere(in: app)
        XCTAssertTrue(app.buttons["Redo"].firstMatch.waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Redo"].firstMatch.isEnabled, "Undo did nothing")
    }

    /// Touch a part of the picture: its steps are right under it, and they work.
    func testQuickStepsUnderThePicture() {
        app.terminate()
        app.launchArguments = ["-demo", "-demoArt", "-demoPlaying", "-demoFresh", "-theme", "midnight", "-newThemeEditor", "YES", "-easyThemeMaker", "NO"]
        app.launch()
        func keep(_ name: String) {
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = name; shot.lifetime = .keepAlways; add(shot)
        }
        app.buttons["settingsButton"].tap()
        app.buttons["themesRow"].tap()
        XCTAssertTrue(app.buttons["newTheme"].waitForExistence(timeout: 5))
        app.buttons["newTheme"].firstMatch.tap()
        let undo = app.buttons["editorUndo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 8))
        for (part, steps) in [("cover", ["Size-less", "Size-less", "Size-less", "Tilt-left", "Tilt-left"]), ("title", ["Size-more", "Tilt-less"]), ("seek", ["Move-less"]), ("buttons", ["Size-more", "Move-less"])] {
            let there = app.descendants(matching: .any)["canvas-\(part)"].firstMatch
            XCTAssertTrue(there.waitForExistence(timeout: 6), part)
            there.tapHere(in: app)
            for step in steps {
                let button = app.buttons["quick-\(step == "Tilt-left" ? "Tilt-less" : step)"]
                XCTAssertTrue(button.waitForExistence(timeout: 5), "\(part) has no \(step)")
                button.tapHere(in: app); usleep(500_000)
            }
            keep("editor-quick-\(part)")
        }
        XCTAssertTrue(undo.isEnabled)
        app.descendants(matching: .any)["canvas-seek"].firstMatch.tapHere(in: app)
        let hide = app.buttons["quick-hide"]
        XCTAssertTrue(hide.waitForExistence(timeout: 5)); hide.tapHere(in: app)
        XCTAssertTrue(hide.turnsSelected(), "the timeline is still there")
        hide.tapHere(in: app)
        XCTAssertTrue(app.descendants(matching: .any)["canvas-seek"].firstMatch.waitForExistence(timeout: 5), "it didn't come back")
    }

    /// The player's own parts: no timeline, small icons only, bigger buttons; every button still works.
    func testThePlayersPartsCanGo() {
        executionTimeAllowance = 600
        func keep(_ name: String) {
            sleep(1)
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = name; shot.lifetime = .keepAlways; add(shot)
        }
        app.terminate()
        app.launchArguments = ["-demo", "-demoArt", "-demoPlaying", "-demoFresh", "-theme", "midnight", "-newThemeEditor", "YES", "-easyThemeMaker", "NO"]
        app.launch()
        app.buttons["settingsButton"].tap()
        app.buttons["themesRow"].tap()
        XCTAssertTrue(app.buttons["newTheme"].waitForExistence(timeout: 5))
        app.buttons["newTheme"].firstMatch.tap()
        XCTAssertTrue(app.buttons["tool-seek"].waitForExistence(timeout: 8))
        app.buttons["tool-seek"].tap()
        app.buttons["quick-hide"].tapHere(in: app)
        XCTAssertTrue(app.buttons["quick-hide"].turnsSelected())
        XCTAssertFalse(app.descendants(matching: .any)["canvas-seek"].exists, "the timeline is still there")
        app.buttons["tool-buttons"].tap()
        let row = app.descendants(matching: .any)["canvas-buttons"].firstMatch, before = row.frame
        // Under the row of quick steps, or by the home bar, no finger reaches it.
        func reach(_ part: XCUIElement) { app.bring(part, below: app.buttons["quick-Size-more"], by: 6) }
        reach(app.sliders["buttonSize"])
        app.sliders["buttonSize"].slide(to: 0.95); sleep(1)
        XCTAssertGreaterThan(app.sliders["buttonSize"].normalizedSliderPosition, 0.8, "the slider sprang back")
        XCTAssertGreaterThan(row.frame.height, before.height * 1.15, "the buttons didn't grow")
        XCTAssertEqual(row.frame.width, before.width, accuracy: 6, "the buttons went past the edges")
        // At their biggest, in every style, nothing runs past the picture's edges.
        let small = app.descendants(matching: .any)["canvas-title"].firstMatch.frame
        for style in ["bigRound", "square", "outline", "white", "words", "record"] {
            reach(app.buttons["play-\(style)"])
            app.buttons["play-\(style)"].tapHere(in: app)
            XCTAssertTrue(app.buttons["play-\(style)"].turnsSelected(), "\(style) wasn't picked"); sleep(1)
            if style == "words" || style == "record" { keep("editor-play-\(style)") }
            XCTAssertEqual(row.frame.width, before.width, accuracy: 6, "\(style): the buttons went past the edges")
            XCTAssertEqual(app.descendants(matching: .any)["canvas-title"].firstMatch.frame.width, small.width, accuracy: 6, "\(style): the page got wider")
        }
        // Play at the left of its row, and dragged back to the middle.
        let left = app.buttons["buttons-left"], middle = app.buttons["buttons-middle"]
        reach(left); left.tapHere(in: app)
        XCTAssertTrue(left.turnsSelected(), "Play didn't go to the left"); sleep(1)
        XCTAssertEqual(row.frame.width, before.width, accuracy: 6, "left: the buttons went past the edges")
        let there = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: row.frame.midX, dy: row.frame.midY))
        there.press(forDuration: 0.1, thenDragTo: there.withOffset(CGVector(dx: before.width * 0.3, dy: 0)), withVelocity: 200, thenHoldForDuration: 0.2)
        XCTAssertTrue(middle.turnsSelected(), "Play can't be dragged sideways")
        left.tapHere(in: app); XCTAssertTrue(left.turnsSelected())
        reach(app.buttons["buttons-quiet"])
        app.buttons["buttons-quiet"].tapHere(in: app)
        XCTAssertTrue(app.buttons["buttons-quiet"].turnsSelected())
        // Dragged up onto the cover in the picture, the buttons stay there and still work.
        let low = row.frame
        let on = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: low.midX, dy: low.midY))
        on.press(forDuration: 0.1, thenDragTo: on.withOffset(CGVector(dx: 0, dy: -90)), withVelocity: 200, thenHoldForDuration: 0.2); sleep(1)
        XCTAssertLessThan(row.frame.midY, low.midY - 25, "the buttons didn't move up")
        keep("editor-bare-player")
        app.buttons["saveTheme"].tap()
        XCTAssertTrue(app.buttons["newTheme"].waitForExistence(timeout: 8))
        app.terminate()
        app.launchArguments = ["-demo", "-demoArt", "-demoPlaying"]
        app.launch()
        app.descendants(matching: .any)["miniPlayer"].firstMatch.tapHere(in: app)
        let speed = app.buttons["speedButton"], queue = app.buttons["queueButton"], words = app.buttons["lyricsButton"]
        XCTAssertTrue(queue.waitForExistence(timeout: 8), "Now Playing didn't open")
        keep("made-bare-player")
        for button in [speed, queue, words, app.buttons["shuffleButton"], app.buttons["repeatButton"], app.buttons["playPause"]] {
            XCTAssertTrue(app.frame.insetBy(dx: 4, dy: 0).contains(button.frame), "\(button) runs off the screen: \(button.frame)")
            XCTAssertTrue(button.isHittable, "\(button) can't be reached") }
        queue.tap()
        XCTAssertTrue(app.descendants(matching: .any)["queueList"].firstMatch.waitForExistence(timeout: 5) || app.staticTexts["Queue"].firstMatch.waitForExistence(timeout: 3), "the queue didn't open")
    }

    /// The lesser options wait behind one row, and stay in sight once opened.
    func testLesserOptionsWaitBehindMore() {
        app.terminate()
        app.launchArguments = ["-demo", "-demoArt", "-demoPlaying", "-demoFresh", "-newThemeEditor", "YES", "-easyThemeMaker", "NO"]
        app.launch()
        app.buttons["settingsButton"].tap()
        app.buttons["themesRow"].tap()
        XCTAssertTrue(app.buttons["newTheme"].waitForExistence(timeout: 5))
        app.buttons["newTheme"].firstMatch.tap()
        XCTAssertTrue(app.buttons["tool-buttons"].waitForExistence(timeout: 8))
        app.buttons["tool-buttons"].tap()
        let more = app.buttons["moreOptions"], metal = app.buttons["play-metal"], volume = app.buttons["buttons-volume"]
        XCTAssertTrue(more.waitForExistence(timeout: 5), "no More options")
        XCTAssertFalse(metal.exists); XCTAssertFalse(volume.exists)
        more.tapHere(in: app)
        XCTAssertTrue(volume.waitForExistence(timeout: 5), "More options showed nothing")
        XCTAssertTrue(metal.exists)
        // Further up the tray by now: XCTest scrolls to it.
        metal.tap()
        XCTAssertTrue(metal.turnsSelected())
        app.buttons["tool-cover"].tap()
        XCTAssertTrue(app.buttons["cover-reflection"].waitForExistence(timeout: 5), "closed again in another tray")
        app.buttons["tool-buttons"].tap()
        app.buttons["moreOptions"].tapHere(in: app)
        XCTAssertTrue(volume.waitForNonExistence(timeout: 5), "Fewer options hid nothing")
        XCTAssertTrue(metal.exists, "the one in use went out of sight")
    }

    /// The cover gets smaller by a slider and goes where a finger takes it;
    /// the title goes onto it, and to a side. Undo puts them back.
    func testCoverAndTitleGoWhereTheyArePut() {
        app.terminate()
        app.launchArguments = ["-demo", "-demoArt", "-demoPlaying", "-demoFresh", "-theme", "midnight", "-newThemeEditor", "YES", "-easyThemeMaker", "NO", "-editorMoreOptions", "YES"]
        app.launch()
        app.buttons["settingsButton"].tap()
        app.buttons["themesRow"].tap()
        XCTAssertTrue(app.buttons["newTheme"].waitForExistence(timeout: 5))
        app.buttons["newTheme"].firstMatch.tap()
        XCTAssertTrue(app.buttons["tool-cover"].waitForExistence(timeout: 8))
        app.buttons["tool-cover"].tap()
        let size = app.sliders["coverSize"], cover = app.descendants(matching: .any)["canvas-cover"].firstMatch
        XCTAssertTrue(size.waitForExistence(timeout: 5), "no slider for the cover's size")
        let big = cover.frame
        app.bring(size, below: app.buttons["tool-cover"], by: 60)
        size.slide(to: 0.3); sleep(2)
        let small = cover.frame
        XCTAssertLessThan(small.width, big.width * 0.8, "the cover didn't get smaller")
        func drag(_ part: XCUIElement, _ dx: CGFloat, _ dy: CGFloat) {
            let from = part.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            from.press(forDuration: 0.1, thenDragTo: from.withOffset(CGVector(dx: dx, dy: dy)), withVelocity: 200, thenHoldForDuration: 0.3)
            sleep(2)
        }
        drag(cover, -20, 0)
        XCTAssertEqual(cover.frame.minX, small.minX - 20, accuracy: 6, "the cover didn't go along")
        let title = app.descendants(matching: .any)["canvas-title"].firstMatch
        let under = title.frame.minY
        drag(title, 0, cover.frame.midY - title.frame.midY)
        XCTAssertTrue(app.buttons["title-onCover"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["title-onCover"].isSelected, "the title didn't go onto the cover")
        XCTAssertLessThanOrEqual(title.frame.minY, under)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "title-on-cover"; shot.lifetime = .keepAlways; add(shot)
        for _ in 0..<12 where app.buttons["editorUndo"].isEnabled { app.buttons["editorUndo"].tap() }
        sleep(1)
        XCTAssertEqual(cover.frame.width, big.width, accuracy: 2, "Undo didn't bring the big cover back")
    }

    /// The cover past the edges, at a slant and in the theme's colour, with
    /// the title at a slant: the buttons still work.
    func testACoverPastTheEdgesTiltedAndPrinted() {
        app.terminate()
        app.launchArguments = ["-demo", "-demoArt", "-demoPlaying", "-demoFresh", "-theme", "midnight", "-newThemeEditor", "YES", "-easyThemeMaker", "NO", "-editorMoreOptions", "YES"]
        app.launch()
        app.buttons["settingsButton"].tap()
        app.buttons["themesRow"].tap()
        XCTAssertTrue(app.buttons["newTheme"].waitForExistence(timeout: 5))
        app.buttons["newTheme"].firstMatch.tap()
        XCTAssertTrue(app.buttons["tool-cover"].waitForExistence(timeout: 8))
        func keep(_ name: String) {
            sleep(2)
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = name; shot.lifetime = .keepAlways; add(shot)
        }
        app.buttons["tool-cover"].tap()
        let cover = app.descendants(matching: .any)["canvas-cover"].firstMatch
        XCTAssertTrue(app.sliders["coverSize"].waitForExistence(timeout: 5))
        let before = cover.frame.width
        app.bring(app.sliders["coverSize"], below: app.buttons["tool-cover"], by: 60)
        app.sliders["coverSize"].slide(to: 1); sleep(1)
        XCTAssertGreaterThan(cover.frame.width, before, "the cover didn't grow past its space")
        // Under the picture, and nowhere else.
        func turn(_ part: String) {
            let left = app.buttons["quick-Tilt-less"]
            XCTAssertTrue(left.waitForExistence(timeout: 5), "\(part) can't be tilted")
            for _ in 0..<2 { left.tapHere(in: app); usleep(500_000) }
            XCTAssertFalse(app.sliders["coverTurn"].exists || app.sliders["titleTurn"].exists, "\(part): Tilt is there twice")
        }
        turn("cover")
        app.buttons["ink-main"].tapHere(in: app); sleep(1)
        XCTAssertTrue(app.buttons["ink-main"].isSelected)
        keep("editor-cover-tilted")
        app.buttons["tool-title"].tap()
        app.buttons["face-poster"].tapHere(in: app)
        app.buttons["size-huge"].tapHere(in: app); sleep(1)
        turn("title")
        keep("editor-title-tilted")
        app.buttons["editorFullSize"].tap()
        keep("made-tilted")
    }

    /// A second colour, wear by a slider and square buttons, each in the picture
    /// at once, and all of it gone again by Undo.
    func testASecondColourWearAndSquareButtons() {
        app.terminate()
        app.launchArguments = ["-demo", "-demoArt", "-demoPlaying", "-theme", "midnight", "-newThemeEditor", "YES", "-easyThemeMaker", "NO", "-editorMoreOptions", "YES"]
        app.launch()
        app.buttons["settingsButton"].tap()
        app.buttons["themesRow"].tap()
        XCTAssertTrue(app.buttons["newTheme"].waitForExistence(timeout: 5))
        app.buttons["newTheme"].firstMatch.tap()
        XCTAssertTrue(app.buttons["tool-colours"].waitForExistence(timeout: 8))
        func keep(_ name: String) {
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = name; shot.lifetime = .keepAlways; add(shot)
        }
        func reach(_ part: XCUIElement) {
            for _ in 0..<6 where !(part.exists && part.isHittable) {
                let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.9))
                from.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.72)), withVelocity: .slow, thenHoldForDuration: 0.1)
            }
        }
        app.buttons["tool-colours"].tap()
        app.buttons["colour-background"].tap()
        let fade = app.buttons["bg-fade"]
        XCTAssertTrue(fade.waitForExistence(timeout: 5), "no second colour to pick")
        reach(fade)
        fade.tapHere(in: app); sleep(1)
        XCTAssertTrue(app.buttons["bg-fade"].isSelected, "the fade didn't switch on")
        keep("fade-colours")
        app.buttons["tool-background"].tap()
        reach(app.buttons["bg-grain"])
        app.buttons["bg-grain"].tapHere(in: app); sleep(1)
        let wear = app.sliders["wearSlider"]
        XCTAssertTrue(wear.waitForExistence(timeout: 5), "no slider for the wear")
        reach(wear)
        wear.slide(to: 0.95); sleep(1)
        app.buttons["tool-buttons"].tap()
        app.buttons["play-square"].tapHere(in: app); sleep(1)
        XCTAssertTrue(app.buttons["play-square"].isSelected)
        keep("square-buttons")
        for screen in ["Playing", "Home", "Album"] {
            app.segmentedControls["canvasScreen"].buttons[screen].tap(); sleep(1)
            app.buttons["editorFullSize"].tap(); sleep(3)
            keep("fade-\(screen)")
            app.descendants(matching: .any)["fullPreview"].firstMatch.tap()
            XCTAssertTrue(app.buttons["editorUndo"].waitForExistence(timeout: 8))
        }
        for _ in 0..<12 where app.buttons["editorUndo"].isEnabled { app.buttons["editorUndo"].tap() }
        app.buttons["tool-buttons"].tap()
        XCTAssertFalse(app.buttons["play-square"].isSelected, "Undo kept the square button")
    }

    /// A record sleeve and a poster, as the artist wanted them.
    func testThemesWithCharacter() {
        app.terminate()
        app.launchArguments = ["-demo", "-demoArt", "-demoPlaying", "-theme", "midnight", "-newThemeEditor", "YES", "-easyThemeMaker", "NO", "-editorMoreOptions", "YES"]
        app.launch()
        app.buttons["settingsButton"].tap()
        app.buttons["themesRow"].tap()
        XCTAssertTrue(app.buttons["newTheme"].waitForExistence(timeout: 5))
        func make(_ name: String, _ steps: [(String, [String])]) {
            app.buttons["newTheme"].firstMatch.tap()
            for (tool, ids) in steps {
                XCTAssertTrue(app.buttons["tool-\(tool)"].waitForExistence(timeout: 8))
                app.buttons["tool-\(tool)"].tap(); sleep(1)
                for id in ids {
                    let chip = app.buttons[id]
                    XCTAssertTrue(chip.waitForExistence(timeout: 5), "no \(id)")
                    chip.tapHere(in: app)
                }
            }
            for screen in ["Playing", "Home", "Album"] {
                app.segmentedControls["canvasScreen"].buttons[screen].tap(); sleep(1)
                app.buttons["editorFullSize"].tap(); sleep(3)
                let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
                shot.name = "\(name)-\(screen)"; shot.lifetime = .keepAlways; add(shot)
                app.descendants(matching: .any)["fullPreview"].firstMatch.tap()
                XCTAssertTrue(app.buttons["BackButton"].firstMatch.waitForExistence(timeout: 5))
            }
            app.buttons["BackButton"].firstMatch.tap()
            XCTAssertTrue(app.buttons["newTheme"].waitForExistence(timeout: 8))
        }
        make("sleeve", [("colours", ["colours-ready", "palette-soul"]), ("background", ["bg-grain"]),
                        ("title", ["face-soul", "size-large"]), ("buttons", ["play-bigRound"]), ("pages", ["home-covers", "header-banner"])])
        make("poster", [("colours", ["colours-ready", "palette-bold-print"]),
                        ("title", ["face-poster", "size-huge", "title-caps", "title-onCover"]), ("buttons", ["play-bare"]), ("pages", ["home-list", "header-split"])])
    }

    /// Finished looks to start from, each with where to go next.
    func testFinishedLooksToStartFrom() {
        app.terminate()
        app.launchArguments = ["-demo", "-demoArt", "-demoPlaying", "-theme", "midnight", "-newThemeEditor", "YES", "-easyThemeMaker", "NO", "-editorMoreOptions", "YES"]
        app.launch()
        app.buttons["settingsButton"].tap()
        app.buttons["themesRow"].tap()
        XCTAssertTrue(app.buttons["newTheme"].waitForExistence(timeout: 5))
        app.buttons["newTheme"].firstMatch.tap()
        func keep(_ name: String) {
            sleep(2)
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = name; shot.lifetime = .keepAlways; add(shot)
        }
        for look in ["sleeve", "concrete", "record", "gig", "neon", "lamp", "diary"] {
            let chip = app.buttons["template-look-\(look)"]
            XCTAssertTrue(chip.waitForExistence(timeout: 8), "no \(look)")
            if !chip.isHittable { app.bring(chip, below: app.buttons["tool-start"]) }
            chip.tapHere(in: app); sleep(1)
            XCTAssertTrue(chip.isSelected, "\(look) wasn't put on")
            if look == "record" { keep("editor-look-picked") }
            app.buttons["editorFullSize"].tap()
            keep("made-look-\(look)")
            app.descendants(matching: .any)["fullPreview"].firstMatch.tap()
            XCTAssertTrue(app.buttons["editorFullSize"].waitForExistence(timeout: 5))
        }
        let next = app.buttons["next-colours"]
        XCTAssertTrue(next.exists, "nowhere to go next")
        next.tapHere(in: app)
        XCTAssertTrue(app.buttons["colours-ready"].waitForExistence(timeout: 5), "the colours didn't open")
    }

    /// Every icon color is there to see, and the app's own is the one in use.
    func testAppIconsCanBePicked() {
        app.buttons["settingsButton"].tap()
        let row = app.buttons["appIconRow"]
        app.scrollOn(to: row, pages: 4)
        row.tap()
        XCTAssertTrue(app.buttons["icon-Green"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["icon-Green"].isSelected)
        sleep(1)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "app-icons"; shot.lifetime = .keepAlways; add(shot)
        for name in ["Green", "LogoBlue", "LogoBlack", "Midnight", "Ember"] {
            if name == "Midnight" { app.scrollOn(to: app.buttons["icon-Ember"], pages: 3) }
            XCTAssertTrue(app.buttons["icon-\(name)"].waitForExistence(timeout: 5), name)
        }
        XCTAssertEqual(app.switches["iconMatchesTheme"].value as? String, "0", "the icon changes by itself without being asked")
        app.scrollOn(to: app.buttons["icon-Christmas"], pages: 7)
        XCTAssertTrue(app.buttons["icon-Christmas"].isHittable)
        let more = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        more.name = "app-icons-more"; more.lifetime = .keepAlways; add(more)
    }

    /// VoiceOver reads a whole row as one button: its name and what it is, no symbol names.
    func testRowsAreReadWhole() {
        XCTAssertTrue(app.buttons["Liked Songs"].firstMatch.waitForExistence(timeout: 5), "Home's tile for Liked Songs isn't read by its name")
        app.buttons["tab-Library"].tap()
        for name in ["Liked Songs, Playlist", "Playlist 2, Demo user"] {
            XCTAssertTrue(app.buttons[name].firstMatch.waitForExistence(timeout: 5), "no row read as \(name)")
        }
        app.buttons["Playlist 2, Demo user"].firstMatch.tap()
        let song = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Playlist 2 song 2 with' AND label CONTAINS 'Artist 2'")).firstMatch
        XCTAssertTrue(song.waitForExistence(timeout: 8), "a song isn't read with its artist")
    }

    /// What you play most, at the foot of Home: songs, then artists, whose pages open.
    func testWhatYouPlayMost() {
        let row = app.buttons["topMusic"]
        // Above the mini player: behind the bars a tap lands on them.
        let bars = app.buttons["miniSave"].frame.minY - 12
        for _ in 0..<6 where !row.isHittable || row.frame.maxY > bars { app.scrollOn() }
        XCTAssertTrue(row.isHittable && row.frame.maxY <= bars, "no way to it on Home")
        row.tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Top song 1 with'")).firstMatch.waitForExistence(timeout: 5), "no songs")
        app.buttons["1 year"].tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Top song 1 with'")).firstMatch.waitForExistence(timeout: 5))
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "top-music"; shot.lifetime = .keepAlways; add(shot)
        app.buttons["topArtists"].tap()
        let artist = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Artist 1'")).firstMatch
        XCTAssertTrue(artist.waitForExistence(timeout: 5), "no artists")
        artist.tap()
        XCTAssertTrue(app.buttons["artistFollow"].waitForExistence(timeout: 5), "an artist doesn't open")
    }

    /// Taps on a widget lead to the right place.
    func testWidgetLinksOpenTheirPlace() {
        for (link, tab) in [("search", "tab-Search"), ("library", "tab-Library")] {
            app.terminate()
            app.launchArguments = ["-demo", "-demoLink", link]
            app.launch()
            let button = app.buttons[tab]
            XCTAssertTrue(button.waitForExistence(timeout: 10))
            let there = expectation(for: NSPredicate(format: "isSelected == true"), evaluatedWith: button)
            wait(for: [there], timeout: 5)
        }
    }

    /// A friend's code opens the theme to look at, whatever is on the screen; it is
    /// yours only after Add, and then has a code of its own.
    func testAThemeComesInByItsCode() {
        app.terminate()
        // No "-theme": it would win over the theme added here.
        app.launchArguments = ["-demo", "-demoArt", "-demoPlaying", "-demoFresh"]
        app.launch()
        let link = URL(string: "spotifast-theme://add/Hc3BDsIgDAbgVzH1ymEyQohHdLyAvkCFqmSOGWBqYnx3y27t9_9Nv1Cec41XLPV8p4lgvxOQsA1w8pgShU0hBAEX9OMtz0sKHG07LaW0zDU-aIVjr1TXgD61wWCcdoYhxKntxtnetgv0ntJakcNBWc2UMcSl8G8poBCNFjPnb3wR_P4")!
        func keep(_ name: String) {
            sleep(1)
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = name; shot.lifetime = .keepAlways; add(shot)
        }
        /// As the Camera does it, by way of iOS. `app.open` starts the app without the link.
        func scan() {
            XCUIDevice.shared.system.open(link)
            let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Open"]
            if ask.waitForExistence(timeout: 3) { ask.tap() }
        }
        let addIt = app.buttons["addTheme"], page = app.navigationBars["Scanned sea"]
        // The app wasn't running: the code starts it.
        app.terminate()
        scan()
        XCTAssertTrue(addIt.waitForExistence(timeout: 15), "nothing showed when the code started the app")
        XCTAssertTrue(page.exists, "not the theme in the code")
        keep("code-1-came-in")
        if #available(iOS 18.0, *), UIDevice.current.userInterfaceIdiom != .pad, app.frame.height > 800 {
            XCTAssertGreaterThan(app.buttons["addTheme"].frame.minY, app.frame.height * 0.15, "a whole page for half a page of theme")
        }
        // One colour from edge to edge; the theme's picture stands on the left.
        let sheet = XCUIScreen.main.screenshot().image, width = app.frame.width, low = app.frame.height * 0.9
        if let edge = pixel(sheet, CGPoint(x: page.frame.minX + 3, y: low), width), let middle = pixel(sheet, CGPoint(x: page.frame.maxX - 30, y: low), width) {
            XCTAssertLessThan(abs(edge.0 - middle.0) + abs(edge.1 - middle.1) + abs(edge.2 - middle.2), 6, "a strip down the page's side")
        }
        page.buttons["Cancel"].tap()
        XCTAssertTrue(page.waitForNonExistence(timeout: 5), "Cancel didn't close it")
        // iOS started it without the made-up music.
        app.terminate()
        app.launch()
        openNowPlaying()
        scan()
        XCTAssertTrue(addIt.waitForExistence(timeout: 10), "the scanned theme didn't show over Now Playing")
        page.buttons["Cancel"].tap()
        XCTAssertTrue(page.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["closeNowPlaying"].isHittable, "Now Playing was closed")
        app.buttons["closeNowPlaying"].tap()
        XCTAssertTrue(app.buttons["settingsButton"].waitForExistence(timeout: 5))
        app.buttons["settingsButton"].tap()
        XCTAssertTrue(app.buttons["themesRow"].waitForExistence(timeout: 5))
        app.buttons["themesRow"].tap()
        XCTAssertTrue(app.buttons["newTheme"].waitForExistence(timeout: 5))
        let mine = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'more-'")).firstMatch
        XCTAssertFalse(mine.exists, "added without a tap on Add")
        scan()
        XCTAssertTrue(addIt.waitForExistence(timeout: 10), "the scanned theme didn't show over Settings")
        addIt.tap()
        // Themes is still open under it, with the new one in.
        XCTAssertTrue(mine.waitForExistence(timeout: 5), "Add didn't add it")
        mine.tap()
        XCTAssertTrue(app.buttons["Show a code to scan"].waitForExistence(timeout: 5), "no code for a theme of yours")
        app.buttons["Show a code to scan"].tap()
        XCTAssertTrue(app.images["themeCode"].waitForExistence(timeout: 5), "no code shown")
        XCTAssertTrue(app.buttons["shareThemeCode"].exists)
        keep("code-2-to-scan")
        app.buttons["Done"].firstMatch.tap()
    }

    /// To someone new a friend's theme comes in over the setup, and adding it picks the look.
    func testAFriendsThemeInTheSetup() {
        app.terminate()
        app.launchArguments = ["-demo", "-demoFresh", "-demoSetup", "-demoSignedOut"]
        app.launch()
        XCTAssertTrue(app.buttons["setupUseLook"].waitForExistence(timeout: 15), "no setup")
        XCUIDevice.shared.system.open(URL(string: "spotifast-theme://add/Hc3BDsIgDAbgVzH1ymEyQohHdLyAvkCFqmSOGWBqYnx3y27t9_9Nv1Cec41XLPV8p4lgvxOQsA1w8pgShU0hBAEX9OMtz0sKHG07LaW0zDU-aIVjr1TXgD61wWCcdoYhxKntxtnetgv0ntJakcNBWc2UMcSl8G8poBCNFjPnb3wR_P4")!)
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Open"]
        if ask.waitForExistence(timeout: 3) { ask.tap() }
        let addIt = app.buttons["addTheme"]
        XCTAssertTrue(addIt.waitForExistence(timeout: 10), "the theme didn't show over the setup")
        addIt.tap()
        XCTAssertTrue(app.buttons["setupLater"].waitForExistence(timeout: 8), "adding a theme didn't pick the look")
        sleep(1)
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "setup-friends-theme"; shot.lifetime = .keepAlways; add(shot)
    }

    /// Lyrics on the Lock Screen is there to switch on, and off by itself.
    func testLyricsOnTheLockScreenAreOffByDefault() throws {
        app.openSettings("lyrics")
        let inPlayer = app.switches["lyricsInPlayer"]
        for _ in 0..<8 where !inPlayer.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertEqual(inPlayer.value as? String, "0", "words in Apple's player without being asked for")
        inPlayer.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        XCTAssertTrue(inPlayer.turnsTo("1"), "the switch stayed off")
        let peek = app.descendants(matching: .any)["playerPeek"].firstMatch
        XCTAssertTrue(peek.exists && peek.label.contains("the line being sung"), "the preview doesn't follow the switch")
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "lyrics-outside"; shot.lifetime = .keepAlways; add(shot)
        // The switches that come with it can lie below the screen's foot.
        for id in ["nextLineInPlayer", "lyricsInCar"] {
            let more = app.switches[id]
            for _ in 0..<4 where !more.exists { app.swipeUp(velocity: .slow) }
            XCTAssertEqual(more.value as? String, "0", "\(id): on without being asked for")
        }
        XCTAssertTrue(app.descendants(matching: .any)["albumPlaceInPlayer"].exists, "no choice for the album's place")
        let between = app.descendants(matching: .any)["betweenLyrics"].firstMatch
        for _ in 0..<4 where !(between.exists && between.isHittable) { app.swipeUp(velocity: .slow) }
        between.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)).tap()
        app.buttons["Your own words"].firstMatch.tap()
        XCTAssertTrue(app.textFields["betweenLyricsOwn"].waitForExistence(timeout: 4), "nowhere to write them")
        app.swipeDown(velocity: .slow)
        let below = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        below.name = "lyrics-outside-more"; below.lifetime = .keepAlways; add(below)
        // The car's display: Custom brings a number to set.
        app.buttons["BackButton"].firstMatch.tapHere(in: app)
        app.buttons["settings-car"].tapHere(in: app)
        let car = app.descendants(matching: .any)["carDisplayWidth"].firstMatch
        // Slowly: a quick swipe goes right past it.
        for _ in 0..<6 where !(car.exists && car.isHittable) { app.swipeUp(velocity: .slow) }
        car.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)).tap()
        app.buttons["Custom"].firstMatch.tap()
        // It opens below the row, maybe past the screen's foot.
        let number = app.descendants(matching: .any)["carDisplayCustom"].firstMatch
        for step in 0..<3 where !app.text("24 characters").firstMatch.exists {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)))
            sleep(1)
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = "car-display-step-\(step)"; shot.lifetime = .keepAlways; add(shot)
        }
        print("Car display number: \(number.exists), \(app.steppers.count) steppers, text \(app.text("24 characters").firstMatch.exists)")
        XCTAssertTrue(app.text("24 characters").firstMatch.waitForExistence(timeout: 5), "no number to set")
        // One that only peeks in at the foot is under iOS's home bar.
        let less = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'decrement'")).firstMatch
        for _ in 0..<3 where less.frame.maxY > app.frame.maxY - 60 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)))
            sleep(1)
        }
        less.tap()
        XCTAssertTrue(app.text("23 characters").firstMatch.waitForExistence(timeout: 5), "the number doesn't change")
        let width = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        width.name = "car-display"; width.lifetime = .keepAlways; add(width)
        app.buttons["BackButton"].firstMatch.tapHere(in: app)
        app.buttons["settings-lyrics"].tapHere(in: app)
        _ = inPlayer.waitForExistence(timeout: 5)
        for _ in 0..<4 where !inPlayer.isHittable { app.swipeDown(velocity: .slow) }
        inPlayer.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        XCTAssertTrue(inPlayer.turnsTo("0"), "it can't be switched off")
        let toggle = app.switches["lyricsActivity"]
        app.scrollOn(to: toggle, pages: 5)
        // Only the app file with widgets has it.
        try XCTSkipUnless(toggle.exists, "this build has no widgets")
        XCTAssertEqual(toggle.value as? String, "0")
    }

    /// The Canvas in Apple's own player: the test phone is locked for real, and
    /// iOS has to have come for the video.
    func testTheCanvasIsOnTheLockScreen() throws {
        guard #available(iOS 26, *) else { throw XCTSkip("iOS 26 only") }
        app.terminate()
        app.launchArguments = ["-demo", "-demoArt", "-demoLyrics", "-demoPlaying", "-demoSound", "-demoCanvas", "-canvasOnLock", "YES"]
        app.launch()
        func picture(_ name: String) {
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = "lock-\(name)"; shot.lifetime = .keepAlways; add(shot)
        }
        func step() -> String {
            let words = app.staticTexts["canvasOnLockStep"]
            app.openSettings("nowPlaying")
            for _ in 0..<20 where !words.isHittable { app.swipeUp(velocity: .slow) }
            return words.exists ? words.label : "not there"
        }
        let ready = step()
        picture("settings")
        XCTAssertTrue(ready.contains("ready") || ready.contains("taken"), ready)
        let lock = NSSelectorFromString("pressLockButton")
        try XCTSkipUnless(XCUIDevice.shared.responds(to: lock), "this Xcode can't lock the phone")
        XCUIDevice.shared.perform(lock); sleep(3)
        XCUIDevice.shared.perform(lock); sleep(4)
        picture("1")
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        print("LOCK SCREEN\n" + system.debugDescription)
        // The small cover opens the big one.
        let art = system.images.matching(NSPredicate(format: "label CONTAINS[c] 'art' OR identifier CONTAINS[c] 'art'")).firstMatch
        if art.exists, art.isHittable { art.tap(); sleep(3) }
        picture("2"); sleep(1); picture("3")
        app.activate(); sleep(3)
        let words = app.staticTexts["canvasOnLockStep"]
        picture("after")
        XCTAssertTrue(words.waitForExistence(timeout: 5), "Settings has gone")
        // The Simulator's Lock Screen (iOS 26.5) shows no player at all, so iOS never comes for it there.
        try XCTSkipUnless(words.label.contains("taken"), "only a real phone shows the player: " + words.label)
    }

    /// Every visualizer behind the buttons and on the mini player, on a dark and a
    /// light theme, without getting in the way of a tap.
    func testVisualizersMoveBehindTheButtons() {
        for (style, theme) in [("bars", "spotifast"), ("wave", "spotifast"), ("twin", "spotifast"), ("blocks", "spotifast"), ("hills", "spotifast"), ("bars", "ember-day"), ("ring", "midnight"), ("ring", "studio-day")] {
            app.terminate()
            app.launchArguments = ["-demo", "-demoArt", "-demoLyrics", "-demoPlaying", "-theme", theme, "-visualizer", style, "-visualizerMini", "YES"]
            app.launch()
            func picture(_ name: String) {
                let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
                shot.name = "visual-\(style)-\(theme)-\(name)"; shot.lifetime = .keepAlways; add(shot)
            }
            let mini = app.text(miniTitle).firstMatch
            XCTAssertTrue(mini.waitForExistence(timeout: 10), style)
            picture("mini")
            mini.tapMini(in: app)
            let queue = app.buttons["queueButton"]
            XCTAssertTrue(queue.waitForExistence(timeout: 5), "\(style): Now Playing didn't open")
            picture("player")
            queue.tap()
            XCTAssertTrue(app.buttons["Clear upcoming"].waitForExistence(timeout: 5), "\(style): it takes the button's tap")
        }
    }

    /// Paused, a wave lies flat: a line across the buttons, unless it goes away.
    func testAVisualizerIsGoneWhenPaused() {
        for style in ["wave", "bars"] {
            app.terminate()
            app.launchArguments = ["-demo", "-demoArt", "-demoPlaying", "-theme", "midnight", "-visualizer", style]
            app.launch()
            let mini = app.text(miniTitle).firstMatch
            XCTAssertTrue(mini.waitForExistence(timeout: 10), style)
            mini.tapMini(in: app)
            let play = app.buttons["playPause"]
            XCTAssertTrue(play.waitForExistence(timeout: 5), "\(style): Now Playing didn't open")
            sleep(1)
            let area = play.frame, width = app.frame.width
            /// The biggest step between one point and the next, down the left edge beside
            /// the buttons. In a few places: one alone can fall between two bars.
            func step(_ name: String) -> Int {
                let shot = XCUIScreen.main.screenshot(), kept = XCTAttachment(screenshot: shot)
                kept.name = "visual-\(style)-\(name)"; kept.lifetime = .keepAlways; add(kept)
                var most = 0
                for x in stride(from: CGFloat(3), through: 13, by: 2) {
                    var last: Int?
                    for y in stride(from: area.minY - 20, to: area.maxY + 30, by: 1) {
                        guard let c = pixel(shot.image, CGPoint(x: x, y: y), width) else { continue }
                        if let last { most = max(most, abs(c.1 - last)) }
                        last = c.1
                    }
                }
                return most
            }
            XCTAssertGreaterThan(step("playing"), 8, "\(style): nothing moves behind the buttons")
            play.tap()
            sleep(4)
            XCTAssertLessThan(step("paused"), 6, "\(style): still there with the music paused")
            play.tap()
            // A quiet moment of the song has low bars at the edge: a few looks.
            var back = 0
            for _ in 0..<4 where back <= 8 { sleep(2); back = step("again") }
            XCTAssertGreaterThan(back, 8, "\(style): it didn't come back")
        }
    }

    /// None until one is picked; the mini player's switch comes with it.
    func testAVisualizerIsPickedInSettings() {
        app.openSettings("nowPlaying")
        let picker = app.buttons["visualizer"]
        app.scrollOn(to: picker, pages: 14)
        XCTAssertFalse(app.switches["visualizerMini"].exists)
        picker.tap()
        let choice = app.buttons["Neon wave"]
        XCTAssertTrue(choice.waitForExistence(timeout: 5))
        choice.tap()
        let peek = app.descendants(matching: .any)["visualizerPeek"].firstMatch
        XCTAssertTrue(peek.waitForExistence(timeout: 5), "no preview of the visualizer")
        XCTAssertEqual(peek.label, "Neon wave visualizer")
        let mini = app.switches["visualizerMini"]
        // It comes in under the picker, which may be the last row on the screen.
        if !mini.waitForExistence(timeout: 3) { app.scrollOn(to: mini, pages: 2) }
        XCTAssertTrue(mini.waitForExistence(timeout: 5), "no switch for the mini player")
        XCTAssertEqual(mini.value as? String, "0")
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "visual-settings"; shot.lifetime = .keepAlways; add(shot)
    }

    /// The queue becomes a playlist of yours, named as you like.
    func testTheQueueSavesAsAPlaylist() {
        app.text(miniTitle).firstMatch.tapMini(in: app)
        XCTAssertTrue(app.buttons["queueButton"].waitForExistence(timeout: 5))
        app.buttons["queueButton"].tap()
        let save = app.buttons["saveQueue"]
        XCTAssertTrue(save.waitForExistence(timeout: 5), "no Save as playlist")
        XCTAssertTrue(app.buttons["Clear upcoming"].isHittable, "the two buttons don't fit")
        save.tap()
        let confirm = app.alerts.buttons["Save"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "nothing asks for a name")
        confirm.tap()
        let said = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Saved to '"))
        XCTAssertTrue(said.firstMatch.waitForExistence(timeout: 5), "nothing says it was saved")
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "queue-saved"; shot.lifetime = .keepAlways; add(shot)
        // The picture shows where: it's gone again before more can be asked.
    }

    /// Colours alone can be picked for a theme; Undo brings the old ones back.
    func testAPaletteColoursATheme() {
        useNewEditor()
        app.buttons["settingsButton"].tap()
        XCTAssertTrue(app.buttons["themesRow"].waitForExistence(timeout: 5))
        app.buttons["themesRow"].tap()
        XCTAssertTrue(app.buttons["newTheme"].waitForExistence(timeout: 5))
        app.buttons["newTheme"].tap()
        XCTAssertTrue(app.buttons["tool-colours"].waitForExistence(timeout: 5), "no colours to start from")
        app.buttons["tool-colours"].tap()
        // Every colour has a name and says what it paints.
        for part in ["background", "accent", "text", "dim", "tile"] {
            app.buttons["colour-\(part)"].tap()
            XCTAssertTrue(app.buttons["colour-\(part)"].isSelected, "\(part) wasn't picked")
            XCTAssertFalse(app.staticTexts["colourPaints"].label.isEmpty)
        }
        app.buttons["colours-ready"].tap()
        let mocha = app.buttons["palette-mocha"]
        XCTAssertTrue(mocha.waitForExistence(timeout: 5))
        mocha.tap()
        XCTAssertTrue(mocha.isSelected, "the palette wasn't put on")
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "editor-palettes"; shot.lifetime = .keepAlways; add(shot)
        app.buttons["editorUndo"].tap()
        XCTAssertFalse(mocha.isSelected, "Undo kept the palette")
    }

    /// Without internet a bar says so above the tabs, which still work.
    func testNoInternetIsSaid() {
        XCTAssertFalse(app.descendants(matching: .any)["offlineBar"].exists)
        app.terminate()
        app.launchArguments = ["-demo", "-demoOffline"]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["offlineBar"].waitForExistence(timeout: 10), "nothing says there's no internet")
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "offline"; shot.lifetime = .keepAlways; add(shot)
        app.buttons["tab-Library"].tap()
        XCTAssertTrue(app.buttons["libraryLayout"].waitForExistence(timeout: 5))
    }

    /// An album of two discs says where each starts, marks explicit songs,
    /// and ends with its date and label.
    func testAnAlbumPageShowsDiscsAndItsDetails() {
        app.buttons["tab-Library"].tap()
        app.buttons["Albums"].tap()
        let album = app.text("Album 1").firstMatch
        XCTAssertTrue(album.waitForExistence(timeout: 5))
        album.tapHere(in: app)
        XCTAssertTrue(app.descendants(matching: .any)["disc-1"].waitForExistence(timeout: 8), "no Disc 1")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Explicit'")).firstMatch.exists, "no explicit mark")
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "album-discs"; shot.lifetime = .keepAlways; add(shot)
        let foot = app.descendants(matching: .any)["albumFoot"].firstMatch
        app.scrollOn(to: foot, pages: 6)
        XCTAssertTrue(foot.exists, "no release date at the end")
        let end = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        end.name = "album-foot"; end.lifetime = .keepAlways; add(end)
    }

    /// The Developer tools stay on a page of their own, out of the way of
    /// everyone who only wants the music; so do the set-up fields.
    func testSettingsKeepsToolsOnTheirOwnPages() {
        app.buttons["settingsButton"].tap()
        let account = app.buttons["accountRow"]
        XCTAssertTrue(account.waitForExistence(timeout: 5), "no Account")
        // The first page is rows that open, nothing to read or switch.
        XCTAssertEqual(app.switches.count, 0, "a switch on Settings' first page")
        for _ in 0..<12 where !app.buttons["developerRow"].exists {
            for id in ["shareLog", "canvasTest", "pairLink", "gapCount"] {
                XCTAssertFalse(app.descendants(matching: .any)[id].exists, "\(id) is on Settings' first page")
            }
            app.swipeUp()
        }
        XCTAssertTrue(app.buttons["developerRow"].exists, "no Developer page")
    }

    /// Settings shows what the app stores, lets you pick how much, and clears
    /// it with one tap, still signed in.
    func testStorageShowsItsSizeAndClears() {
        app.openSettings("storage")
        let clear = app.buttons["clearCache"]
        app.scrollOn(to: clear, pages: 6)
        XCTAssertTrue(clear.waitForExistence(timeout: 3), "no Clear cache in Settings")
        XCTAssertTrue(app.descendants(matching: .any)["storageUsed"].exists, "no size shown")
        XCTAssertTrue(app.descendants(matching: .any)["songCacheSize"].exists, "no size to pick")
        clear.tap()
        let done = NSPredicate(format: "label BEGINSWITH 'Cleared'")
        expectation(for: done, evaluatedWith: clear)
        waitForExpectations(timeout: 10)
    }

    /// Someone new: a look, a code, a key, and into the app.
    func testTheFirstMinute() {
        app.terminate()
        app.launchArguments = ["-demo", "-demoFresh", "-demoSetup", "-demoSignedOut"]
        app.launch()
        let use = app.buttons["setupUseLook"], look = app.descendants(matching: .any)["setupLook"]
        XCTAssertTrue(use.waitForExistence(timeout: 15), "no setup")
        for (at, name) in ["Afterglow", "Midnight", "Moving glass", "Ember"].enumerated() {
            for _ in 0..<10 where !((look.value as? String)?.hasPrefix(name) ?? false) { usleep(300_000) }
            XCTAssertTrue((look.value as? String)?.hasPrefix(name) ?? false, "look \(at) is \(look.value ?? "none"), not \(name)")
            sleep(2)
            keep("setup-\(at + 1)")
            if at < 3 { app.swipeLeft() }
        }
        app.swipeRight()
        XCTAssertTrue(use.isHittable)
        use.tap()
        XCTAssertTrue(app.descendants(matching: .any)["phoneSignInCode"].waitForExistence(timeout: 5), "no code")
        XCTAssertTrue(app.buttons["phoneSignInOpen"].isHittable)
        sleep(1); keep("setup-5-code")
        app.buttons["setupLater"].tap()
        XCTAssertTrue(app.buttons["tab-Home"].waitForExistence(timeout: 5), "Later doesn't lead to the app")
        XCTAssertTrue(app.buttons["signInCard"].waitForExistence(timeout: 5), "Home doesn't offer the sign-in left for later")
        keep("setup-6-home")
    }

    /// The key page, from Settings, and the new user buttons.
    func testTheKeyPageAndStartingFresh() {
        app.terminate()
        app.launchArguments = ["-demo", "-demoSetup", "-demoKey"]
        app.launch()
        let connect = app.buttons["setupConnect"]
        XCTAssertTrue(connect.waitForExistence(timeout: 15), "no key page")
        XCTAssertFalse(connect.isEnabled, "Connect without a key")
        sleep(1); keep("setup-7-key")
        app.buttons["setupCopy"].tap()
        XCTAssertTrue(app.images["Done"].firstMatch.waitForExistence(timeout: 3) || app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Done'")).firstMatch.exists, "no tick after Copy")
        keep("setup-8-copied")
        app.buttons["setupLater"].tap()
        XCTAssertTrue(app.buttons["settingsButton"].waitForExistence(timeout: 5))
        app.buttons["settingsButton"].tap()
        for _ in 0..<12 where !app.buttons["developerRow"].isHittable { app.scrollOn() }
        app.buttons["developerRow"].tap()
        for _ in 0..<12 where !app.buttons["freshErase"].isHittable { app.scrollOn() }
        XCTAssertTrue(app.buttons["freshStart"].exists, "no way to start as a new user")
        keep("setup-9-developer")
        app.buttons["freshErase"].tap()
        XCTAssertTrue(app.alerts.buttons["Cancel"].waitForExistence(timeout: 5), "erases without asking")
        keep("setup-10-erase")
        app.alerts.buttons["Cancel"].tap()
    }

    /// Signed out away from the computer: Home offers a sign-in on the
    /// phone, which shows Spotify's code and a button to its page; Settings
    /// offers the same.
    func testSigningInNeedsNoComputer() {
        app.terminate()
        app.launchArguments = ["-demo", "-demoSignedOut"]
        app.launch()
        let card = app.buttons["signInCard"]
        XCTAssertTrue(card.waitForExistence(timeout: 10), "Home doesn't offer a sign-in when signed out")
        card.tap()
        XCTAssertTrue(app.descendants(matching: .any)["phoneSignInCode"].waitForExistence(timeout: 5), "no code to approve")
        XCTAssertTrue(app.buttons["phoneSignInOpen"].exists, "no way to open Spotify's page")
        app.buttons["setupLater"].tap()
        app.buttons["settingsButton"].tap()
        for _ in 0..<5 where !app.buttons["phoneSignIn"].exists { app.scrollOn() }
        XCTAssertTrue(app.buttons["phoneSignIn"].waitForExistence(timeout: 5), "Settings has no phone sign-in")
    }

    /// The keyboard never stays up over another tab or page, and
    /// scrolling a list puts it away.
    func testKeyboardGoesAwayWhenLeavingOrScrolling() {
        app.buttons["tab-Search"].tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("song")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3))
        app.buttons["tab-Library"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 3), "the keyboard stayed up over Library")
        // Back to Search, type again, then scroll the results.
        app.buttons["tab-Search"].tap()
        field.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3))
        // On the results themselves: a swipe up the middle can start on the keyboard.
        screen(0.5, 0.45).press(forDuration: 0.05, thenDragTo: screen(0.5, 0.2))
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 3), "scrolling didn't put the keyboard away")
        // And on opening a song's page or Now Playing (the field scrolled away: bring it back).
        screen(0.5, 0.3).press(forDuration: 0.05, thenDragTo: screen(0.5, 0.7))
        sleep(1)
        field.tapHere(in: app)
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3))
        if app.buttons["Queue song 1 with a fairly long title"].exists || app.text("Queue song 1 with a fairly long title").firstMatch.exists {
            app.text("Queue song 1 with a fairly long title").firstMatch.tapMini(in: app)
            XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 3), "the keyboard stayed up over Now Playing")
        }
    }

    /// Album pages open as a full page with a back button (not a sheet): a
    /// big cover, the artist with a photo, add to library, more, shuffle, play.
    func testAlbumPageIsAFullPageWithModernHeader() {
        openNowPlaying()
        app.buttons["moreButton"].tap()
        let album = app.buttons["action-goToAlbum"]
        XCTAssertTrue(album.waitForExistence(timeout: 3), "no Go to album")
        album.tap()
        XCTAssertTrue(app.buttons["BackButton"].waitForExistence(timeout: 8), "the album page has no back button (still a sheet?)")
        XCTAssertFalse(app.buttons["Done"].exists, "the album page still opens as a sheet with Done")
        let window = app.windows.firstMatch.frame
        let cover = app.descendants(matching: .any)["pageCover"]
        XCTAssertTrue(cover.waitForExistence(timeout: 3))
        XCTAssertGreaterThan(cover.frame.width, min(window.width * 0.6, 300), "the album cover is small (\(cover.frame.width))")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'albumArtist-'")).firstMatch.exists, "no artist link")
        for id in ["itemMore", "itemShuffleButton", "itemPlayButton"] {
            XCTAssertTrue(app.descendants(matching: .any)[id].exists, "no \(id) on the album page")
        }
        let save = app.buttons["itemSave"]
        XCTAssertTrue(save.waitForExistence(timeout: 5), "no add to library button")
        XCTAssertEqual(save.label, "Add to Your Library")
        save.tap()
        XCTAssertTrue(app.buttons["Remove from Your Library"].waitForExistence(timeout: 3), "adding the album didn't take")
        app.buttons["BackButton"].tap()
        XCTAssertTrue(app.buttons["BackButton"].waitForNonExistence(timeout: 5) || !cover.exists, "back didn't leave the album page")
    }

    /// The artist page: their picture with the name over it, followers,
    /// A song without words has one Sing button too, in the player, over the
    /// whole page and on its side.
    func testOneSingButtonWithoutWords() {
        executionTimeAllowance = 600
        for theme in ["moving-glass", "glass", "midnight", "ember-night"] {
            app.terminate()
            app.launchArguments = ["-demo", "-demoArt", "-demoPlaying", "-theme", theme, "-singLevel", "0"]
            app.launch()
            app.text("Queue song 1 with a fairly long title").firstMatch.tapMini(in: app)
            sleep(2)
            let button = app.buttons["lyricsButton"], words = button.exists ? button : app.text("Lyrics").firstMatch
            guard words.waitForExistence(timeout: 5) else { print("SING \(theme): no way to the words of a song without any"); continue }
            words.tapHere(in: app)
            let sing = app.buttons.matching(identifier: "singButton")
            XCTAssertTrue(app.text("No lyrics found for this song.").firstMatch.waitForExistence(timeout: 12), "\(theme): the words didn't open")
            XCTAssertEqual(sing.count, 1, "\(theme): Sing is there \(sing.count) times")
            if sing.count == 1 { sing.firstMatch.tap(); sleep(1); XCTAssertEqual(sing.firstMatch.value as? String, "On, voice at 0%") }
            keep("sing-no-words-\(theme)")
            XCUIDevice.shared.orientation = .landscapeLeft
            sleep(2)
            XCTAssertEqual(sing.count, 1, "\(theme) on its side: Sing is there \(sing.count) times")
            keep("sing-no-words-\(theme)-side")
            XCUIDevice.shared.orientation = .portrait
            sleep(1)
        }
    }

    /// Sing: a tap turns it on, a drag on it moves only the voice, the player
    /// says it's on, and another tap ends it. On both lyrics pages.
    func testSing() {
        executionTimeAllowance = 600
        for theme in ["moving-glass", "midnight"] {
            app.terminate()
            app.launchArguments = ["-demo", "-demoArt", "-demoPlaying", "-demoLyrics", "-theme", theme, "-singLevel", "0"]
            app.launch()
            app.text("Queue song 1 with a fairly long title").firstMatch.tapMini(in: app)
            let words = theme == "midnight" ? app.text("Lyrics").firstMatch : app.buttons["lyricsButton"]
            XCTAssertTrue(words.waitForExistence(timeout: 8))
            sleep(1)
            words.tapHere(in: app)
            let sing = app.buttons["singButton"]
            XCTAssertTrue(sing.waitForExistence(timeout: 8), "\(theme): no Sing")
            sleep(1)
            keep("sing-0-\(theme)")
            XCTAssertEqual(sing.value as? String, "Off")
            sing.tap()
            // Time enough to be refused.
            sleep(4)
            XCTAssertEqual(sing.value as? String, "On, voice at 0%", "\(theme): Karaoke didn't start")
            XCTAssertTrue(app.buttons["singWord"].firstMatch.exists, "\(theme): nothing says Karaoke is on")
            XCTAssertEqual(sing.label, "Karaoke")
            keep("sing-1-\(theme)")
            let at = sing.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
            at.press(forDuration: 0.1, thenDragTo: at.withOffset(CGVector(dx: 0, dy: -50)), withVelocity: .slow, thenHoldForDuration: 0.5)
            sleep(1)
            let value = sing.value as? String ?? ""
            XCTAssertTrue(value.hasPrefix("On") && value != "On, voice at 0%", "\(theme): the drag moved nothing (\(value))")
            keep("sing-2-\(theme)")
            // All the way up the singer is back: that's off, not on.
            at.press(forDuration: 0.1, thenDragTo: at.withOffset(CGVector(dx: 0, dy: -170)), withVelocity: .slow, thenHoldForDuration: 0.3)
            sleep(1)
            XCTAssertEqual(sing.value as? String, "Off", "\(theme): all the way up it still says on")
            XCTAssertFalse(app.buttons["singWord"].firstMatch.exists, "\(theme): it still says Karaoke")
            keep("sing-2-full-\(theme)")
            sing.tap()
            sleep(1)
            XCTAssertEqual(sing.value as? String, value, "\(theme): it doesn't start where it was")
            sing.tap()
            sleep(1)
            XCTAssertEqual(sing.value as? String, "Off", "\(theme): a tap doesn't end it")
            guard theme == "moving-glass" else { continue }
            // Looking around in the words: the controls step back, then return.
            let play = app.buttons["playPause"]
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5))
            from.press(forDuration: 0.02, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -180)), withVelocity: .default, thenHoldForDuration: 0.1)
            keep("sing-3-around")
            XCTAssertFalse(play.exists && play.isHittable, "the controls lie over the words")
            XCTAssertTrue(play.waitForExistence(timeout: 8) && play.isHittable, "the controls didn't come back")
        }
    }

    /// The artist's page with the name in the middle: the newest record on top,
    /// no numbers, follow and share where they show.
    func testArtistPageInTheMiddle() {
        app.terminate()
        app.launchArguments = ["-demo", "-demoArt", "-theme", "moving-glass"]
        app.launch()
        app.buttons["tab-Library"].tap()
        let artists = app.buttons["Artists"].firstMatch
        XCTAssertTrue(artists.waitForExistence(timeout: 8))
        artists.tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Artist 1'")).firstMatch.tap()
        let follow = app.buttons["artistFollow"], play = app.buttons["itemPlayButton"], latest = app.buttons["latestRelease"]
        XCTAssertTrue(follow.waitForExistence(timeout: 8) && latest.waitForExistence(timeout: 8))
        sleep(1)
        keep("artist-middle-0")
        XCTAssertEqual(play.frame.midX, app.frame.midX, accuracy: 2, "play isn't in the middle")
        XCTAssertTrue(app.staticTexts["Top Songs"].exists)
        XCTAssertLessThan(latest.frame.maxY, app.staticTexts["Top Songs"].frame.minY, "the newest record isn't over the songs")
        // iOS says of its own menus' buttons that they can't be pressed.
        XCTAssertTrue(app.buttons["artistShare"].isHittable && app.frame.contains(app.buttons["itemMore"].frame))
        follow.tap()
        XCTAssertTrue(app.buttons["Following"].waitForExistence(timeout: 3))
        app.scrollOn()
        sleep(1)
        keep("artist-middle-1")
        app.scrollOn(); app.scrollOn()
        XCTAssertEqual(app.buttons.matching(identifier: "latestRelease").count <= 1, true, "the newest record is there twice")
        keep("artist-middle-2")
    }

    /// Follow, Popular songs (5, then more), and rows of releases.
    func testArtistPageHasFollowPopularAndReleaseRows() {
        openNowPlaying()
        app.buttons["moreButton"].tap()
        app.buttons["action-goToAlbum"].tap()
        let artist = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'albumArtist-'")).firstMatch
        XCTAssertTrue(artist.waitForExistence(timeout: 8))
        artist.tap()
        let follow = app.buttons["artistFollow"]
        XCTAssertTrue(follow.waitForExistence(timeout: 8), "no Follow button")
        XCTAssertTrue(app.staticTexts["artistFollowers"].exists, "no follower count")
        XCTAssertTrue(app.staticTexts["Popular"].exists, "no Popular songs")
        follow.tap()
        XCTAssertTrue(app.buttons["Following"].waitForExistence(timeout: 3), "Follow didn't turn into Following")
        let more = app.buttons["popularMore"]
        app.scrollOn(to: more, pages: 3)
        XCTAssertTrue(more.exists, "no See more under Popular")
        let shelf = app.descendants(matching: .any)["shelf-Albums"]
        for _ in 0..<5 where !shelf.exists { app.scrollOn() }
        XCTAssertTrue(shelf.waitForExistence(timeout: 5), "no Albums row on the artist page")
    }

    /// Saved songs show a tick (or heart) on their row, on every page, and
    /// tapping it opens Save in, as Spotify.
    func testSavedSongsShowATickThatOpensSaveIn() {
        app.terminate()
        app.launchArguments = ["-demo", "-demoLiked"]
        app.launch()
        let marks = app.buttons.matching(identifier: "savedMark")
        // Home or library lists, then an album page.
        openNowPlaying()
        app.buttons["moreButton"].tap()
        let album = app.buttons["action-goToAlbum"]
        XCTAssertTrue(album.waitForExistence(timeout: 3), "no Go to album")
        album.tap()
        // Any tick in sight: the first may sit under the mini player or be scrolled past.
        let bars = app.buttons["miniSave"].frame.minY - 20
        func inSight() -> XCUIElement? { marks.allElementsBoundByIndex.first { $0.isHittable && $0.frame.minY > 80 && $0.frame.maxY < bars } }
        XCTAssertTrue(marks.firstMatch.waitForExistence(timeout: 8), "no saved tick on the album page's saved songs")
        for _ in 0..<4 where inSight() == nil { app.swipeUp(velocity: .slow); sleep(1) }
        for _ in 0..<6 where inSight() == nil { app.swipeDown(velocity: .slow); sleep(1) }
        guard let mark = inSight() else { XCTFail("no saved tick in sight on the album page"); return }
        let before = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        before.name = "tick-\(Int(mark.frame.midX))-\(Int(mark.frame.midY))"
        before.lifetime = .keepAlways
        add(before)
        // iOS 26 gives the tick the whole row's frame: its middle is the song.
        if mark.frame.width > 100 {
            app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: app.frame.maxX - 80, dy: mark.frame.midY)).tap()
        } else { mark.tapHere(in: app) }
        XCTAssertTrue(app.buttons["saveIn-liked"].waitForExistence(timeout: 5), "the tick didn't open Save in")
        XCTAssertTrue(app.buttons["saveIn-liked"].isSelected, "Liked Songs isn't ticked in Save in")
        app.navigationBars.buttons["Cancel"].tap()
        // Liked Songs: every row is saved, so every row shows the tick.
        app.buttons["tab-Library"].tap()
        let liked = app.text("Liked Songs").firstMatch
        XCTAssertTrue(liked.waitForExistence(timeout: 5))
        liked.tapHere(in: app)
        let firstRow = app.text("Liked Songs song 1 with a fairly long title").firstMatch
        XCTAssertTrue(firstRow.waitForExistence(timeout: 8), "Liked Songs didn't open")
        let rows = app.buttons.matching(identifier: "savedMark").allElementsBoundByIndex.filter { $0.isHittable }
        XCTAssertGreaterThanOrEqual(rows.count, 4, "not every Liked Songs row shows the tick (\(rows.count) on screen)")
    }

    /// Themes with a light and a dark look show once, as one tile, and the
    /// Appearance switch is there.
    func testEachThemeShowsOnceWithBothLooks() {
        app.buttons["settingsButton"].tap()
        app.buttons["themesRow"].tap()
        XCTAssertTrue(app.segmentedControls["appearancePicker"].waitForExistence(timeout: 5), "no Appearance switch")
        for family in ["ember", "studio"] {
            for _ in 0..<5 where !app.buttons["theme-\(family)"].exists { app.scrollOn() }
            XCTAssertTrue(app.buttons["theme-\(family)"].exists, "\(family) isn't one tile")
        }
        for look in ["ember-night", "ember-day", "studio-night", "studio-day"] {
            XCTAssertFalse(app.buttons["theme-\(look)"].exists, "\(look) still has a tile of its own")
        }
    }

    /// The theme editor is visual: touch a part of the big preview to get
    /// its tools, pick a style from pictures, and Undo puts it back.
    func testEditorPartsOpenTheirToolsAndUndoWorks() {
        useNewEditor()
        app.buttons["settingsButton"].tap()
        app.buttons["themesRow"].tap()
        XCTAssertTrue(app.buttons["newTheme"].waitForExistence(timeout: 5))
        app.buttons["newTheme"].tap()
        let seekPart = app.descendants(matching: .any)["canvas-seek"]
        XCTAssertTrue(seekPart.waitForExistence(timeout: 5), "the preview's seek bar can't be touched")
        seekPart.tap()
        XCTAssertTrue(app.buttons["tool-seek"].isSelected, "touching the seek bar didn't open its tools")
        let wave = app.buttons["seek-wave"]
        XCTAssertTrue(wave.waitForExistence(timeout: 3), "no pictures of seek bar styles")
        let wasOn = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'seek-' AND selected == true")).firstMatch.identifier
        wave.tap()
        XCTAssertTrue(wave.isSelected, "picking a style didn't take")
        app.buttons["editorUndo"].tap()
        XCTAssertFalse(wave.isSelected, "Undo didn't put the style back")
        if !wasOn.isEmpty { XCTAssertTrue(app.buttons[wasOn].isSelected, "Undo didn't restore \(wasOn)") }
        app.descendants(matching: .any)["canvas-cover"].tap()
        XCTAssertTrue(app.buttons["tool-cover"].isSelected, "touching the cover didn't open its tools")
        XCTAssertTrue(app.sliders["cornerSlider"].exists, "no corner slider for the cover")
    }

    /// A picture of every tray, for the people in tools/judge-editor.md.
    func testEditorTrays() {
        // As anyone first sees it: "More options" closed, a song on.
        app.terminate()
        app.launchArguments = ["-demo", "-demoArt", "-demoPlaying", "-demoFresh", "-theme", "midnight", "-newThemeEditor", "YES", "-easyThemeMaker", "NO"]
        app.launch()
        app.buttons["settingsButton"].tap()
        XCTAssertTrue(app.buttons["themesRow"].waitForExistence(timeout: 8))
        app.buttons["themesRow"].tap()
        XCTAssertTrue(app.buttons["newTheme"].waitForExistence(timeout: 8))
        func shoot(_ name: String) {
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = name; shot.lifetime = .keepAlways; add(shot)
        }
        shoot("theme-list")
        app.buttons["newTheme"].tap()
        XCTAssertTrue(app.buttons["tool-start"].waitForExistence(timeout: 8))
        sleep(2)
        shoot("editor-0-opened")
        let floor = app.buttons["tool-start"].frame.maxY
        for (i, tool) in ["start", "colours", "pages", "background", "cover", "title", "seek", "buttons"].enumerated() {
            app.buttons["tool-\(tool)"].tap()
            sleep(1)
            shoot("editor-\(i + 1)-\(tool)")
            if tool == "colours" { app.buttons["colours-ready"].tap(); sleep(1); shoot("editor-\(i + 1)-colours-ready") }
            insideThePage(tool)
            // What lies further down the tray.
            if tool != "start", tool != "colours" {
                for page in 1...(tool == "pages" ? 4 : tool == "title" ? 3 : 2) {
                    let low = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 8, dy: app.frame.maxY - 20))
                    low.press(forDuration: 0.05, thenDragTo: low.withOffset(CGVector(dx: 0, dy: -(app.frame.maxY - floor - 40))), withVelocity: 400, thenHoldForDuration: 0.3)
                    shoot("editor-\(i + 1)-\(tool)-down\(page)")
                }
            }
        }
    }

    /// The editor shows the theme on other screens too (Library, an album,
    /// Home); touching a part there picks it, and the scrolling waveform,
    /// lyric lane and live lyric are there to switch on.
    func testEditorShowsOtherScreensAndEveryOption() {
        useNewEditor()
        app.buttons["settingsButton"].tap()
        app.buttons["themesRow"].tap()
        XCTAssertTrue(app.buttons["newTheme"].waitForExistence(timeout: 5))
        app.buttons["newTheme"].tap()
        let picker = app.segmentedControls["canvasScreen"]
        XCTAssertTrue(picker.waitForExistence(timeout: 5), "no switch to see other screens")
        picker.buttons["Library"].tap()
        let text = app.descendants(matching: .any)["screen-text"].firstMatch
        XCTAssertTrue(text.waitForExistence(timeout: 3), "the Library preview isn't shown")
        // A slow test phone is still busy with the new screen, and drops a tap.
        sleep(2)
        text.tap()
        XCTAssertTrue(app.buttons["tool-title"].turnsSelected(), "touching a row's title didn't pick Text")
        picker.buttons["Album"].tap()
        let play = app.descendants(matching: .any)["screen-play"].firstMatch
        XCTAssertTrue(play.waitForExistence(timeout: 3), "the album preview isn't shown")
        sleep(2)
        play.tap()
        XCTAssertTrue(app.buttons["tool-colours"].turnsSelected() && app.buttons["colour-accent"].turnsSelected(), "touching the play button didn't pick the main colour")
        app.buttons["tool-seek"].tap()
        XCTAssertFalse(app.buttons["seek-scroll"].exists, "a waveform's options without a waveform")
        app.buttons["seek-wave"].tapHere(in: app); sleep(1)
        for id in ["seek-scroll", "seek-lane", "seek-mirror"] {
            XCTAssertTrue(app.buttons[id].exists, "no \(id) in the editor")
        }
        app.buttons["tool-title"].tap()
        XCTAssertTrue(app.buttons["title-lyric"].waitForExistence(timeout: 3), "no live lyric option")
        picker.buttons["Playing"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["canvas-cover"].waitForExistence(timeout: 3))
    }

    func testQueueClosesByButtonAndByPull() {
        openNowPlaying()
        app.buttons["queueButton"].tap()
        let close = app.navigationBars["Queue"].buttons["Close"]
        XCTAssertTrue(close.waitForExistence(timeout: 5), "queue didn't open")
        sleep(1)
        close.tap()
        XCTAssertTrue(gone(app.navigationBars["Queue"]), "Close didn't close the queue")

        app.buttons["queueButton"].tap()
        XCTAssertTrue(app.navigationBars["Queue"].waitForExistence(timeout: 5))
        // Let the sheet finish rising: a pull while it's still moving doesn't count.
        sleep(1)
        // Past the middle: a sheet as tall as an iPad springs back from a shorter pull.
        pullDown(from: app.navigationBars["Queue"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)), by: app.frame.height * 0.75)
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
        let last = app.text("Last playlist")
        XCTAssertTrue(last.waitForExistence(timeout: 3))
        let mini = app.text(miniTitle).firstMatch
        XCTAssertLessThan(last.frame.maxY, mini.frame.minY, "last playlist is under the mini player")
        last.tap()
        XCTAssertTrue(app.text("Last playlist song 1 with a fairly long title").waitForExistence(timeout: 5),
                      "tapping the last playlist didn't open it")
    }

    func testHomeBottomIsAboveMiniPlayer() {
        for _ in 0..<6 { app.swipeUp(velocity: .fast) }
        let mini = app.otherElements["miniPlayer"].firstMatch.frame
        let tabTop = app.buttons["tab-Home"].frame.minY
        let window = app.frame
        let below = app.labelled.allElementsBoundByIndex.filter {
            // Off to the side (a row that scrolls sideways) isn't on screen at all.
            window.contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY))
                && $0.isHittable && !$0.label.isEmpty && !mini.contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY))
                && $0.frame.maxY > mini.minY + 4 && $0.frame.minY < tabTop
        }
        XCTAssertTrue(below.isEmpty, "Home content under the mini player: \(below.map(\.label))")
    }

    // MARK: Swipe a song right to queue it, then find it in the queue

    func testSwipeRightQueuesTheSong() {
        app.buttons["tab-Library"].tap()
        // Home and Library both have a "Playlist 2"; tap the visible one.
        app.texts("Playlist 2").allElementsBoundByIndex.first { $0.isHittable }!.tap()
        let song = app.text("Playlist 2 song 3 with a fairly long title")
        XCTAssertTrue(song.waitForExistence(timeout: 5))
        let start = song.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 220, dy: 4)), withVelocity: .default, thenHoldForDuration: 0.1)
        sleep(1)
        openNowPlaying()
        app.buttons["queueButton"].tap()
        XCTAssertTrue(app.navigationBars["Queue"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.text("Playlist 2 song 3 with a fairly long title").waitForExistence(timeout: 3),
                      "swiped song isn't in the queue")
    }

    // MARK: Theme editor: make a theme from a template, use it, edit it, delete it

    func testMakeEditAndDeleteATheme() {
        useNewEditor()
        app.buttons["settingsButton"].tap()
        XCTAssertTrue(app.buttons["themesRow"].waitForExistence(timeout: 5))
        app.buttons["themesRow"].tap()
        XCTAssertTrue(app.buttons["newTheme"].waitForExistence(timeout: 5))
        app.buttons["newTheme"].tap()

        let name = app.textFields["themeName"]
        XCTAssertTrue(name.waitForExistence(timeout: 5), "editor didn't open")
        app.buttons["template-ember-night"].tap()
        name.tap()
        name.press(forDuration: 1.0)
        if app.menuItems["Select All"].waitForExistence(timeout: 2) { app.menuItems["Select All"].tap() }
        name.typeText(XCUIKeyboardKey.delete.rawValue + "Test mix")
        app.buttons["saveTheme"].tap()

        // Back on Themes, the new one is there and chosen.
        let mine = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'theme-custom-'")).firstMatch
        XCTAssertTrue(mine.waitForExistence(timeout: 5), "saved theme not listed")
        XCTAssertTrue(mine.label.hasPrefix("Test mix"), "name not saved: \(mine.label)")
        XCTAssertTrue(mine.isSelected, "saved theme isn't the one in use")

        // Edit it, then delete it.
        let edit = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'edit-custom-'")).firstMatch
        XCTAssertTrue(edit.exists)
        edit.tap()
        // Share and delete are under "…" at the top.
        XCTAssertTrue(app.buttons["editorMore"].waitForExistence(timeout: 5))
        sleep(1)
        // Where a finger lands: XCTest called this one covered (Dec 24) with
        // nothing seen over it, so the menu opening is what counts.
        print("editorMore hittable: \(app.buttons["editorMore"].isHittable)")
        app.buttons["editorMore"].tapHere(in: app)
        let delete = app.buttons["deleteTheme"]
        XCTAssertTrue(delete.waitForExistence(timeout: 8), "no Delete under More")
        delete.tap()
        // The question comes once the menu has closed.
        XCTAssertTrue(app.buttons["Delete theme"].firstMatch.waitForExistence(timeout: 5), "deleted without asking")
        sleep(1)
        let confirm = app.buttons.matching(identifier: "Delete theme").allElementsBoundByIndex.last { $0.isHittable }
        XCTAssertNotNil(confirm, "no confirm button")
        confirm?.tap()
        XCTAssertTrue(app.buttons["newTheme"].waitForExistence(timeout: 5))
        XCTAssertFalse(mine.exists, "deleted theme still listed")
        XCTAssertTrue(app.buttons["theme-midnight"].isSelected, "didn't fall back to Midnight")
    }

    /// Shapes and words laid on a theme, dragged to their place, and shown on Now Playing.
    func testLayersOnATheme() { readySets(["sunrise", "poster", "retro", "title", "stage"]) }
    func testMoreLayersOnATheme() { readySets(["sticker", "soul", "brutal", "border"]) }

    private func readySets(_ sets: [String]) {
        executionTimeAllowance = 600
        func shoot(_ name: String) {
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = name; shot.lifetime = .keepAlways; add(shot)
        }
        app.terminate()
        app.launchArguments = ["-demo", "-demoArt", "-demoPlaying", "-demoPicture", "-theme", "midnight", "-newThemeEditor", "YES", "-easyThemeMaker", "NO", "-editorMoreOptions", "YES"]
        app.launch()
        app.buttons["settingsButton"].tap()
        XCTAssertTrue(app.buttons["themesRow"].waitForExistence(timeout: 5))
        app.buttons["themesRow"].tap()
        XCTAssertTrue(app.buttons["newTheme"].waitForExistence(timeout: 5))
        app.buttons["newTheme"].tap()
        XCTAssertTrue(app.buttons["tool-layers"].waitForExistence(timeout: 8), "no Layers tray")
        // The tray only: a drag on the picture moves a layer.
        func roll(_ by: CGFloat) {
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9))
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: by)), withVelocity: 300, thenHoldForDuration: 0.2)
        }
        /// In the tray, clear of the size and tilt row over its top.
        func reach(_ chip: XCUIElement) {
            let top = app.buttons["tool-layers"].frame.maxY + 56
            for _ in 0..<20 {
                if chip.exists, chip.frame.minY < top { roll(60) }
                else if !chip.exists || !chip.isHittable { roll(-150) }
                else { return }
            }
        }
        app.buttons["tool-layers"].tap(); sleep(1)
        shoot("editor-layers")
        for set in sets {
            let chip = app.buttons["layers-\(set)"]
            reach(chip)
            XCTAssertTrue(chip.waitForExistence(timeout: 3), "no \(set)")
            chip.tapHere(in: app); sleep(1)
            shoot("editor-layers-\(set)")
        }
    }

    /// A star of one's own and somebody out of a photo: added, dragged, undone.
    func testAStarAndACutOutOnATheme() {
        func shoot(_ name: String) {
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = name; shot.lifetime = .keepAlways; add(shot)
        }
        app.terminate()
        app.launchArguments = ["-demo", "-demoArt", "-demoPlaying", "-demoPicture", "-theme", "midnight", "-newThemeEditor", "YES", "-easyThemeMaker", "NO", "-editorMoreOptions", "YES"]
        app.launch()
        app.buttons["settingsButton"].tap()
        XCTAssertTrue(app.buttons["themesRow"].waitForExistence(timeout: 5))
        app.buttons["themesRow"].tap()
        XCTAssertTrue(app.buttons["newTheme"].waitForExistence(timeout: 5))
        app.buttons["newTheme"].tap()
        XCTAssertTrue(app.buttons["tool-layers"].waitForExistence(timeout: 8), "no Layers tray")
        // The tray only: a drag on the picture moves a layer.
        func roll(_ by: CGFloat) {
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9))
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: by)), withVelocity: 300, thenHoldForDuration: 0.2)
        }
        /// In the tray, clear of the size and tilt row over its top.
        func reach(_ chip: XCUIElement) {
            let top = app.buttons["tool-layers"].frame.maxY + 56
            for _ in 0..<20 {
                if chip.exists, chip.frame.minY < top { roll(60) }
                else if !chip.exists || !chip.isHittable { roll(-150) }
                else { return }
            }
        }
        app.buttons["tool-layers"].tap(); sleep(1)
        // A star of one's own, on top, dragged across the picture.
        app.buttons["tool-colours"].tap(); app.buttons["tool-layers"].tap(); sleep(1)
        let star = app.buttons["add-star"]
        reach(star)
        star.tapHere(in: app); sleep(1)
        let layer = app.descendants(matching: .any)["canvas-layer"].firstMatch
        XCTAssertTrue(layer.waitForExistence(timeout: 5), "the star can't be moved")
        let before = layer.frame
        let from = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: before.midX, dy: before.midY))
        from.press(forDuration: 0.1, thenDragTo: from.withOffset(CGVector(dx: -20, dy: 60)))
        XCTAssertGreaterThan(layer.frame.midY, before.midY + 30, "dragging didn't move it")
        // It slides back.
        app.buttons["editorUndo"].tap(); sleep(1)
        XCTAssertEqual(layer.frame.midY, before.midY, accuracy: 3, "one Undo should put it back")
        app.buttons["editorRedo"].tap(); sleep(1)
        shoot("editor-layer-star")
        // Somebody out of a photo, on top of it all.
        app.buttons["tool-colours"].tap(); app.buttons["tool-layers"].tap(); sleep(1)
        let cut = app.buttons["add-cutout"]
        reach(cut)
        cut.tapHere(in: app)
        let dog = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'canvas-layer' AND label == 'Cut-out'")).firstMatch
        XCTAssertTrue(dog.waitForExistence(timeout: 10), "the cut-out isn't on the theme")
        XCTAssertGreaterThan(dog.frame.height, dog.frame.width, "the cut-out lost its shape")
        sleep(1)
        shoot("editor-layers-cutout")
        app.buttons["editorFullSize"].tap(); sleep(3)
        shoot("editor-layers-full")
        app.descendants(matching: .any)["fullPreview"].firstMatch.tap()
        XCTAssertTrue(app.buttons["saveTheme"].waitForExistence(timeout: 5))
        app.buttons["saveTheme"].tap()
        XCTAssertTrue(app.buttons["newTheme"].waitForExistence(timeout: 8))
        shoot("theme-list")
    }

    /// The song's own name as a poster: laid on the page, turned, and the small one gone.
    func testTheTitleAsAPoster() {
        app.terminate()
        app.launchArguments = ["-demo", "-demoArt", "-demoPlaying", "-demoFresh", "-theme", "midnight", "-newThemeEditor", "YES", "-easyThemeMaker", "NO"]
        app.launch()
        func keep(_ name: String) {
            sleep(1)
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = name; shot.lifetime = .keepAlways; add(shot)
        }
        app.buttons["settingsButton"].tap()
        app.buttons["themesRow"].tap()
        XCTAssertTrue(app.buttons["newTheme"].waitForExistence(timeout: 5))
        app.buttons["newTheme"].firstMatch.tap()
        XCTAssertTrue(app.buttons["template-look-loud"].waitForExistence(timeout: 8))
        let loud = app.buttons["template-look-loud"]
        app.bring(loud, below: app.buttons["tool-start"])
        loud.tapHere(in: app); sleep(1)
        XCTAssertTrue(loud.isSelected, "Big words wasn't put on")
        keep("look-loud")
        app.buttons["editorUndo"].tap()
        app.buttons["tool-layers"].tap()
        XCTAssertTrue(app.buttons["add-title"].waitForExistence(timeout: 5), "no song title to add")
        app.buttons["add-title"].tapHere(in: app)
        let block = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'canvas-layer' AND label == 'Song title'")).firstMatch
        XCTAssertTrue(block.waitForExistence(timeout: 5), "the title isn't on the theme")
        let first = block.frame
        // Its size is in sight at once, on every phone.
        app.buttons["quick-Size-less"].tapHere(in: app); sleep(1)
        XCTAssertLessThan(block.frame.width, first.width * 0.95, "the quick step didn't shrink it")
        // Its lettering: bent, standing off the page.
        func bring(_ e: XCUIElement) { app.bring(e, below: app.buttons["tool-layers"], by: 60) }
        func tab(_ name: String) {
            let one = app.buttons["layerTab-\(name)"]
            bring(one); one.tapHere(in: app)
            XCTAssertTrue(one.turnsSelected(), "\(name) didn't open")
        }
        tab("shape")
        let arch = app.buttons["bend-arch"]
        bring(arch); arch.tapHere(in: app)
        XCTAssertTrue(arch.turnsSelected(), "it didn't bend")
        let stands = app.buttons["layerStack"]
        bring(stands); stands.tapHere(in: app); sleep(1)
        XCTAssertEqual(stands.value as? String, "On")
        keep("title-arch")
        let before = block.frame
        tab("size")
        XCTAssertTrue(app.sliders["layerSize"].waitForExistence(timeout: 5))
        bring(app.sliders["layerSize"])
        app.sliders["layerSize"].slide(to: 0.3); sleep(1)
        XCTAssertLessThan(block.frame.width, before.width * 0.9, "the title didn't shrink")
        keep("title-poster")
        app.buttons["saveTheme"].tap()
        XCTAssertTrue(app.buttons["newTheme"].waitForExistence(timeout: 8))
    }

    /// Ideas for one part at a time, on your own theme; and the title bent and 3D right where its letters are.
    /// The simple maker, as someone new would go: one question at a time, a
    /// touch on a picture, Next, a name, Save. Then the full tools and back.
    func testTheSimpleMaker() {
        executionTimeAllowance = 600
        app.terminate()
        app.launchArguments = ["-demo", "-demoArt", "-demoPlaying", "-demoAt", "52000", "-demoFresh", "-newThemeEditor", "YES"]
        app.launch()
        app.buttons["settingsButton"].firstMatch.tap()
        XCTAssertTrue(app.buttons["themesRow"].waitForExistence(timeout: 8))
        app.buttons["themesRow"].tap()
        XCTAssertTrue(app.buttons["newTheme"].waitForExistence(timeout: 8))
        app.buttons["newTheme"].tap()
        let question = app.staticTexts["makerQuestion"], next = app.buttons["makerNext"], undo = app.buttons["makerUndo"]
        XCTAssertTrue(question.waitForExistence(timeout: 8), "the simple maker didn't open")
        XCTAssertFalse(undo.isEnabled)
        func snap(_ name: String) {
            usleep(700_000)
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = "maker-\(name)"; shot.lifetime = .keepAlways
            add(shot)
        }
        snap("1-look")
        app.buttons["template-look-gig"].tap()
        XCTAssertTrue(app.buttons["template-look-gig"].turnsSelected(), "the look isn't marked")
        XCTAssertTrue(undo.isEnabled)
        snap("1-look-picked")
        app.buttons["makerSurprise"].tap(); snap("1-surprise")
        undo.tap()
        XCTAssertTrue(app.buttons["template-look-gig"].turnsSelected(), "Undo didn't go back")
        for (n, step, tile) in [(2, "colours", "palette-mocha"), (3, "cover", "cover-vinyl"), (4, "title", "face-soul"), (5, "layers", "extra-sunrise"), (6, "seek", "seek-dots"), (7, "buttons", "play-record")] {
            let was = question.label
            next.tap()
            XCTAssertTrue(app.buttons["step-\(step)"].turnsSelected(), "Next didn't go to \(step)")
            XCTAssertNotEqual(question.label, was)
            snap("\(n)-\(step)")
            let picture = app.buttons[tile].firstMatch
            XCTAssertTrue(picture.waitForExistence(timeout: 5), "no \(tile) in \(step)")
            app.bring(picture, below: app.buttons["step-start"], above: next)
            picture.tapHere(in: app)
            XCTAssertTrue(picture.turnsSelected(), "\(tile) in \(step) isn't marked")
            snap("\(n)-\(step)-picked")
            if step == "title" {
                app.buttons["lettersSmaller"].tap()
                app.buttons["makerBend-arch"].tap()
                XCTAssertTrue(app.buttons["makerBend-arch"].turnsSelected(), "the title doesn't bend")
                snap("4-title-bent")
                app.buttons["makerRaised"].tap()
                XCTAssertTrue(app.buttons["makerRaised"].turnsSelected(), "no 3D letters")
                snap("4-title-3d")
                app.buttons["makerBend-straight"].tap()
                XCTAssertTrue(app.buttons["makerBend-straight"].turnsSelected())
                XCTAssertTrue(picture.isSelected, "bending lost the letters")
            }
            guard step == "layers" else { continue }
            // The sun, touched on the phone, then dragged and made smaller.
            let phone = app.otherElements["themePreview"].firstMatch
            phone.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
            let smaller = app.buttons["stickerSmaller"]
            XCTAssertTrue(smaller.waitForExistence(timeout: 5), "touching a sticker didn't pick it")
            smaller.tap(); app.buttons["stickerTurn"].tap()
            let from = phone.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12))
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 30, dy: 20)))
            snap("\(n)-sticker-moved")
            // One sticker more, on top of the set.
            app.buttons["stickerDone"].tap()
            app.buttons["makerExtra-moon"].tap()
            XCTAssertTrue(app.buttons["makerExtra-moon"].turnsSelected(), "a single sticker doesn't go on")
            XCTAssertTrue(picture.isSelected, "Sunrise lost its mark")
            snap("\(n)-one-more")
            undo.tap()
            // Words of your own.
            app.buttons["makerWords"].tap()
            let field = app.alerts.textFields.firstMatch
            XCTAssertTrue(field.waitForExistence(timeout: 5), "nowhere to write")
            field.typeText("Road trip")
            app.alerts.buttons["Done"].tap()
            XCTAssertTrue(app.buttons["stickerWrite"].waitForExistence(timeout: 5), "the words aren't on it, picked")
            snap("\(n)-words")
            app.buttons["stickerDone"].tap()
            undo.tap()
        }
        XCTAssertGreaterThan(app.buttons["makerSurprise"].frame.width, 118, "no room for its words")
        // Another button and back, and the rest kept.
        app.buttons["play-square"].tap()
        XCTAssertTrue(app.buttons["play-square"].turnsSelected())
        undo.tap()
        XCTAssertTrue(app.buttons["play-record"].turnsSelected())
        app.buttons["step-cover"].tap()
        XCTAssertTrue(app.buttons["cover-vinyl"].turnsSelected(), "the cover was lost on the way")
        app.buttons["step-buttons"].tap()
        next.tap()
        let name = app.textFields["themeName"]
        XCTAssertTrue(name.waitForExistence(timeout: 5), "no name at the end")
        snap("8-name")
        app.segmentedControls["makerPages"].buttons["Home"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["screenPreview-home"].waitForExistence(timeout: 5), "Home isn't shown")
        snap("8-name-home")
        app.switches["stickersEverywhere"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        XCTAssertTrue(app.descendants(matching: .any)["screenPreview-home"].exists, "Home went away")
        sleep(2)
        snap("8-name-home-stickers")
        app.buttons["makerBack"].tap()
        XCTAssertTrue(app.buttons["step-buttons"].turnsSelected())
        app.buttons["allTools"].tap()
        XCTAssertTrue(app.buttons["tool-colours"].waitForExistence(timeout: 5), "All tools didn't open them")
        XCTAssertTrue(app.buttons["simpleMaker"].isHittable)
        snap("9-all-tools")
        app.buttons["simpleMaker"].tap()
        app.buttons["step-save"].tap()
        app.buttons["saveTheme"].tap()
        XCTAssertTrue(app.buttons["newTheme"].waitForExistence(timeout: 8), "Save didn't finish")
        let mine = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'theme-custom-'")).firstMatch
        XCTAssertTrue(mine.waitForExistence(timeout: 5))
        XCTAssertTrue(mine.turnsSelected(), "the new theme isn't the one in use")
        snap("9-saved")
    }

    /// With a photo: a mood, its shape, a name, and it's on.
    func testAPhotoInTheSimpleMaker() {
        executionTimeAllowance = 600
        app.terminate()
        app.launchArguments = ["-demo", "-demoArt", "-demoPicture", "-demoPlaying", "-demoAt", "52000", "-demoFresh", "-newThemeEditor", "YES"]
        app.launch()
        app.buttons["settingsButton"].firstMatch.tap()
        XCTAssertTrue(app.buttons["themesRow"].waitForExistence(timeout: 8))
        app.buttons["themesRow"].tap()
        XCTAssertTrue(app.buttons["newTheme"].waitForExistence(timeout: 8))
        app.buttons["newTheme"].tap()
        func snap(_ name: String) {
            usleep(900_000)
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = "maker-\(name)"; shot.lifetime = .keepAlways
            add(shot)
        }
        XCTAssertTrue(app.buttons["start-photo"].waitForExistence(timeout: 8))
        app.buttons["start-photo"].tap()
        let night = app.buttons["photoMood-night"]
        XCTAssertTrue(night.waitForExistence(timeout: 20), "the photo step didn't open")
        night.tapHere(in: app)
        XCTAssertTrue(night.turnsSelected(within: 25))
        snap("p1-photo-night")
        app.buttons["photoUse"].tap()
        XCTAssertTrue(app.buttons["step-colours"].turnsSelected(within: 10), "its colours aren't next")
        app.buttons["makerNext"].tap()
        XCTAssertTrue(app.buttons["shape-full"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["shape-full"].isSelected)
        snap("p2-shape")
        app.buttons["shape-circle"].tapHere(in: app)
        XCTAssertTrue(app.buttons["shape-circle"].turnsSelected(within: 20))
        snap("p2-shape-circle")
        // A second photo, to take turns with the first.
        app.buttons["makerAddPhoto"].tap()
        let two = NSPredicate(format: "label BEGINSWITH '2 photos'")
        expectation(for: two, evaluatedWith: app.staticTexts["makerDays"])
        waitForExpectations(timeout: 20)
        XCTAssertTrue(app.buttons["shape-circle"].isSelected, "another photo changed the shape")
        snap("p2-two-photos")
        app.buttons["step-colours"].tap()
        XCTAssertTrue(app.buttons["ownColour"].waitForExistence(timeout: 5))
        snap("p3-colours")
        app.buttons["step-layers"].tap()
        let moon = app.buttons["makerExtra-moon"]
        XCTAssertTrue(moon.waitForExistence(timeout: 5), "no single stickers")
        XCTAssertTrue(app.buttons["makerExtra-glow"].isSelected, "Cosy night's lamp isn't lit")
        moon.tap()
        XCTAssertTrue(moon.turnsSelected(within: 10))
        snap("p3-stickers-moon")
        app.buttons["makerExtra-paws"].tap()
        XCTAssertTrue(app.buttons["makerExtra-paws"].turnsSelected(within: 10))
        snap("p3-stickers-paws")
        app.buttons["step-save"].tap()
        XCTAssertTrue(app.textFields["themeName"].waitForExistence(timeout: 5))
        app.segmentedControls["makerPages"].buttons["Home"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["screenPreview-home"].waitForExistence(timeout: 5), "Home isn't shown")
        snap("p4-name-home")
        app.buttons["saveTheme"].tap()
        let mine = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'theme-custom-'")).firstMatch
        XCTAssertTrue(mine.waitForExistence(timeout: 10), "Save didn't keep it")
        XCTAssertTrue(mine.turnsSelected(within: 10), "it isn't the theme in use")
        snap("p5-saved")
        // The real Home, with the photo on top; further down the bar is there again.
        app.terminate()
        app.launchArguments = ["-demo", "-demoArt", "-demoPicture", "-demoPlaying", "-demoAt", "52000"]
        app.launch()
        XCTAssertTrue(app.buttons["settingsButton"].firstMatch.waitForExistence(timeout: 10))
        snap("p6-home")
        app.swipeUp()
        snap("p6-home-down")
        XCTAssertTrue(app.buttons["settingsButton"].firstMatch.isHittable)
    }

    /// The photo themes: the player, and Home with the photo on top.
    func testThePhotoThemes() {
        executionTimeAllowance = 600
        for id in ["night-drive", "rainy-window", "blue-ridge", "dunes", "deep-water", "seafoam", "pinned-up", "two-inks"] {
            app.terminate()
            app.launchArguments = ["-demo", "-demoArt", "-demoPlaying", "-demoFresh", "-demoAt", "52000", "-theme", id]
            app.launch()
            func snap(_ name: String) {
                usleep(900_000)
                let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
                shot.name = "photo-\(id)-\(name)"; shot.lifetime = .keepAlways
                add(shot)
            }
            XCTAssertTrue(app.buttons["settingsButton"].firstMatch.waitForExistence(timeout: 10), id)
            snap("home")
            app.text("Queue song 1 with a fairly long title").firstMatch.tapMini(in: app)
            XCTAssertTrue(app.buttons["closeNowPlaying"].waitForExistence(timeout: 8), "\(id): Now Playing didn't open")
            snap("player")
        }
    }

    /// Afterglow: the cover lights the page, the speed has a ruler, the words are big.
    func testAfterglow() {
        continueAfterFailure = true
        app.terminate()
        app.launchArguments = ["-demo", "-demoArt", "-demoMix", "-demoPlaying", "-demoFresh", "-demoAt", "52000", "-demoLyrics", "-theme", "cover"]
        app.launch()
        func snap(_ name: String) {
            usleep(900_000)
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = "glow-\(name)"; shot.lifetime = .keepAlways; add(shot)
        }
        let now = app.buttons["homeNow"].firstMatch
        XCTAssertTrue(now.waitForExistence(timeout: 12), "the song on now isn't on Home")
        snap("home")
        XCTAssertFalse(app.buttons["miniPlay"].exists, "the song on now is on Home twice")
        app.swipeUp(); snap("home-down")
        XCTAssertTrue(app.buttons["miniPlay"].waitForExistence(timeout: 3), "no small player further down")
        app.swipeDown(); sleep(1)
        XCTAssertFalse(app.buttons["miniPlay"].exists, "the small player stayed")
        let here = app.buttons["homeNowPlay"].firstMatch
        XCTAssertTrue(here.isHittable && now.isHittable, "something lies over Home")
        XCTAssertEqual(here.label, "Pause"); here.tap(); sleep(1)
        XCTAssertEqual(here.label, "Play", "Home's own button doesn't pause"); here.tap(); sleep(1)
        now.tap()
        let close = app.buttons["closeNowPlaying"]
        XCTAssertTrue(close.waitForExistence(timeout: 8), "the big cover doesn't open Now Playing")
        sleep(1); snap("player")
        let play = app.buttons["playPause"], number = app.buttons["speedButton"].firstMatch
        let ruler = app.descendants(matching: .any)["speedLine"].firstMatch
        let cover = app.descendants(matching: .any)["nowPlayingCover"].firstMatch
        for name in ["shuffleButton", "previousButton", "playPause", "nextButton", "repeatButton", "speedButton", "lyricsButton", "outputPicker", "queueButton", "likeButton"] { XCTAssertTrue(app.buttons[name].firstMatch.isHittable, name) }
        XCTAssertEqual(app.buttons.matching(identifier: "speedButton").count, 1, "the speed is there twice")
        let row = ["shuffleButton", "previousButton", "playPause", "nextButton", "repeatButton"].map { app.buttons[$0].firstMatch.frame }
        for (left, right) in zip(row, row.dropFirst()) { XCTAssertLessThanOrEqual(left.maxX, right.minX + 1, "two buttons lie over each other: \(row)") }
        XCTAssertEqual(play.frame.midX, app.frame.midX, accuracy: 3)
        // From top to foot, nothing over anything else, and all of it on the screen.
        XCTAssertLessThanOrEqual(play.frame.maxY, ruler.frame.minY + 8); XCTAssertLessThanOrEqual(ruler.frame.maxY, app.buttons["lyricsButton"].frame.minY)
        XCTAssertLessThanOrEqual(app.buttons["lyricsButton"].frame.maxY, app.frame.maxY)
        if app.frame.height > 800, UIDevice.current.userInterfaceIdiom != .pad {
            XCTAssertGreaterThanOrEqual(cover.frame.minY, 59, "behind the Dynamic Island")
            XCTAssertEqual(cover.frame.minX, app.buttons["shuffleButton"].exists ? 24 : 0, accuracy: 3, "the cover isn't in line with the words under it")
        }
        // Drag to the right: faster. A pull down from it closes the player and leaves the speed alone.
        XCTAssertEqual(ruler.value as? String, "1×")
        func at(_ x: CGFloat) -> XCUICoordinate { ruler.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.5)) }
        at(0.43).press(forDuration: 0.05, thenDragTo: at(0.7))
        let fast = Double((ruler.value as? String ?? "").dropLast()) ?? 0
        XCTAssertGreaterThan(fast, 1.2, "the ruler doesn't follow the finger"); XCTAssertLessThan(fast, 1.8)
        snap("faster")
        // The presets are there to see, and a tap is enough.
        let all = ["0.8", "0.9", "1", "1.25", "1.5", "2"].map { app.buttons["line-speed-\($0)"] }
        for spot in all { XCTAssertTrue(spot.isHittable, "\(spot) isn't there to tap"); XCTAssertFalse(spot.frame.insetBy(dx: 2, dy: 8).intersects(number.frame.insetBy(dx: 0, dy: 8)), "the speed lies over \(spot)") }
        app.buttons["line-speed-1"].tap(); sleep(1)
        XCTAssertEqual(app.buttons["line-speed-1.25"].frame.midX, ruler.frame.minX + ruler.frame.width * 3.5 / 6, accuracy: 2, "a preset isn't under its line")
        app.buttons["line-speed-1.25"].tap(); sleep(1)
        XCTAssertEqual(ruler.value as? String, "1.25×", "a preset under the ruler does nothing")
        XCTAssertEqual(number.frame.midX, ruler.frame.minX + ruler.frame.width * 3.5 / 6, accuracy: 2, "the speed isn't under its mark")
        // By its number it can be dragged too.
        number.press(forDuration: 0.05, thenDragTo: app.buttons["line-speed-2"]); sleep(1)
        XCTAssertGreaterThan(Double((ruler.value as? String ?? "").dropLast()) ?? 0, 1.85, "the speed's number doesn't keep up with the finger")
        app.buttons["line-speed-1.25"].tap(); sleep(1)
        XCTAssertEqual(ruler.value as? String, "1.25×")
        snap("preset")
        number.tap()
        XCTAssertTrue(app.buttons["speedMore"].waitForExistence(timeout: 5), "the number doesn't open your presets")
        snap("bubble")
        XCTAssertTrue(app.buttons["speedDelete"].exists); XCTAssertFalse(app.descendants(matching: .any)["speedDial"].firstMatch.exists || app.buttons["speed-1"].exists, "the speed is there twice")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap(); sleep(1)
        app.buttons["line-speed-1"].tap(); usleep(500_000)
        XCTAssertEqual(ruler.value as? String, "1×", "a preset doesn't move the ruler")
        app.buttons["lyricsButton"].tap(); sleep(1); snap("lyrics")
        XCTAssertTrue(ruler.exists, "the ruler went away with the cover")
        XCTAssertLessThan(ruler.frame.height, 46); XCTAssertTrue(number.isHittable, "no speed beside the words")
        number.tap(); XCTAssertTrue(app.buttons["speed-1.25"].waitForExistence(timeout: 5), "no presets beside the words")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap(); sleep(1)
        app.buttons["lyricsButton"].tap(); sleep(1)
        app.buttons["queueButton"].tap(); sleep(1); snap("queue")
        XCTAssertFalse(app.buttons["queueShuffle"].exists || app.buttons["queueRepeat"].exists, "shuffle or repeat is there twice")
        app.buttons["queueButton"].tap(); sleep(1)
        play.tap(); snap("paused"); play.tap()
        ruler.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).press(forDuration: 0.03, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.52, dy: 0.99)), withVelocity: .fast, thenHoldForDuration: 0)
        if !close.waitForNonExistence(timeout: 4) { XCTAssertEqual(ruler.value as? String, "1×", "a pull down changed the speed"); close.tap(); XCTAssertTrue(close.waitForNonExistence(timeout: 5)) }
        app.buttons["tab-Library"].tapHere(in: app); snap("library")
        app.buttons["tab-Search"].tapHere(in: app); snap("search")
        app.buttons["tab-Home"].tapHere(in: app); sleep(1)
        let album = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Album 2'")).firstMatch
        XCTAssertTrue(album.waitForExistence(timeout: 4)); album.tapHere(in: app); sleep(1); snap("album")
        app.swipeUp(); snap("album-down")
    }

    /// Pale, dark and colored covers, the picker's picture, and the phone on its side.
    func testAfterglowOnOtherCovers() {
        continueAfterFailure = true
        for cover in ["pale", "ink", "sea", "leaf"] {
            app.terminate()
            app.launchArguments = ["-demo", "-demoArt", "-demoCover", cover, "-demoPlaying", "-demoFresh", "-demoAt", "52000", "-demoLyrics", "-theme", "cover"] + (["ink", "leaf"].contains(cover) ? ["-visualizer", "ring"] : [])
            app.launch()
            func snap(_ name: String) {
                usleep(900_000)
                let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
                shot.name = "glow-\(cover)-\(name)"; shot.lifetime = .keepAlways; add(shot)
            }
            XCTAssertTrue(app.buttons["homeNow"].firstMatch.waitForExistence(timeout: 12)); snap("home")
            app.buttons["homeNow"].firstMatch.tap()
            XCTAssertTrue(app.buttons["closeNowPlaying"].waitForExistence(timeout: 8)); sleep(1); snap("player")
            // Lines round the play button end above the speed's number and mark.
            let play = app.buttons["playPause"].firstMatch.frame, ruler = app.descendants(matching: .any)["speedLine"].firstMatch.frame
            if ["ink", "leaf"].contains(cover) { XCTAssertLessThanOrEqual(play.midY + max(play.width, play.height) * 0.66, ruler.minY, "the ring runs into the speed: \(play) \(ruler)") }
            app.buttons["lyricsButton"].tap(); sleep(1); snap("lyrics"); app.buttons["lyricsButton"].tap(); sleep(1)
            guard cover == "sea" else { continue }
            XCUIDevice.shared.orientation = .landscapeLeft; sleep(2); snap("side")
            for name in ["shuffleButton", "playPause", "repeatButton", "speedButton"] { XCTAssertTrue(app.buttons[name].firstMatch.exists, "\(name) is missing sideways") }
            XCUIDevice.shared.orientation = .portrait; sleep(2)
            app.buttons["closeNowPlaying"].tap(); sleep(1)
            app.buttons["settingsButton"].firstMatch.tap(); app.buttons["themesRow"].tap()
            XCTAssertTrue(app.buttons["newTheme"].waitForExistence(timeout: 5)); snap("picker")
        }
    }

    /// Color stripes, page by page.
    func testTheSpotifastTheme() {
        app.terminate()
        app.launchArguments = ["-demo", "-demoArt", "-demoMix", "-demoPlaying", "-demoFresh", "-demoAt", "52000", "-demoLyrics", "-theme", "color-stripes"]
        app.launch()
        func snap(_ name: String) {
            usleep(900_000)
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = "spotifast-\(name)"; shot.lifetime = .keepAlways; add(shot)
        }
        XCTAssertTrue(app.buttons["settingsButton"].firstMatch.waitForExistence(timeout: 10))
        snap("home")
        let small = app.buttons["miniPlay"]
        XCTAssertEqual(small.label, "Pause")
        let card = app.buttons["bandPlay"].firstMatch
        XCTAssertTrue(card.isHittable && card.label.hasPrefix("Play"), "no play button on a band")
        small.tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier == 'miniPlay' AND label == 'Play'")).firstMatch.waitForExistence(timeout: 4), "the small mark doesn't pause")
        snap("home-paused")
        app.text("Queue song 1 with a fairly long title").firstMatch.tapMini(in: app)
        XCTAssertTrue(app.buttons["closeNowPlaying"].waitForExistence(timeout: 8), "Now Playing didn't open")
        snap("paused")
        let play = app.buttons["playPause"]
        XCTAssertEqual(play.label, "Play")
        play.tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier == 'playPause' AND label == 'Pause'")).firstMatch.waitForExistence(timeout: 4), "the mark doesn't play")
        snap("playing")
        let shuffle = app.buttons["shuffleButton"], speed = app.buttons["speedButton"]
        for name in ["shuffleButton", "speedButton", "lyricsButton", "outputPicker", "queueButton", "likeButton", "previousButton", "nextButton"] { XCTAssertTrue(app.buttons[name].isHittable, name) }
        // Either side of the logo, which is in the middle.
        let row = [shuffle, app.buttons["previousButton"], play, app.buttons["nextButton"], speed].map(\.frame)
        for (left, right) in zip(row, row.dropFirst()) { XCTAssertLessThanOrEqual(left.maxX, right.minX + 1, "two buttons lie over each other: \(row)") }
        XCTAssertEqual(play.frame.midX, app.frame.midX, accuracy: 3, "the logo isn't in the middle")
        XCTAssertGreaterThanOrEqual(row[0].minX, 0); XCTAssertLessThanOrEqual(row[4].maxX, app.frame.maxX)
        XCTAssertEqual(shuffle.value as? String, "Off")
        shuffle.tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier == 'shuffleButton' AND value == 'On'")).firstMatch.waitForExistence(timeout: 4), "shuffle didn't turn on")
        shuffle.tap()
        speed.tap()
        XCTAssertTrue(app.buttons["speedMore"].waitForExistence(timeout: 5) || app.popovers.firstMatch.exists, "the speed bubble didn't open")
        snap("speed")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap(); sleep(1)
        app.buttons["queueButton"].tap(); sleep(1)
        snap("queue")
        XCTAssertFalse(app.buttons["queueShuffle"].exists, "shuffle is there twice")
        XCTAssertTrue(app.buttons["queueRepeat"].isHittable, "no repeat in the queue")
        app.buttons["queueButton"].tap(); sleep(1)
        app.buttons["lyricsButton"].tap(); sleep(1)
        snap("lyrics")
        app.buttons["lyricsButton"].tap(); sleep(1)
        app.buttons["closeNowPlaying"].tap()
        XCTAssertTrue(app.buttons["closeNowPlaying"].waitForNonExistence(timeout: 6), "Now Playing stayed open")
        app.buttons["tab-Library"].tapHere(in: app)
        XCTAssertTrue(app.buttons["bandPlay"].firstMatch.waitForExistence(timeout: 5), "Library isn't in the covers' colours")
        snap("library")
        app.buttons["tab-Home"].tap()
        // A band plays right there, and its button follows.
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        card.tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier == 'bandPlay' AND label == 'Pause'")).firstMatch.waitForExistence(timeout: 8), "the band doesn't play its album")
        snap("band-playing")
        app.buttons["settingsButton"].firstMatch.tap()
        app.buttons["themesRow"].tap()
        XCTAssertTrue(app.buttons["newTheme"].waitForExistence(timeout: 5))
        snap("picker")
    }

    /// The cover starts under the clock and the Dynamic Island, whole, and what it
    /// leaves free says what's sung, or what's next.
    func testTheCoverClearOfTheIsland() {
        for words in [true, false] {
            app.terminate()
            app.launchArguments = ["-demo", "-demoArt", "-demoPlaying", "-demoFresh", "-demoAt", "52000", "-theme", "color-stripes"] + (words ? ["-demoLyrics"] : [])
            app.launch()
            func snap(_ name: String) {
                usleep(900_000)
                let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
                shot.name = "island-\(words ? "words" : "next")-\(name)"; shot.lifetime = .keepAlways; add(shot)
            }
            app.text("Queue song 1 with a fairly long title").firstMatch.tapMini(in: app)
            XCTAssertTrue(app.buttons["closeNowPlaying"].waitForExistence(timeout: 8), "Now Playing didn't open")
            snap("player")
            let cover = app.descendants(matching: .any)["nowPlayingCover"].firstMatch, handle = app.buttons["closeNowPlaying"]
            let line = app.buttons["sideWords"].firstMatch
            // A small phone has no Island and no room to spare.
            guard app.frame.height > 700 else { XCTAssertFalse(line.exists, "no room for it here"); continue }
            // An iPad has no Island, only the clock.
            XCTAssertGreaterThanOrEqual(cover.frame.minY, UIDevice.current.userInterfaceIdiom == .pad ? 24 : 59, "the cover is behind the Dynamic Island")
            XCTAssertTrue(handle.isHittable, "the handle can't be reached")
            // A strip less on an iPad, so that the buttons have room under a cover that wide.
            let whole = UIDevice.current.userInterfaceIdiom == .pad ? cover.frame.width * 0.93 : cover.frame.width - 1
            XCTAssertGreaterThanOrEqual(cover.frame.height, whole, "the cover is cut: \(cover.frame)")
            // Only the largest phones have room for a line more without cutting the cover.
            // On an iPad the cover takes it all.
            guard app.frame.height > 920, UIDevice.current.userInterfaceIdiom != .pad else { XCTAssertFalse(line.exists, "no room for it here"); continue }
            XCTAssertTrue(line.waitForExistence(timeout: 5), "nothing in the free room")
            XCTAssertGreaterThanOrEqual(line.frame.minY, app.buttons["playPause"].frame.maxY - 1, "it lies over the play button")
            XCTAssertLessThanOrEqual(line.frame.maxY, app.buttons["lyricsButton"].frame.minY + 4, "it lies over the bottom row")
            let there = CGVector(dx: line.frame.midX / app.frame.width, dy: line.frame.midY / app.frame.height)
            line.tap()
            let opened = app.buttons[words ? "lyricsButton" : "queueButton"]
            XCTAssertTrue(opened.turnsSelected(), "it doesn't open the \(words ? "lyrics" : "queue")")
            snap("open")
            // Gone with the cover: a finger there finds nothing.
            app.coordinate(withNormalizedOffset: there).tap(); sleep(1)
            XCTAssertTrue(opened.isSelected, "the hidden line still takes a tap")
            opened.tap(); sleep(1)
            handle.tap()
            XCTAssertTrue(handle.waitForNonExistence(timeout: 5), "the handle doesn't close it")
        }
    }

    /// Covers of every kind, and the phone on its side.
    func testTheSpotifastThemeOnOtherCovers() {
        for cover in ["sea", "ink", "pale"] {
            app.terminate()
            app.launchArguments = ["-demo", "-demoArt", "-demoCover", cover, "-demoPlaying", "-demoFresh", "-demoAt", "52000", "-demoLyrics", "-theme", "color-stripes"]
            app.launch()
            func snap(_ name: String) {
                usleep(900_000)
                let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
                shot.name = "cover-\(cover)-\(name)"; shot.lifetime = .keepAlways; add(shot)
            }
            XCTAssertTrue(app.buttons["settingsButton"].firstMatch.waitForExistence(timeout: 10))
            snap("home")
            app.text("Queue song 1 with a fairly long title").firstMatch.tapMini(in: app)
            XCTAssertTrue(app.buttons["closeNowPlaying"].waitForExistence(timeout: 8), "\(cover): Now Playing didn't open")
            snap("player")
            if cover == "pale" {
                // On the cover's own paper everything that opens in the player is dark on light too.
                for (id, name) in [("lyricsButton", "lyrics"), ("queueButton", "queue")] {
                    app.buttons[id].firstMatch.tapHere(in: app); snap(name)
                    if name == "lyrics" {
                        app.descendants(matching: .any)["singButton"].firstMatch.tapHere(in: app); snap("karaoke")
                        app.descendants(matching: .any)["singButton"].firstMatch.tapHere(in: app)
                    }
                    app.buttons[id].firstMatch.tapHere(in: app); usleep(700_000)
                }
                app.buttons["speedButton"].firstMatch.tapHere(in: app); snap("speed")
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap(); usleep(700_000)
                app.buttons["outputPicker"].firstMatch.tapHere(in: app); snap("devices")
                app.buttons["Done"].firstMatch.tapHere(in: app); usleep(700_000)
                XCUIDevice.shared.orientation = .landscapeLeft; sleep(2)
                snap("side")
                XCUIDevice.shared.orientation = .portrait; sleep(1)
            }
            guard cover == "sea" else { continue }
            XCUIDevice.shared.orientation = .landscapeLeft; sleep(2)
            snap("side")
            // Shuffle and the speed stand on both sides of the buttons, as upright.
            let row = ["shuffleButton", "previousButton", "playPause", "nextButton", "speedButton"].map { app.buttons[$0].firstMatch }
            for (left, right) in zip(row, row.dropFirst()) {
                XCTAssertTrue(left.exists && right.exists, "a button is missing sideways")
                XCTAssertLessThan(left.frame.midX + 20, right.frame.midX, "\(left.identifier) isn't left of \(right.identifier)")
                XCTAssertLessThan(abs(left.frame.midY - right.frame.midY), 12, "not in one row")
            }
            XCTAssertTrue(app.windows.firstMatch.frame.contains(row[4].frame), "the speed is cut off")
            XCUIDevice.shared.orientation = .portrait; sleep(1)
        }
    }

    /// An album's or a playlist's page opens as its stripe on Home: the cover from the edge, one plain colour, songs in sight.
    func testTheStripesAlbumAndPlaylistPages() {
        app.terminate()
        app.launchArguments = ["-demo", "-demoArt", "-demoMix", "-demoPlaying", "-demoFresh", "-demoAt", "52000", "-theme", "color-stripes"]
        app.launch()
        func page(_ name: String) {
            let cover = app.descendants(matching: .any)["pageCover"].firstMatch, play = app.buttons["itemPlayButton"]
            XCTAssertTrue(cover.waitForExistence(timeout: 8), "\(name) didn't open")
            XCTAssertTrue(play.waitForExistence(timeout: 8))
            usleep(900_000)
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = "page-\(name)"; shot.lifetime = .keepAlways; add(shot)
            XCTAssertEqual(cover.frame.minX, 0, accuracy: 1, "\(name): the cover isn't at the edge")
            XCTAssertEqual(cover.frame.width, cover.frame.height, accuracy: 2, "\(name): the cover isn't square")
            XCTAssertLessThan(play.frame.maxY, app.frame.height * 0.52, "\(name): the songs start low")
            XCTAssertLessThanOrEqual(play.frame.maxX, app.frame.maxX)
            for id in ["itemPlayButton", "itemShuffleButton"] { XCTAssertTrue(app.buttons[id].isHittable, "\(name): \(id)") }
        }
        let band = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Album 1'")).firstMatch
        XCTAssertTrue(band.waitForExistence(timeout: 10))
        band.tap()
        page("album")
        app.buttons["tab-Library"].tap()
        for (row, name) in [("Playlist 4", "playlist"), ("Liked Songs", "liked")] {
            let list = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", row)).allElementsBoundByIndex.first { $0.isHittable }
            XCTAssertNotNil(list, row)
            list?.tap()
            page(name)
            app.navigationBars.buttons.firstMatch.tap(); sleep(1)
        }
    }

    func testIdeasInATrayAndABentTitle() {
        app.terminate()
        app.launchArguments = ["-demo", "-demoArt", "-demoPlaying", "-demoFresh", "-theme", "midnight", "-newThemeEditor", "YES", "-easyThemeMaker", "NO"]
        app.launch()
        func keep(_ name: String) {
            sleep(1)
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = name; shot.lifetime = .keepAlways; add(shot)
        }
        app.buttons["settingsButton"].tap()
        app.buttons["themesRow"].tap()
        XCTAssertTrue(app.buttons["newTheme"].waitForExistence(timeout: 5))
        app.buttons["newTheme"].firstMatch.tap()
        let undo = app.buttons["editorUndo"]
        for tool in ["colours", "cover", "seek", "buttons", "title"] {
            app.buttons["tool-\(tool)"].tap()
            let idea = app.buttons["try-1"]
            XCTAssertTrue(idea.waitForExistence(timeout: 5), "no ideas for \(tool)")
            XCTAssertTrue(app.buttons["try-3"].exists, "fewer than four for \(tool)")
            idea.tapHere(in: app)
            XCTAssertTrue(idea.turnsSelected(), "\(tool): it wasn't put on")
            keep("editor-try-\(tool)")
            undo.tap(); sleep(1)
            XCTAssertFalse(idea.isSelected, "\(tool): Undo kept it"); XCTAssertFalse(undo.isEnabled, "\(tool): more than one step")
        }
        app.buttons["tryMore"].tapHere(in: app)
        XCTAssertTrue(app.buttons["try-0"].waitForExistence(timeout: 5))
        func bring(_ e: XCUIElement) { app.bring(e, below: app.buttons["tool-title"], by: 60) }
        let arch = app.buttons["bend-arch"]
        bring(arch); arch.tapHere(in: app)
        XCTAssertTrue(arch.turnsSelected(), "it didn't bend"); XCTAssertTrue(app.buttons["tool-title"].isSelected, "it left the Text tray")
        let block = app.buttons["layerStack"]
        bring(block); block.tapHere(in: app); sleep(1)
        XCTAssertEqual(block.value as? String, "On")
        let left = app.buttons["blockLeft"]
        bring(left); left.tapHere(in: app); sleep(1)
        keep("editor-title-bent")
        app.buttons["saveTheme"].tap()
        XCTAssertTrue(app.buttons["newTheme"].waitForExistence(timeout: 8))
    }

    /// One theme of your own, light by day and dark by night, with bigger words.
    func testAThemeWithALightAndADarkLook() {
        func shoot(_ name: String) {
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = name; shot.lifetime = .keepAlways; add(shot)
        }
        app.buttons["settingsButton"].tap()
        XCTAssertTrue(app.buttons["themesRow"].waitForExistence(timeout: 5))
        app.buttons["themesRow"].tap()
        XCTAssertTrue(app.buttons["newTheme"].waitForExistence(timeout: 5))
        app.buttons["newTheme"].tap()
        XCTAssertTrue(app.buttons["tool-title"].waitForExistence(timeout: 5), "editor didn't open")
        app.buttons["tool-title"].tap()
        let large = app.buttons["text-large"]
        for _ in 0..<4 where !large.isHittable { app.buttons["font-default"].exists ? app.buttons["title-lyric"].swipeUp() : app.scrollOn() }
        XCTAssertTrue(large.waitForExistence(timeout: 3), "no text sizes")
        large.tap()
        XCTAssertTrue(large.isSelected, "the size wasn't picked")
        shoot("looks-1-large-words")
        app.buttons["tool-more"].tap()
        let both = app.switches["twoLooks"]
        XCTAssertTrue(both.waitForExistence(timeout: 5), "no Light and dark switch")
        both.switches.firstMatch.exists ? both.switches.firstMatch.tap() : both.tap()
        XCTAssertEqual(both.value as? String, "1", "Light and dark didn't turn on")
        app.buttons["Done"].firstMatch.tap()
        let turn = app.buttons["editorLightDark"]
        let before = turn.label
        turn.tap()
        XCTAssertNotEqual(turn.label, before, "the sun and moon didn't turn it")
        sleep(1)
        shoot("looks-2-other-look")
        app.buttons["saveTheme"].tap()

        let mine = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'theme-custom-'"))
        XCTAssertTrue(mine.firstMatch.waitForExistence(timeout: 5), "saved theme not listed")
        XCTAssertEqual(mine.count, 1, "two looks should be one tile")
        XCTAssertTrue(mine.firstMatch.isSelected, "the saved theme isn't the one in use")
        for look in ["Light", "Dark"] {
            app.segmentedControls["appearancePicker"].buttons[look].tap()
            sleep(1)
            shoot("looks-3-\(look.lowercased())")
            // iOS's own title goes with the look: dark on light, light on dark.
            let screen = XCUIScreen.main.screenshot().image, title = app.navigationBars.staticTexts["Themes"].frame
            // Asked once: asking the app for every dot took minutes.
            let width = app.frame.width
            var shades: [Int] = []
            for x in stride(from: title.minX, to: title.maxX, by: 1) {
                for y in stride(from: title.minY, to: title.maxY, by: 1) {
                    if let c = pixel(screen, CGPoint(x: x, y: y), width) { shades.append((c.0 + c.1 + c.2) / 3) }
                }
            }
            XCTAssertGreaterThan((shades.max() ?? 0) - (shades.min() ?? 0), 120, "\(look): the page's title can't be read")
        }
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'edit-custom-'")).firstMatch.exists, "a theme with two looks can't be edited")
    }

    /// A row too wide for the phone pushes the whole editor off both edges.
    private func insideThePage(_ tool: String) {
        for id in ["saveTheme", "testTheme", "tool-start"] {
            let frame = app.buttons[id].firstMatch.frame
            XCTAssertGreaterThanOrEqual(frame.minX, 0, "\(tool): \(id) is off the left edge")
            XCTAssertLessThanOrEqual(frame.maxX, app.frame.width, "\(tool): \(id) is off the right edge")
        }
    }

    func testTheUsualEditorIsTheDefault() {
        app.buttons["settingsButton"].tap()
        XCTAssertTrue(app.buttons["themesRow"].waitForExistence(timeout: 5))
        app.buttons["themesRow"].tap()
        XCTAssertTrue(app.buttons["newTheme"].waitForExistence(timeout: 5))
        app.buttons["newTheme"].tap()

        let name = app.textFields["themeName"]
        XCTAssertTrue(name.waitForExistence(timeout: 5), "editor didn't open")
        XCTAssertFalse(app.buttons["tool-colours"].exists, "the new editor opened unasked")
        for tool in ["pages", "background", "cover", "title", "seek", "buttons", "start"] {
            app.buttons["tool-\(tool)"].tap(); sleep(1)
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "usual-editor-\(tool)"; shot.lifetime = .keepAlways
            add(shot)
            insideThePage(tool)
        }
        app.buttons["template-ember-night"].tap()
        name.tap()
        name.press(forDuration: 1.0)
        if app.menuItems["Select All"].waitForExistence(timeout: 2) { app.menuItems["Select All"].tap() }
        name.typeText(XCUIKeyboardKey.delete.rawValue + "Test mix")
        app.buttons["saveTheme"].tap()

        // Back on Themes, the new one is there and chosen.
        let mine = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'theme-custom-'")).firstMatch
        XCTAssertTrue(mine.waitForExistence(timeout: 5), "saved theme not listed")
        XCTAssertTrue(mine.label.hasPrefix("Test mix"), "name not saved: \(mine.label)")
        XCTAssertTrue(mine.isSelected, "saved theme isn't the one in use")

        // Edit it, then delete it.
        let edit = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'edit-custom-'")).firstMatch
        XCTAssertTrue(edit.exists)
        edit.tap()
        // Rarely used things (share, delete) are under More.
        XCTAssertTrue(app.buttons["tool-more"].waitForExistence(timeout: 5))
        app.buttons["tool-more"].tap()
        XCTAssertTrue(app.switches["twoLooks"].firstMatch.waitForExistence(timeout: 8), "More didn't open")
        // The last row: below the edge on some phones, and not listed until scrolled to.
        let delete = app.buttons["deleteTheme"]
        app.scrollOn(to: delete, pages: 4)
        XCTAssertTrue(delete.exists, "no Delete under More")
        delete.tap()
        // The question comes once the menu has closed.
        XCTAssertTrue(app.buttons["Delete theme"].firstMatch.waitForExistence(timeout: 5), "deleted without asking")
        sleep(1)
        let confirm = app.buttons.matching(identifier: "Delete theme").allElementsBoundByIndex.last { $0.isHittable }
        XCTAssertNotNil(confirm, "no confirm button")
        confirm?.tap()
        XCTAssertTrue(app.buttons["newTheme"].waitForExistence(timeout: 5))
        XCTAssertFalse(mine.exists, "deleted theme still listed")
        XCTAssertTrue(app.buttons["theme-midnight"].isSelected, "didn't fall back to Midnight")
    }

    /// The switch at the foot of Themes opens the new editor instead.
    func testTheNewEditorIsASwitch() {
        app.buttons["settingsButton"].tap()
        app.buttons["themesRow"].tap()
        XCTAssertTrue(app.buttons["newTheme"].waitForExistence(timeout: 5))
        let row = app.switches["newThemeEditor"].firstMatch
        app.scrollOn(to: row, pages: 12)
        XCTAssertTrue(row.isHittable, "no switch on Themes")
        XCTAssertEqual(row.value as? String, "0", "the new editor is on by itself")
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        XCTAssertTrue(row.turnsTo("1"), "the switch stayed off")
        for _ in 0..<12 where !app.buttons["newTheme"].isHittable { app.scrollBack() }
        app.buttons["newTheme"].tap()
        // On the simple maker, with every tool one press away.
        XCTAssertTrue(app.buttons["allTools"].waitForExistence(timeout: 5), "the new editor didn't open")
        app.buttons["allTools"].tap()
        XCTAssertTrue(app.buttons["tool-colours"].waitForExistence(timeout: 5), "no tools behind All tools")
    }

    /// Own themes can be renamed, copied and deleted from a long press and
    /// from their "…" button, with Undo; built-in themes can only be copied.
    func testOwnThemesRenameDuplicateDeleteAndUndo() {
        app.buttons["settingsButton"].tap()
        app.buttons["themesRow"].tap()
        // Copy a built-in theme: its menu has no Delete.
        let builtIn = app.buttons["theme-ember"]
        XCTAssertTrue(builtIn.waitForExistence(timeout: 5))
        builtIn.press(forDuration: 1.0)
        XCTAssertFalse(app.buttons["deleteThemeAction"].waitForExistence(timeout: 2), "a built-in theme offers Delete")
        let copy = app.buttons["Make a copy to edit"]
        XCTAssertTrue(copy.waitForExistence(timeout: 3), "no copy action on a built-in theme")
        XCTAssertTrue(copy.isEnabled, "the copy action is greyed out")
        copy.tap()
        // "Make a copy to edit" opens the copy in the editor; back to the list.
        sleep(2)
        let seen = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        seen.name = "copy-to-edit"
        seen.lifetime = .keepAlways
        add(seen)
        XCTAssertTrue(app.buttons["editorUndo"].waitForExistence(timeout: 5), "the copy didn't open to edit")
        app.buttons["BackButton"].firstMatch.tapHere(in: app)
        let mine = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'theme-custom-'")).firstMatch
        // Own themes are listed after the built-in ones: scroll down to them.
        app.scrollOn(to: mine, pages: 8)
        XCTAssertTrue(mine.waitForExistence(timeout: 5), "copy not listed")
        XCTAssertTrue(mine.label.hasPrefix("Ember copy, light and dark"), mine.label)

        // Rename from the "…" button.
        let more = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'more-custom-'")).firstMatch
        XCTAssertTrue(more.exists, "own theme has no … button")
        more.tap()
        app.buttons["Rename"].tap()
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        field.tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 40) + "Renamed")
        app.alerts.buttons["Rename"].tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'theme-custom-' AND label BEGINSWITH 'Renamed'")).firstMatch
            .waitForExistence(timeout: 3), "rename didn't stick")

        // Delete from a long press, then undo. Its foot alone shows under the
        // bar on iOS 26, where a press on its middle reaches nothing.
        for _ in 0..<4 where mine.frame.midY < app.navigationBars.firstMatch.frame.maxY + 20 {
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.5))
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: 160)), withVelocity: 300, thenHoldForDuration: 0.2)
        }
        mine.press(forDuration: 1.0)
        XCTAssertTrue(app.buttons["deleteThemeAction"].waitForExistence(timeout: 3), "own theme's long press has no Delete")
        app.buttons["deleteThemeAction"].tap()
        let confirm = app.buttons.matching(identifier: "Delete theme").allElementsBoundByIndex.last { $0.isHittable }
        XCTAssertNotNil(confirm, "no confirm button")
        confirm?.tap()
        XCTAssertTrue(app.buttons["undoDeleteTheme"].waitForExistence(timeout: 3), "no Undo after deleting")
        XCTAssertFalse(mine.exists, "deleted theme still listed")
        app.buttons["undoDeleteTheme"].tap()
        XCTAssertTrue(mine.waitForExistence(timeout: 3), "Undo didn't bring the theme back")
    }

    /// Spotify-style themes open "…" as the app's own sheet: the song at the
    /// top, big rows, and the sleep timer as a page inside it.
    func testMoreOpensTheAppsOwnSheetWithSleepTimer() {
        openNowPlaying()
        let more = app.buttons["moreButton"]
        XCTAssertTrue(more.waitForExistence(timeout: 5), "Midnight's … isn't the app's own sheet")
        more.tap()
        for id in ["action-addToPlaylist", "action-addToQueue", "action-goToQueue", "action-sleep"] {
            XCTAssertTrue(app.buttons[id].waitForExistence(timeout: 3), "the … sheet has no \(id)")
        }
        app.buttons["action-sleep"].tap()
        let fifteen = app.buttons["sleep-15 minutes"]
        XCTAssertTrue(fifteen.waitForExistence(timeout: 3), "sleep timer page didn't open")
        fifteen.tap()
        XCTAssertTrue(app.buttons["action-sleep"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["action-sleep"].label.contains("Sleep timer:"), "timer not shown as set: \(app.buttons["action-sleep"].label)")
        // Go to queue closes the sheet and opens the queue.
        app.buttons["action-goToQueue"].tap()
        XCTAssertTrue(app.buttons["Close"].waitForExistence(timeout: 5), "Go to queue didn't open the queue")
    }

    /// Like Spotify: a tap on the like button saves to Liked Songs and opens
    /// "Save in" at once, Liked Songs ticked, where playlists can be ticked
    /// and unticked together and saved with Done, with Undo.
    func testLikeThenSaveInManyPlacesWithUndo() {
        openNowPlaying()
        let like = app.buttons["likeButton"]
        XCTAssertTrue(like.waitForExistence(timeout: 5))
        sleep(1)
        like.tap()
        let liked = app.buttons["saveIn-liked"]
        XCTAssertTrue(liked.waitForExistence(timeout: 5), "the first tap didn't open Save in")
        XCTAssertTrue(liked.isSelected, "Liked Songs isn't ticked when Save in opens")
        for id in ["newPlaylist", "saveInSort", "saveInDone"] {
            XCTAssertTrue(app.buttons[id].exists || app.descendants(matching: .any)[id].exists, "Save in has no \(id)")
        }
        XCTAssertTrue(saveInSearch.exists, "Save in has no search field")
        // Song counts under the names.
        XCTAssertTrue(app.text("7 songs").exists, "no song count under a playlist")

        let first = app.buttons["saveIn-demolist1"]
        let second = app.buttons["saveIn-demolist2"]
        XCTAssertTrue(first.exists && second.exists)
        first.tap(); second.tap()
        XCTAssertTrue(first.isSelected && second.isSelected, "rows don't tick")
        app.buttons["saveInDone"].tap()
        XCTAssertTrue(app.text("Saved in 3 places").waitForExistence(timeout: 3) || app.text("Saved in Playlist 1").exists
                      || app.texts("Saved in").firstMatch.exists, "no confirmation after Done")
        XCTAssertTrue(app.buttons["toastUndo"].exists, "no Undo")

        // Opening it again shows the ticks kept; search narrows the list.
        sleep(6)
        like.tap()
        // Its row under Recently added to: the ordinary one may be below a small screen.
        let again = app.buttons["saveIn-recent-demolist2"]
        XCTAssertTrue(again.waitForExistence(timeout: 5), "Save in didn't open again")
        XCTAssertTrue(again.isSelected, "saved playlist not ticked next time")
        XCTAssertTrue(app.buttons["saveIn-recent-demolist1"].exists, "no Recently added to section")
        saveInSearch.tap()
        app.typeText("Playlist 12")
        XCTAssertTrue(app.buttons["saveIn-demolist12"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["saveIn-demolist3"].exists, "search didn't narrow the list")
        let narrowed = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        narrowed.name = "save-in-search"; narrowed.lifetime = .keepAlways
        add(narrowed)
        app.buttons["Clear search"].tap()
        XCTAssertTrue(app.buttons["newPlaylist"].waitForExistence(timeout: 3), "the list went away")
        XCTAssertTrue(app.buttons["saveIn-recent-demolist1"].waitForExistence(timeout: 3) || app.buttons["saveIn-recent-demolist2"].exists,
                      "the X didn't clear the search")
    }

    private var saveInSearch: XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(
            format: "(elementType == %d OR elementType == %d) AND (label == 'Find playlist' OR placeholderValue == 'Find playlist')",
            XCUIElement.ElementType.textField.rawValue, XCUIElement.ElementType.searchField.rawValue)).firstMatch
    }

    /// Search boxes open again and again without closing the app: the one in
    /// Save in did so now and then on iOS 26 (build 201).
    func testSearchBoxesOpenAgainAndAgain() {
        func again(_ place: String, times: Int = 6) {
            for time in 1...times {
                let field = app.searchFields.firstMatch
                if !field.waitForExistence(timeout: 3) || !field.isHittable { app.swipeDown(velocity: .slow) }
                XCTAssertTrue(field.waitForExistence(timeout: 5), "\(place): no search box, time \(time)")
                field.tap()
                app.typeText("a")
                XCTAssertEqual(app.state, .runningForeground, "\(place): the app closed, time \(time)")
                let close = app.buttons.matching(NSPredicate(format: "label IN {'Cancel', 'Close', 'close'}")).firstMatch
                XCTAssertTrue(close.waitForExistence(timeout: 3), "\(place): no way out of the search box")
                close.tap()
            }
        }
        app.buttons["tab-Search"].tap()
        again("Search")
        app.buttons["tab-Library"].tap()
        again("Library")
        app.text("Playlist 2").firstMatch.tapHere(in: app)
        again("A playlist")
    }

    /// Themes > More themes: pick one, see it, add it, and it's in use and
    /// among your own.
    func testAThemeFromTheGallery() {
        app.terminate()
        // No "-theme": it would win over the theme picked here.
        app.launchArguments = ["-demo", "-demoArt", "-demoPlaying", "-demoFresh"]
        app.launch()
        app.buttons["settingsButton"].tap()
        app.buttons["themesRow"].tap()
        XCTAssertTrue(app.buttons["newTheme"].waitForExistence(timeout: 5))
        func keep(_ name: String) {
            sleep(2)
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = name; shot.lifetime = .keepAlways; add(shot)
        }
        let more = app.buttons["themeGallery"].firstMatch
        app.scrollOn(to: more, pages: 14)
        keep("gallery-row")
        more.tapHere(in: app)
        let paper = app.buttons["gallery-sunday-paper"]
        XCTAssertTrue(paper.waitForExistence(timeout: 8), "the gallery is empty")
        keep("gallery-1")
        app.scrollOn()
        keep("gallery-2")
        app.scrollOn()
        for page in 4..<9 where !app.buttons["sendInTheme"].firstMatch.exists {
            keep("gallery-page-\(page)")
            app.scrollOn()
        }
        XCTAssertTrue(app.buttons["sendInTheme"].firstMatch.waitForExistence(timeout: 5), "no way to send one in")
        keep("gallery-3")
        // All of it below the title bar: a press on its middle must not land on the bar.
        let bar = app.navigationBars["More themes"].frame.maxY
        for _ in 0..<6 where !paper.isHittable || paper.frame.minY < bar { app.scrollBack() }
        paper.tap()
        XCTAssertTrue(app.buttons["addTheme"].waitForExistence(timeout: 5), "the theme didn't open")
        XCTAssertFalse(app.buttons["openThemeFile"].exists, "it asks for a file")
        keep("gallery-pick")
        app.buttons["addTheme"].tap()
        let added = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS 'Added'"), object: paper)
        XCTAssertEqual(XCTWaiter().wait(for: [added], timeout: 8), .completed, "not marked as added")
        keep("gallery-added")
        app.navigationBars["More themes"].buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Themes"].waitForExistence(timeout: 5), "Back didn't go back")
        let mine = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'theme-own-' AND label BEGINSWITH 'Sunday paper'")).firstMatch
        for _ in 0..<14 where !(mine.exists && mine.isHittable) { app.scrollBack() }
        XCTAssertTrue(mine.exists, "the added theme isn't among your own")
        XCTAssertTrue(mine.turnsSelected(), "the added theme isn't in use")
    }

    // What the screen showed as a test failed.
    override func record(_ issue: XCTIssue) {
        // The newest iOS also reports things here that fail nothing: say what they are.
        print("Reported: \(issue.type.rawValue) \(issue.compactDescription.prefix(300))")
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        // Two pictures of one name overwrite each other: the harmless kind has its own.
        shot.name = (issue.type.rawValue > 10 ? "reported-" : "failed-") + name.filter { $0.isLetter || $0.isNumber }
        shot.lifetime = .keepAlways
        add(shot)
        super.record(issue)
    }

    /// Tapping the cover shows it full screen on black, where a drag tilts
    /// it; X closes it, and Go to album is there too.
    func testCoverOpensFullScreenAndTilts() {
        openNowPlaying()
        let cover = app.descendants(matching: .any)["nowPlayingCover"]
        XCTAssertTrue(cover.waitForExistence(timeout: 5), "no cover on Now Playing")
        cover.tap()
        let art = app.descendants(matching: .any)["artViewerCover"]
        XCTAssertTrue(art.waitForExistence(timeout: 3), "tapping the cover didn't open it full screen")
        XCTAssertTrue(app.buttons["artViewerAlbum"].exists, "no Go to album in the full-screen art")
        let from = art.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        from.press(forDuration: 0.1, thenDragTo: art.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.1)))
        XCTAssertTrue(art.exists, "dragging on the art closed it")
        app.buttons["closeArtViewer"].tap()
        XCTAssertTrue(app.buttons["closeNowPlaying"].waitForExistence(timeout: 3), "X didn't go back to Now Playing")
    }

    // MARK: Speed sheet: own presets only, deletable, one Done

    func testPresetsSaveDeleteAndOneDone() {
        openNowPlaying()
        app.openSpeed()
        XCTAssertTrue(app.buttons["Save as preset…"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.text("Nightcore").exists, "built-in presets should be gone")

        app.buttons["Save as preset…"].tap()
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        field.typeText("Mine")
        app.alerts.buttons["Save"].tap()
        let mine = app.text("Mine")
        // The newest is the last one.
        if !mine.waitForExistence(timeout: 2) || !mine.isHittable { app.swipeUp(velocity: .slow); sleep(1) }
        XCTAssertTrue(mine.waitForExistence(timeout: 3), "saved preset not listed")

        app.buttons["Edit"].tap()
        XCTAssertEqual(app.buttons.matching(identifier: "Done").count, 1, "two Done buttons in edit mode")
        app.buttons["Done"].tap()

        mine.swipeLeft()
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

/// On every theme, Now Playing's background must run up behind the status bar
/// (no white strip around the Dynamic Island). Compares the colour in the
/// status bar with the colour just below it, beside the close button.
final class ThemeEdgeTests: XCTestCase {
    /// Ten themes one after another: over the usual 4 minutes on a slow Mac.
    override func setUp() { executionTimeAllowance = 540 }

    private let themes = ["cover", "midnight", "spotifast", "ember-night", "ember-day",
                          "studio-night", "studio-day", "photocopy", "redblack", "glass", "disc"]

    /// Dragging a seek bar, the disc's ring included, never pulls Now
    /// Playing down, even when the finger moves mostly downward (the left of
    /// the ring), on every theme.
    func testSeekingNeverPullsNowPlayingDown() {
        continueAfterFailure = true
        for theme in themes {
            let app = XCUIApplication()
            app.launchArguments = ["-demo", "-theme", theme]
            app.launch()
            let mini = app.text("Queue song 1 with a fairly long title").firstMatch
            guard mini.waitForExistence(timeout: 10) else { XCTFail("\(theme): no mini player"); continue }
            mini.tapMini(in: app)
            let close = app.buttons["closeNowPlaying"]
            guard close.waitForExistence(timeout: 5) else { XCTFail("\(theme): Now Playing didn't open"); continue }
            sleep(1)
            let bars = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Song position'"))
            _ = bars.firstMatch.waitForExistence(timeout: 3)
            // The disc theme also keeps a hidden flat bar; take the biggest.
            guard let bar = bars.allElementsBoundByIndex.max(by: { $0.frame.height < $1.frame.height }), bar.frame.height > 10
            else { XCTFail("\(theme): no seek bar"); continue }
            let f = bar.frame
            let from: CGVector, to: CGVector
            if theme == "disc" {
                // Along the left side of the ring, between 8 and 11 o'clock: the
                // finger moves mostly up or down. Run both ways below.
                from = CGVector(dx: 0.5 + 0.47 * cos(160 * .pi / 180), dy: 0.5 + 0.47 * sin(160 * .pi / 180))
                to = CGVector(dx: 0.5 + 0.47 * cos(230 * .pi / 180), dy: 0.5 + 0.47 * sin(230 * .pi / 180))
            } else {
                from = CGVector(dx: 0.3, dy: 0.5)
                // Slanted: straight down from it is a pull (PullTests).
                to = CGVector(dx: 0.3 + 150 / max(1, f.width), dy: 0.5 + 150 / max(1, f.height))
            }
            // A flat bar is only ever touched from the bar itself: a drag from the page
            // below it scrolls to the lyrics, as it should. The ring goes both ways.
            for (a, b) in theme == "disc" ? [(to, from), (from, to)] : [(from, to)] {
                let start = bar.coordinate(withNormalizedOffset: a)
                start.press(forDuration: 0.15, thenDragTo: bar.coordinate(withNormalizedOffset: b), withVelocity: 600, thenHoldForDuration: 0.1)
                sleep(1)
                XCTAssertTrue(close.exists && close.isHittable, "\(theme): seeking pulled Now Playing down")
                if !close.exists { break }
            }
            app.terminate()
        }
    }

    /// A song with a Canvas shows it on every theme; the switch by the title
    /// goes to the cover and back, and a tap on the video hides the controls.
    func testCanvasShowsOnEveryTheme() {
        continueAfterFailure = true
        for theme in themes {
            let app = XCUIApplication()
            app.launchArguments = ["-demo", "-demoCanvas", "-demoLyrics", "-canvasShown", "YES", "-theme", theme]
            app.launch()
            let mini = app.text("Queue song 1 with a fairly long title").firstMatch
            guard mini.waitForExistence(timeout: 10) else { XCTFail("\(theme): no mini player"); continue }
            mini.tapMini(in: app)
            let toggle = app.buttons["canvasSwitch"]
            guard toggle.waitForExistence(timeout: 10) else {
                let missing = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
                missing.name = "canvas-missing-\(theme)"; missing.lifetime = .keepAlways
                add(missing)
                XCTFail("\(theme): no Canvas"); continue
            }
            sleep(1)
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = "canvas-\(theme)"; shot.lifetime = .keepAlways
            add(shot)
            XCTAssertTrue(toggle.isHittable, "\(theme): the switch can't be tapped")
            // Dark enough for white text behind the controls: nearly black as
            // Spotify, or the theme's own ground.
            let brightest = ["ember-night", "ember-day", "studio-night", "studio-day", "glass"].contains(theme) ? 150 : 90
            let window = app.windows.firstMatch.frame, image = XCUIScreen.main.screenshot().image
            for y in [0.72, 0.85] {
                if let c = pixel(image, CGPoint(x: 14, y: window.height * y), window.width) {
                    XCTAssertLessThan(max(c.0, c.1, c.2), brightest, "\(theme): too bright behind the controls at \(y) (\(c))")
                }
            }
            let area = app.descendants(matching: .any)["canvasArea"].firstMatch
            if theme.hasPrefix("ember") {
                // There the picture is the play button, video or not.
                XCTAssertTrue(area.exists, "\(theme): the video isn't shown")
                XCTAssertTrue(app.buttons["queueButton"].isHittable && app.buttons["lyricsButton"].isHittable, "\(theme): the row under the card is missing")
            } else if theme == "disc" {
                XCTAssertFalse(area.exists, "the disc keeps its place over the video")
            } else {
                XCTAssertTrue(area.exists, "\(theme): the video isn't shown")
                area.tapHere(in: app); sleep(1)
                // There only while the controls are gone. Asking for the unseen buttons
                // themselves says nothing: a test still finds them.
                XCTAssertTrue(app.descendants(matching: .any)["canvasIdle"].firstMatch.exists, "\(theme): the controls stayed")
                XCTAssertTrue(app.buttons["closeNowPlaying"].isHittable, "\(theme): the top bar went too")
                // The controls that faded have one of their own.
                XCTAssertTrue(app.buttons.matching(identifier: "likeButton").allElementsBoundByIndex.contains { $0.isHittable }, "\(theme): the saved mark went too")
                XCTAssertTrue(app.descendants(matching: .any)["liveLyric"].firstMatch.isHittable, "\(theme): the line being sung went away")
                let idle = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
                idle.name = "canvas-idle-\(theme)"; idle.lifetime = .keepAlways
                add(idle)
                area.tapHere(in: app); sleep(1)
                XCTAssertTrue(app.buttons["queueButton"].isHittable, "\(theme): the controls didn't come back")
            }
            app.terminate()
        }
    }

    /// On every theme the like/saved button on Now Playing and in the mini
    /// player opens "Save in", with Liked Songs ticked.
    func testSaveButtonOpensSaveInOnEveryTheme() {
        continueAfterFailure = true
        for theme in themes {
            let app = XCUIApplication()
            app.launchArguments = ["-demo", "-theme", theme]
            app.launch()
            let mini = app.text("Queue song 1 with a fairly long title").firstMatch
            guard mini.waitForExistence(timeout: 10) else { XCTFail("\(theme): no mini player"); continue }
            let miniSave = app.buttons["miniSave"]
            // Afterglow's small player has the song and play, and nothing else.
            if theme == "cover" {
                XCTAssertFalse(miniSave.exists, "Afterglow's small player got a button more")
            } else if miniSave.waitForExistence(timeout: 3) {
                miniSave.tap()
                XCTAssertTrue(app.buttons["saveIn-liked"].waitForExistence(timeout: 5), "\(theme): the mini player's save button didn't open Save in")
                XCTAssertTrue(app.buttons["saveIn-liked"].isSelected, "\(theme): Liked Songs isn't ticked")
                app.navigationBars.buttons["Cancel"].tap()
                sleep(1)
            } else { XCTFail("\(theme): no save button in the mini player") }
            mini.tapMini(in: app)
            guard app.buttons["closeNowPlaying"].waitForExistence(timeout: 5) else { XCTFail("\(theme): Now Playing didn't open"); continue }
            sleep(1)
            let like = app.buttons["likeButton"]
            guard like.waitForExistence(timeout: 3) else { XCTFail("\(theme): no save button on Now Playing"); continue }
            like.tap()
            XCTAssertTrue(app.buttons["saveIn-liked"].waitForExistence(timeout: 5), "\(theme): Now Playing's save button didn't open Save in")
            app.terminate()
        }
    }

    /// A song playing from Liked Songs shows as saved, on every theme, in the
    /// mini player and on Now Playing.
    func testSongsFromLikedSongsShowSavedOnEveryTheme() {
        continueAfterFailure = true
        for theme in themes {
            let app = XCUIApplication()
            app.launchArguments = ["-demo", "-demoPlaysLiked", "-theme", theme]
            app.launch()
            let mini = app.text("Liked Songs song 1 with a fairly long title").firstMatch
            guard mini.waitForExistence(timeout: 10) else { XCTFail("\(theme): no mini player"); continue }
            // Long enough for the check with Spotify to have answered too.
            sleep(1)
            if theme != "cover" { XCTAssertEqual(app.buttons["miniSave"].label, "Saved. Change where it's saved", "\(theme): the mini player shows it as not saved") }
            mini.tapMini(in: app)
            let like = app.buttons["likeButton"]
            guard like.waitForExistence(timeout: 5) else { XCTFail("\(theme): no save button on Now Playing"); continue }
            XCTAssertEqual(like.label, "Remove from Liked Songs", "\(theme): Now Playing shows it as not saved")
            app.terminate()
        }
    }

    /// The owner: a dark band behind the back button cut the artist's picture
    /// off. It runs to the very top on every theme (light and dark ones), and
    /// the bar only fills once the name has scrolled up into it.
    func testArtistPictureRunsUnderTheBar() {
        continueAfterFailure = true
        for theme in themes {
            let app = XCUIApplication()
            app.launchArguments = ["-demo", "-demoPhoto", "-theme", theme]
            app.launch()
            let mini = app.text("Queue song 1 with a fairly long title").firstMatch
            guard mini.waitForExistence(timeout: 10) else { XCTFail("\(theme): no mini player"); continue }
            mini.tapMini(in: app)
            // The app's own sheet on some themes, iOS's menu on the others.
            let more = app.buttons.matching(NSPredicate(format: "identifier == 'moreButton' OR label == 'More'")).firstMatch
            guard more.waitForExistence(timeout: 5) else { XCTFail("\(theme): Now Playing didn't open"); continue }
            more.tapHere(in: app)
            let go = app.buttons.matching(NSPredicate(format: "identifier == 'action-goToAlbum' OR label == 'Go to album'")).firstMatch
            guard go.waitForExistence(timeout: 5) else { XCTFail("\(theme): no Go to album"); continue }
            go.tap()
            let artist = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'albumArtist-'")).firstMatch
            guard artist.waitForExistence(timeout: 8) else { XCTFail("\(theme): no artist link"); continue }
            artist.tap()
            guard app.buttons["artistFollow"].waitForExistence(timeout: 8) else { XCTFail("\(theme): no artist page"); continue }
            sleep(1)
            let shot = XCUIScreen.main.screenshot()
            let picture = XCTAttachment(screenshot: shot)
            picture.name = "artist-\(theme)"
            picture.lifetime = .keepAlways
            add(picture)
            let width = app.windows.firstMatch.frame.width
            var last: (Int, Int, Int)?
            for y in stride(from: CGFloat(2), through: 150, by: 2) {
                guard let c = pixel(shot.image, CGPoint(x: width * 0.62, y: y), width) else { XCTFail("\(theme): no pixels"); break } // Between the clock and the signal, on every iPhone.
                XCTAssertGreaterThan(c.0 - c.2, 30, "\(theme): the picture doesn't show at \(y) (\(c))")
                if let l = last {
                    XCTAssertLessThan(abs(c.0 - l.0) + abs(c.1 - l.1) + abs(c.2 - l.2), 40, "\(theme): a hard edge at \(y) (\(l) to \(c))")
                }
                last = c
            }
            app.swipeUp()
            sleep(1)
            let scrolled = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            scrolled.name = "artist-\(theme)-scrolled"
            scrolled.lifetime = .keepAlways
            add(scrolled)
        }
    }

    func testNowPlayingBackgroundReachesTheTop() {
        continueAfterFailure = true
        for theme in themes {
            let app = XCUIApplication()
            app.launchArguments = ["-demo", "-theme", theme]
            app.launch()
            let mini = app.text("Queue song 1 with a fairly long title").firstMatch
            guard mini.waitForExistence(timeout: 10) else { XCTFail("\(theme): no mini player"); continue }
            sleep(1)
            let home = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            home.name = "theme-\(theme)-home"
            home.lifetime = .keepAlways
            add(home)
            mini.tapMini(in: app)
            let close = app.buttons["closeNowPlaying"]
            guard close.waitForExistence(timeout: 5) else { XCTFail("\(theme): Now Playing didn't open"); continue }
            sleep(1)
            let shot = XCUIScreen.main.screenshot()
            let attachment = XCTAttachment(screenshot: shot)
            attachment.name = "theme-\(theme)-nowplaying"
            attachment.lifetime = .keepAlways
            add(attachment)

            let window = app.windows.firstMatch.frame
            // A spot in the status bar away from the clock and icons, and one
            // just under it on the same side.
            let top = CGPoint(x: window.width * 0.3, y: 2)
            let below = CGPoint(x: window.width * 0.3, y: close.frame.minY - 4)
            guard let a = pixel(shot.image, top, window.width), let b = pixel(shot.image, below, window.width) else {
                XCTFail("\(theme): couldn't read pixels"); continue
            }
            let diff = abs(a.0 - b.0) + abs(a.1 - b.1) + abs(a.2 - b.2)
            XCTAssertLessThan(diff, 60, "\(theme): status bar \(a) vs page \(b) — background stops below the status bar")
            let lyrics = app.text("Lyrics").firstMatch
            if theme.hasPrefix("ember") || theme == "glass" {
                XCTAssertTrue(app.buttons["lyricsButton"].isHittable, "\(theme): no way to the lyrics")
            } else if lyrics.waitForExistence(timeout: 3) {
                XCTAssertLessThanOrEqual(lyrics.frame.minY + 40, window.maxY, "\(theme): Lyrics card is cut off at the bottom (\(lyrics.frame))")
                // As Spotify: the card only peeks at the bottom, leaving the room to the cover.
                XCTAssertGreaterThan(lyrics.frame.minY, window.height * 0.8, "\(theme): the Lyrics card takes room from the cover (\(lyrics.frame))")
            } else { XCTFail("\(theme): no Lyrics card on Now Playing") }
            let cover = app.descendants(matching: .any)["nowPlayingCover"]
            if cover.exists && window.height > window.width {
                XCTAssertGreaterThan(cover.frame.width, min(window.width - 60, 520, window.height * 0.33) * 0.85,
                                     "\(theme): the cover isn't near full width (\(cover.frame.width) of \(window.width))")
            }
            // Every filled button's icon must show against its own fill.
            for name in ["playPause", "speedButton"] {
                // The biggest match: Now Playing's own, not the mini player's under it.
                guard let b = app.buttons.matching(identifier: name).allElementsBoundByIndex
                    .filter({ !$0.frame.isEmpty && window.contains($0.frame) })
                    .max(by: { $0.frame.width < $1.frame.width }) else { continue }
                let c = contrast(shot.image, b.frame.insetBy(dx: b.frame.width * 0.2, dy: b.frame.height * 0.2), window.width)
                XCTAssertGreaterThanOrEqual(c, 2, "\(theme): \(name)'s icon barely shows on its fill (contrast \(c))")
            }
            app.terminate()
        }
    }

    /// Each theme puts the title where the app it's modelled on does: the
    /// upload-page themes at the top over the art, the others under the cover.
    func testTitleSitsWhereTheThemeSays() {
        continueAfterFailure = true
        let top: Set<String> = ["ember-night", "ember-day"]
        for theme in themes {
            let app = XCUIApplication()
            app.launchArguments = ["-demo", "-theme", theme]
            app.launch()
            let mini = app.text("Queue song 1 with a fairly long title").firstMatch
            guard mini.waitForExistence(timeout: 10) else { XCTFail("\(theme): no mini player"); continue }
            mini.tapMini(in: app)
            guard app.buttons["closeNowPlaying"].waitForExistence(timeout: 5) else { XCTFail("\(theme): Now Playing didn't open"); continue }
            sleep(1)
            let close = app.buttons["closeNowPlaying"].frame
            // Not the one on Home, under the player.
            let home = app.buttons["homeNow"].firstMatch, big = home.exists ? home.frame : .null
            let titles = app.staticTexts.matching(NSPredicate(format: "label == %@", "Queue song 1 with a fairly long title"))
                .allElementsBoundByIndex.filter { $0.frame.minY > close.minY && !big.contains($0.frame) }
            guard let title = titles.min(by: { $0.frame.minY < $1.frame.minY }) else { XCTFail("\(theme): no title on Now Playing"); continue }
            let height = app.windows.firstMatch.frame.height
            let cover = app.descendants(matching: .any)["nowPlayingCover"]
            if top.contains(theme) {
                XCTAssertLessThan(title.frame.minY, height * 0.3, "\(theme): the title should sit at the top (\(title.frame))")
            } else if cover.exists && cover.frame.height > 40 {
                // Under the cover, however big the screen lets the cover be.
                // Studio's reflection counts as part of the cover: measure the square.
                XCTAssertGreaterThanOrEqual(title.frame.minY, cover.frame.minY + min(cover.frame.height, cover.frame.width) - 2, "\(theme): the title should sit under the cover (\(title.frame), cover \(cover.frame))")
            } else {
                XCTAssertGreaterThan(title.frame.minY, height * 0.33, "\(theme): the title should sit under the cover (\(title.frame))")
            }
            app.terminate()
        }
    }

    /// On every theme, the words on bar buttons (Done, Close, Save, Edit…)
    /// stay on one line: a wide theme font once wrapped Settings' Done into
    /// "Don / e".
    func testBarButtonsStayOnOneLine() {
        continueAfterFailure = true
        for theme in themes {
            let app = XCUIApplication()
            app.launchArguments = ["-demo", "-theme", theme]
            app.launch()
            guard app.buttons["settingsButton"].waitForExistence(timeout: 10) else { XCTFail("\(theme): no Settings button"); continue }
            app.buttons["settingsButton"].tap()
            checkBar(app, "\(theme) Settings", expect: "Done")
            app.buttons["themesRow"].tap()
            if app.buttons["newTheme"].waitForExistence(timeout: 5) {
                app.buttons["newTheme"].tap()
                checkBar(app, "\(theme) theme editor", expect: "Save")
            }
            app.terminate()
            app.launch()
            let mini = app.text("Queue song 1 with a fairly long title").firstMatch
            guard mini.waitForExistence(timeout: 10) else { XCTFail("\(theme): no mini player"); continue }
            mini.tapMini(in: app)
            guard app.buttons["queueButton"].waitForExistence(timeout: 5) else { XCTFail("\(theme): Now Playing didn't open"); continue }
            app.buttons["queueButton"].tap()
            checkBar(app, "\(theme) queue", expect: "Close")
            app.terminate()
        }
    }

    private func checkBar(_ app: XCUIApplication, _ place: String, expect: String) {
        guard app.buttons[expect].firstMatch.waitForExistence(timeout: 5) else { XCTFail("\(place): no \(expect) button"); return }
        sleep(1)
        var seen = 0
        for bar in app.navigationBars.allElementsBoundByIndex {
            for b in bar.buttons.allElementsBoundByIndex where !b.label.isEmpty {
                for t in b.staticTexts.allElementsBoundByIndex where !t.frame.isEmpty {
                    seen += 1
                    // One line of bar text is about 20-24 pt tall; two lines are 40+.
                    XCTAssertLessThan(t.frame.height, 32, "\(place): \"\(t.label)\" wraps onto more than one line (\(t.frame))")
                    XCTAssertLessThanOrEqual(t.frame.width, b.frame.width + 1, "\(place): \"\(t.label)\" spills out of its button")
                }
            }
        }
        _ = seen  // Bar buttons may read as one element; BarButtonTests measures them directly.
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "bar-\(place)"
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// The contrast between the darkest and lightest pixels in a box: about 1
    /// when an icon is the same colour as what it sits on.
    private func contrast(_ image: UIImage, _ box: CGRect, _ width: CGFloat) -> Double {
        var lo = 1.0, hi = 0.0
        for i in 0..<9 { for j in 0..<9 {
            let p = CGPoint(x: box.minX + box.width * CGFloat(i) / 8, y: box.minY + box.height * CGFloat(j) / 8)
            guard let c = pixel(image, p, width) else { continue }
            func lin(_ v: Int) -> Double { let x = Double(v) / 255; return x <= 0.03928 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
            let l = 0.2126 * lin(c.0) + 0.7152 * lin(c.1) + 0.0722 * lin(c.2)
            lo = min(lo, l); hi = max(hi, l)
        } }
        return hi < lo ? 1 : (hi + 0.05) / (lo + 0.05)
    }
}

/// The colour at a point of a screenshot of a screen `width` points wide.
private func pixel(_ image: UIImage, _ point: CGPoint, _ width: CGFloat) -> (Int, Int, Int)? {
    guard let cg = image.cgImage else { return nil }
    let scale = CGFloat(cg.width) / width
    let x = Int(point.x * scale), y = Int(max(0, point.y) * scale)
    guard x < cg.width, y < cg.height,
          let crop = cg.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)) else { return nil }
    var data = [UInt8](repeating: 0, count: 4)
    let ctx = CGContext(data: &data, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    ctx?.draw(crop, in: CGRect(x: 0, y: 0, width: 1, height: 1))
    return (Int(data[0]), Int(data[1]), Int(data[2]))
}
