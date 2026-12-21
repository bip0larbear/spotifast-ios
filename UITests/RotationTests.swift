import XCTest

/// The screen changing size mid-song: turning an iPad, and (as a stand-in until
/// there's a simulator for it) folding or unfolding a foldable iPhone. Nothing
/// may reload, stop playing, cut off or leave the page. On iPhone, which stays
/// upright, it checks turning the phone changes nothing.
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
        let shot = XCTAttachment(screenshot: app.screenshot())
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
        app.text(miniTitle).firstMatch.tap()
        XCTAssertTrue(app.buttons["closeNowPlaying"].waitForExistence(timeout: 5))
        sleep(1)
        let play = app.buttons["playPause"]
        let before = play.exists ? play.label : ""
        for turn in turns {
            XCUIDevice.shared.orientation = turn
            sleep(1)
            XCTAssertEqual(app.state, .runningForeground, "the app closed on turning")
            XCTAssertTrue(app.buttons["closeNowPlaying"].exists, "Now Playing closed on turning to \(turn.rawValue)")
            if play.exists { XCTAssertEqual(play.label, before, "play/pause changed on turning to \(turn.rawValue)") }
            nothingCutOff("Now Playing, turned \(turn.rawValue)")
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
        }
    }
}
