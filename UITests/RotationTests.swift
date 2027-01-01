import XCTest

/// The screen changing size mid-song: turning an iPad, and (as a stand-in until
/// there's a simulator for it) folding or unfolding a foldable iPhone. Nothing
/// may reload, stop playing, cut off or leave the page. On iPhone, which stays
/// upright but for Now Playing (`SidewaysTests`), turning it changes nothing else.
final class RotationTests: XCTestCase {
    private var app: XCUIApplication!
    private let miniTitle = "Queue song 1 with a fairly long title"

    override func setUp() {
        executionTimeAllowance = 300
        continueAfterFailure = true
        app = XCUIApplication()
        app.launchArguments = ["-demo"]
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
    }

    private func launch() {
        XCUIDevice.shared.orientation = .portrait
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["tab-Home"].waitForExistence(timeout: 10))
    }

    private func picture(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot()) // the app's own picture is cut off sideways
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Every button's frame inside the window: nothing pushed off the edge.
    private func nothingCutOff(_ what: String) {
        let window = app.windows.firstMatch.frame
        for id in ["closeNowPlaying", "playPause", "queueButton", "speedButton"] {
            let b = app.buttons[id]
            guard b.exists else { continue }
            let f = b.frame
            XCTAssertTrue(window.insetBy(dx: -1, dy: -1).contains(f), "\(what): \(id) is cut off (\(f) in \(window))")
        }
    }

    private let turns: [UIDeviceOrientation] = [.landscapeLeft, .portrait, .landscapeRight, .portraitUpsideDown, .portrait]

    func testTurningWhileNowPlayingKeepsPlaying() {
        launch()
        app.text(miniTitle).firstMatch.tapMini(in: app)
        XCTAssertTrue(app.buttons["closeNowPlaying"].waitForExistence(timeout: 5))
        sleep(1)
        let play = app.buttons["playPause"]
        // Asked for, not "if it's there": without the name nothing below was looked at.
        XCTAssertTrue(play.waitForExistence(timeout: 5), "no play button")
        let before = play.label
        for turn in turns {
            XCUIDevice.shared.orientation = turn
            sleep(1)
            XCTAssertEqual(app.state, .runningForeground, "the app closed on turning")
            XCTAssertTrue(app.buttons["closeNowPlaying"].exists, "Now Playing closed on turning to \(turn.rawValue)")
            XCTAssertTrue(play.exists, "no play button once turned to \(turn.rawValue)")
            if play.exists { XCTAssertEqual(play.label, before, "play/pause changed on turning to \(turn.rawValue)") }
            nothingCutOff("Now Playing, turned \(turn.rawValue)")
            let window = app.windows.firstMatch.frame
            if window.width > window.height, window.width >= 600, play.exists {
                XCTAssertGreaterThan(play.frame.midX, window.width * 0.5, "wide: the controls should sit beside the cover")
            }
            picture("rotate-nowplaying-\(turn.rawValue)")
        }
    }

    func testTurningOnEveryTabKeepsThePage() {
        launch()
        for tab in ["tab-Home", "tab-Search", "tab-Library"] {
            app.buttons[tab].tap()
            sleep(1)
            for turn in turns {
                XCUIDevice.shared.orientation = turn
                usleep(700_000)
                XCTAssertEqual(app.state, .runningForeground, "the app closed on turning")
                XCTAssertTrue(app.buttons[tab].exists, "\(tab): the tab bar went away on turning")
                XCTAssertTrue(app.text(miniTitle).exists, "\(tab): the mini player went away on turning")
            }
            XCUIDevice.shared.orientation = .landscapeLeft
            sleep(1)
            picture("rotate-\(tab)-landscape")
            XCUIDevice.shared.orientation = .portrait
            // The tabs move while it turns back: a tap meanwhile finds nothing.
            sleep(2)
        }
    }

    /// Grids use the width: exactly two columns on every iPhone, more on an
    /// iPad or unfolded phone, and more again when an iPad turns sideways.
    func testGridsFitTheWidth() {
        launch()
        app.buttons["settingsButton"].tap()
        // The very first tap after a slow start can be lost.
        if !app.buttons["themesRow"].waitForExistence(timeout: 8) { app.buttons["settingsButton"].tap() }
        XCTAssertTrue(app.buttons["themesRow"].waitForExistence(timeout: 8), "Settings didn't open")
        app.buttons["themesRow"].tap()
        sleep(1)
        func columns() -> Int {
            let tiles = app.buttonFrames(startingWith: "theme-")
            // Side by side in one row: iOS 26 lists rows below the edge a little larger than they are.
            return Dictionary(grouping: tiles) { Int($0.minY.rounded()) }.values.map(\.count).max() ?? 0
        }
        let upright = columns()
        print("Grid columns upright: \(upright)")
        if UIDevice.current.userInterfaceIdiom == .phone {
            XCTAssertEqual(upright, 2, "iPhone should show two theme columns")
        } else {
            XCTAssertGreaterThanOrEqual(upright, 3, "a wide screen should show more than two columns")
            XCUIDevice.shared.orientation = .landscapeLeft
            sleep(1)
            let sideways = columns()
            print("Grid columns sideways: \(sideways)")
            // Themes opens in Settings, a sheet that keeps one width on iPad:
            // turning must never lose columns.
            XCTAssertGreaterThanOrEqual(sideways, upright, "turning sideways lost columns")
            picture("grid-themes-landscape")
        }
    }
}
