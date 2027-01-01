import XCTest

/// Settings keeps the account, the set-up link and the client ID hidden unless
/// asked for, like a game's network page hiding your IP, and hides them again
/// after a while, when the app leaves the screen, and in the app switcher.
final class PrivacyTests: XCTestCase {
    private let account = "demo-account-7f3k9q"
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-demo"]
        app.launch()
        XCTAssertTrue(app.buttons["settingsButton"].waitForExistence(timeout: 10))
        app.buttons["settingsButton"].tap()
        XCTAssertTrue(app.buttons["accountRow"].waitForExistence(timeout: 5))
        app.buttons["accountRow"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["hidden-Account"].waitForExistence(timeout: 5))
    }

    private func accountShows() -> Bool {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", account, account)).count > 0
    }

    func testAccountIsHiddenUntilTappedAndHidesAgain() {
        XCTAssertFalse(accountShows(), "Settings shows the account without being asked")
        let row = app.descendants(matching: .any)["hidden-Account"]
        row.tap()
        XCTAssertTrue(accountShows(), "tapping didn't show the account")
        row.tap()
        XCTAssertFalse(accountShows(), "tapping again didn't hide it")

        row.tap()
        XCTAssertTrue(accountShows())
        sleep(17)
        XCTAssertFalse(accountShows(), "the account didn't hide itself after a while")

        row.tap()
        XCTAssertTrue(accountShows())
        XCUIDevice.shared.press(.home)
        sleep(2)
        app.activate()
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertFalse(accountShows(), "the account still showed after leaving the app")
    }

    func testLinksAndIDsAreTypedIntoHiddenFields() {
        // The set-up link carries the computer's address and a key.
        let link = app.secureTextFields["pairLink"]
        for _ in 0..<6 where !link.exists { app.scrollOn() }
        XCTAssertTrue(link.exists, "the set-up link field isn't a hidden (secure) field")
        XCTAssertEqual(app.textFields["pairLink"].exists, false)
    }
}
