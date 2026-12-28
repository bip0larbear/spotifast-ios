import XCTest

/// The theme editor's preview against the real screens, picture against
/// picture. Made-up data, nothing saved.
final class PreviewTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = true
        executionTimeAllowance = 600
        app = XCUIApplication()
    }

    private func launch(_ theme: String) {
        app.terminate()
        app.launchArguments = ["-demo", "-demoLyrics", "-newThemeEditor", "YES", "-easyThemeMaker", "NO", "-editorMoreOptions", "YES", "-theme", theme]
        app.launch()
        XCTAssertTrue(app.buttons["tab-Home"].waitForExistence(timeout: 10))
    }

    /// A new theme starts as a copy of the one in use.
    private func openEditor() {
        app.buttons["settingsButton"].tap()
        app.buttons["themesRow"].tap()
        XCTAssertTrue(app.buttons["newTheme"].waitForExistence(timeout: 5))
        app.buttons["newTheme"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["themePreview"].waitForExistence(timeout: 5), "no preview")
        sleep(2)
    }

    private func keep(_ image: UIImage, _ name: String) {
        let a = XCTAttachment(image: image)
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    /// The preview's part of the screen, on its own.
    private func preview(_ id: String) -> UIImage? {
        let frame = app.descendants(matching: .any)[id].firstMatch.frame
        let shot = XCUIScreen.main.screenshot().image
        guard let cg = shot.cgImage, frame.width > 20 else { return nil }
        let scale = CGFloat(cg.width) / app.windows.firstMatch.frame.width
        return cg.cropping(to: CGRect(x: frame.minX * scale, y: frame.minY * scale, width: frame.width * scale, height: frame.height * scale))
            .map { UIImage(cgImage: $0) }
    }

    /// Both pictures shrunk to the same few cells, red, green and blue each.
    private func cells(_ image: UIImage, _ w: Int, _ h: Int) -> [Int] {
        guard let cg = image.cgImage else { return [] }
        var data = [UInt8](repeating: 0, count: w * h * 4)
        guard let context = CGContext(data: &data, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return [] }
        context.interpolationQuality = .high
        context.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        // Not the status bar (only the phone has a clock) or the rounded corners.
        return (h / 12..<h - 2).flatMap { y in (1..<w - 1).flatMap { x in (0..<3).map { Int(data[(y * w + x) * 4 + $0]) } } }
    }

    private func difference(_ a: UIImage?, _ b: UIImage?) -> Double {
        guard let a, let b else { return 255 }
        let x = cells(a, 24, 48), y = cells(b, 24, 48)
        guard !x.isEmpty, x.count == y.count else { return 255 }
        return Double(zip(x, y).reduce(0) { $0 + abs($1.0 - $1.1) }) / Double(x.count)
    }

    private func same(_ small: UIImage?, _ real: UIImage, _ what: String) {
        if let small { keep(small, "\(what)-preview") }
        keep(real, "\(what)-real")
        let d = difference(small, real)
        XCTAssertLessThan(d, 14, "\(what): the preview doesn't match the real screen (\(d))")
    }

    func testThePreviewIsTheRealScreen() {
        var playing: [String: (small: UIImage?, real: UIImage)] = [:]
        for theme in ["midnight", "ember-night", "studio-day", "glass", "disc"] {
            launch(theme)
            openEditor()
            let small = preview("themePreview")
            let picker = app.segmentedControls["canvasScreen"]
            picker.buttons["Library"].tap(); sleep(2)
            let library = preview("screenPreview-library")
            picker.buttons["Album"].tap(); sleep(2)
            let album = preview("screenPreview-album")
            picker.buttons["Home"].tap(); sleep(2)
            let home = preview("screenPreview-home")

            launch(theme)
            sleep(1)
            same(home, XCUIScreen.main.screenshot().image, "\(theme)-home")
            app.buttons["tab-Library"].tap(); sleep(1)
            same(library, XCUIScreen.main.screenshot().image, "\(theme)-library")
            app.text("Queue song 1 with a fairly long title").firstMatch.tapMini(in: app)
            XCTAssertTrue(app.buttons["closeNowPlaying"].waitForExistence(timeout: 5)); sleep(1)
            let real = XCUIScreen.main.screenshot().image
            same(small, real, "\(theme)-playing")
            playing[theme] = (small, real)
            let more = app.buttons["moreButton"]
            if more.exists {
                more.tap()
                let go = app.buttons["action-goToAlbum"]
                if go.waitForExistence(timeout: 3) {
                    go.tap()
                    XCTAssertTrue(app.buttons["itemPlayButton"].waitForExistence(timeout: 8)); sleep(1)
                    same(album, XCUIScreen.main.screenshot().image, "\(theme)-album")
                }
            }
        }
        // The check itself can tell themes apart.
        if let a = playing["midnight"], let b = playing["ember-night"] {
            XCTAssertGreaterThan(difference(a.small, b.real), difference(a.small, a.real) + 5, "the comparison can't tell two themes apart")
        }
    }

    /// Each option changes the picture as soon as it's picked, and the lyric
    /// lane brings the sliding waveform it lies over.
    func testEveryOptionShowsInThePreview() {
        launch("midnight")
        openEditor()
        var before = preview("themePreview")
        func shows(_ id: String) {
            let chip = app.buttons[id]
            guard chip.waitForExistence(timeout: 3) else { XCTFail("no \(id)"); return }
            // Partly past the edge: bring its row along first, as a thumb would.
            for _ in 0..<3 where chip.frame.maxX > app.frame.maxX - 8 {
                let from = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: app.frame.maxX - 60, dy: chip.frame.midY))
                from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: -160, dy: 0)), withVelocity: 300, thenHoldForDuration: 0.2)
            }
            // Scrolled away in its tray, above or below: bring it back first.
            let top = app.buttons["tool-title"].exists ? app.buttons["tool-title"].frame.maxY + 50 : 0
            for _ in 0..<12 where chip.frame.minY < top || chip.frame.maxY > app.frame.maxY - 30 {
                let up = chip.frame.minY < top
                let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: up ? 0.75 : 0.92))
                from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: up ? 60 : -70)), withVelocity: 300, thenHoldForDuration: 0.3)
            }
            chip.tapHere(in: app)
            XCTAssertTrue(chip.turnsSelected(), "\(id) isn't lit")
            sleep(1)
            let after = preview("themePreview")
            if let after { keep(after, id) }
            if let before, let after {
                let changed = zip(cells(before, 60, 120), cells(after, 60, 120)).filter { abs($0 - $1) > 16 }.count
                XCTAssertGreaterThan(changed, 12, "\(id) changed nothing in the preview")
            }
            before = after
        }
        app.buttons["tool-seek"].tap(); sleep(1)
        before = preview("themePreview")
        for id in ["seek-blocks", "seek-wave", "seek-lane"] { shows(id) }
        XCTAssertTrue(app.buttons["seek-scroll"].isSelected, "the lane needs the sliding waveform")
        app.buttons["tool-title"].tap(); sleep(1)
        before = preview("themePreview")
        // Huge titles go on below by themselves.
        // Straight to a part further down; opened again, the tray is at its top.
        XCTAssertFalse(app.buttons["title-top"].isHittable)
        app.buttons["jump-Place"].tap(); sleep(1)
        XCTAssertTrue(app.buttons["title-top"].isHittable, "Place didn't open")
        app.buttons["tool-cover"].tap(); sleep(1); app.buttons["tool-title"].tap(); sleep(1)
        before = preview("themePreview")
        for id in ["face-poster", "size-huge", "title-caps", "font-serif", "title-top", "title-onCover", "side-right", "title-tags"] { shows(id) }
        XCTAssertTrue(app.buttons["title-wraps"].isSelected, "a huge title is still cut off")
        app.buttons["tool-buttons"].tap(); sleep(1)
        before = preview("themePreview")
        for id in ["play-bigRound", "play-bare", "chrome-handset"] { shows(id) }
        app.buttons["tool-cover"].tap(); sleep(1)
        before = preview("themePreview")
        for id in ["disc-cd", "disc-vinyl", "layout-fullArt", "layout-small", "layout-none"] { shows(id) }
    }

    /// Test mode: the real app in the theme being made, its idle look at a
    /// tap, and nothing kept on the way out.
    func testATestWearsTheThemeAndKeepsNothing() {
        launch("midnight")
        openEditor()
        app.buttons["testTheme"].tap()
        XCTAssertTrue(app.buttons["testBack"].waitForExistence(timeout: 8), "no Test mode header")
        sleep(1)
        keep(XCUIScreen.main.screenshot().image, "test-home")
        app.buttons["testIdle"].firstMatch.tapHere(in: app)
        XCTAssertTrue(app.descendants(matching: .any)["canvasIdle"].firstMatch.waitForExistence(timeout: 8), "the idle look didn't show")
        XCTAssertTrue(app.descendants(matching: .any)["liveLyric"].firstMatch.waitForExistence(timeout: 5), "no line being sung")
        sleep(1)
        keep(XCUIScreen.main.screenshot().image, "test-idle")
        app.buttons["testIdle"].firstMatch.tapHere(in: app)
        XCTAssertTrue(app.buttons["queueButton"].waitForExistence(timeout: 5)); sleep(1)
        XCTAssertFalse(app.descendants(matching: .any)["canvasIdle"].firstMatch.exists, "the buttons didn't come back")
        keep(XCUIScreen.main.screenshot().image, "test-playing")
        app.buttons["testBack"].firstMatch.tapHere(in: app)
        XCTAssertTrue(app.buttons["testTheme"].waitForExistence(timeout: 8), "didn't go back to the editor")
        sleep(1)
        XCTAssertTrue(app.buttons["testTheme"].isHittable, "something stayed over the editor")
        app.buttons["BackButton"].firstMatch.tap()
        XCTAssertTrue(app.buttons["newTheme"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.text("My theme").firstMatch.exists, "a test saved the theme")
    }

    /// The button beside the screen switch shows the theme at full size; a
    /// tap goes back to the editor.
    func testFullSizeOpensAndCloses() {
        launch("midnight")
        openEditor()
        app.buttons["editorFullSize"].tap()
        let full = app.descendants(matching: .any)["fullPreview"].firstMatch
        XCTAssertTrue(full.waitForExistence(timeout: 5), "full size didn't open")
        sleep(3)
        keep(XCUIScreen.main.screenshot().image, "full-size")
        full.tap()
        XCTAssertTrue(app.buttons["editorFullSize"].waitForExistence(timeout: 5), "a tap didn't go back")
    }
}
