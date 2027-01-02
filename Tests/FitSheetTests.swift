import XCTest
import SwiftUI
@testable import Spotifast

final class FitSheetTests: XCTestCase {
    /// As tall as what's in it; never a sliver, and the usual heights when it's long or not measured yet.
    func testASheetIsAsTallAsWhatIsInIt() {
        let usual: Set<PresentationDetent> = [.medium, .large]
        XCTAssertEqual(FitSheet.heights(430, page: 852, usual: usual), [.height(430)])
        XCTAssertEqual(FitSheet.heights(60, page: 852, usual: usual), [.height(180)])
        XCTAssertEqual(FitSheet.heights(900, page: 852, usual: usual), usual)
        XCTAssertEqual(FitSheet.heights(nil, page: 852, usual: usual), usual)
        XCTAssertEqual(FitSheet.heights(430, page: 393, usual: usual), usual, "on its side there isn't that much room")
    }
}
