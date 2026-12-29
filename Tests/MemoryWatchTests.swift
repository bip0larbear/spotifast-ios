import XCTest
@testable import Spotifast

final class MemoryWatchTests: XCTestCase {
    /// A line for each big step up; ordinary songs say nothing.
    func testOnlyABigClimbIsTold() {
        XCTAssertFalse(MemoryWatch.tells(240, told: 120))
        XCTAssertTrue(MemoryWatch.tells(400, told: 120))
        XCTAssertFalse(MemoryWatch.tells(600, told: 400))
        XCTAssertTrue(MemoryWatch.tells(700, told: 400))
    }

    func testTheSplitNamesEveryPart() {
        let split = ResourceUse.split()
        for part in ["graphics", "video", "voice model", "network", "own", "packed"] { XCTAssertTrue(split.contains(part), split) }
    }
}
