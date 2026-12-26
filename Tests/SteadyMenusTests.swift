import XCTest
@testable import Spotifast

final class SteadyMenusTests: XCTestCase {
    /// An open menu is left alone only while a tap is under way.
    func testOnlyATapHoldsAMenuStill() {
        XCTAssertTrue(SteadyMenus.tapping(fingerDown: true, for: 0.01))
        XCTAssertTrue(SteadyMenus.tapping(fingerDown: true, for: 0.3))
        XCTAssertFalse(SteadyMenus.tapping(fingerDown: false, for: 0.01), "the finger has lifted")
        XCTAssertFalse(SteadyMenus.tapping(fingerDown: true, for: 2), "a finger resting since it opened the menu")
        XCTAssertFalse(SteadyMenus.tapping(fingerDown: true, for: -1), "the clock was set back")
    }
}
