import XCTest
@testable import Spotifast

/// The simple maker's named choices: each one shows as picked once it is, and
/// no two are the same, whatever theme they're put on.
final class ThemeMakerTests: XCTestCase {
    private var starts: [ThemeSpec] {
        StarterLook.all.map { $0.spec(id: "own-t", name: "T") } + Theme.everything.map { ThemeSpec(from: $0, id: "own-t", name: "T") }
    }

    func testEveryChoiceShowsAndIsTheOnlyOne() throws {
        for start in starts {
            for tool in [EditorTool.cover, .title, .seek, .buttons] {
                let options = MakerOption.of(tool, disc: start.layout == PlayerLayout.disc.rawValue)
                XCTAssertGreaterThan(options.count, 4)
                for option in options {
                    let look = try XCTUnwrap(option.on(start).theme())
                    XCTAssertEqual(options.filter { $0.shows(look) }.map(\.id), [option.id], "\(option.id) on \(start.layout ?? "")")
                    // Picked again, nothing moves.
                    XCTAssertEqual(option.on(option.on(start)), option.on(start), option.id)
                }
            }
        }
    }

    func testAChoiceLeavesTheRestAlone() throws {
        for start in starts {
            let was = try XCTUnwrap(start.theme())
            for tool in [EditorTool.title, .buttons] {
                for option in MakerOption.of(tool, disc: false) {
                    let look = try XCTUnwrap(option.on(start).theme())
                    XCTAssertEqual(EditorTool.cover.mark(look), EditorTool.cover.mark(was), option.id)
                    XCTAssertEqual(EditorTool.seek.mark(look), EditorTool.seek.mark(was), option.id)
                    XCTAssertEqual(look.background.hex, was.background.hex, option.id)
                }
            }
        }
    }

    /// A photo stands where the cover would, so it isn't asked for.
    func testAPhotoSkipsTheCover() {
        XCTAssertFalse(EditorTool.easy(photo: true).contains(.cover))
        XCTAssertTrue(EditorTool.easy(photo: false).contains(.cover))
    }
}
