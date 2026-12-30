import SwiftUI
import XCTest
@testable import Spotifast

final class SidePlacesTests: XCTestCase {
    private let phones: [(String, CGSize, EdgeInsets)] = [
        ("SE", CGSize(width: 667, height: 375), EdgeInsets()),
        ("mini", CGSize(width: 712, height: 354), EdgeInsets(top: 0, leading: 50, bottom: 21, trailing: 50)),
        ("usual", CGSize(width: 734, height: 372), EdgeInsets(top: 0, leading: 59, bottom: 21, trailing: 59)),
        ("largest", CGSize(width: 832, height: 399), EdgeInsets(top: 20, leading: 62, bottom: 21, trailing: 62)),
    ]

    func testWhatCountsAsOnItsSide() {
        for (name, size, _) in phones { XCTAssertTrue(SidePlaces.fits(size), name); XCTAssertFalse(SidePlaces.fits(CGSize(width: size.height, height: size.width)), name) }
        XCTAssertFalse(SidePlaces.fits(CGSize(width: 1180, height: 800)), "an iPad")
        XCTAssertFalse(SidePlaces.fits(CGSize(width: 760, height: 560)), "an unfolded phone")
        XCTAssertFalse(SidePlaces.fits(CGSize(width: 393, height: 380)), "a sheet halfway up")
    }

    func testEverythingHasItsRoom() {
        for (name, size, insets) in phones {
            let at = SidePlaces(size: size, insets: insets)
            XCTAssertTrue((0.3...0.42).contains(at.cover / size.width), "\(name): cover \(at.cover)")
            XCTAssertGreaterThan(at.columnWidth, 320, name)
            XCTAssertLessThanOrEqual(at.columnX + at.columnWidth, size.width, name)
            XCTAssertLessThan(at.video.height, at.full, name)
            // Title 48, buttons 44; between them the bar, play and the volume.
            XCTAssertGreaterThan(at.foot - at.top(open: false, remote: false) - 92, 54 + 48 + 30, name)
            XCTAssertGreaterThan(at.foot - at.top(open: false, remote: true) - 92, 54 + 48 + 76, name)
            XCTAssertGreaterThan(at.openFoot - at.top(open: true, remote: false) - 92, 195, "\(name): no room for a list")
            XCTAssertLessThanOrEqual(at.foot, size.height - 14, name)
        }
    }

    @MainActor func testOnlyTheOpenPlayerTurns() {
        XCTAssertEqual(Turning.mask(open: false, pad: false), .portrait)
        XCTAssertEqual(Turning.mask(open: true, pad: false), .allButUpsideDown)
        XCTAssertEqual(Turning.mask(open: false, pad: true), .all)
    }
}
