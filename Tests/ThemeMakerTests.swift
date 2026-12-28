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

    /// With a photo, the cover's step is about the photo's shape.
    func testAPhotoHasAShape() {
        XCTAssertEqual(MakerOption.of(.cover, disc: false, photo: true).map(\.id), PhotoForm.allCases.map { "shape-\($0.rawValue)" })
        XCTAssertNotEqual(EditorTool.cover.question(photo: true), EditorTool.cover.question(photo: false))
    }

    /// A sticker set leaves your lettering as it is, unless it brings a title of its own.
    func testStickersLeaveTheTitleAlone() throws {
        for start in starts {
            for set in LayerSet.all where !set.layers.contains(where: { $0.kind == .title }) {
                var new = start
                new.layers = set.layers
                set.dress(&new)
                XCTAssertEqual([new.titleFace, new.titleSize], [start.titleFace, start.titleSize], set.name)
                XCTAssertEqual(new.titleWraps, start.titleWraps, set.name)
            }
        }
    }

    /// A straight cover doesn't leave a leaning title behind.
    func testATiltedPairStraightensTogether() throws {
        let gig = try XCTUnwrap(StarterLook.all.first { $0.id == "gig" }).spec(id: "own-t", name: "T")
        XCTAssertNotNil(gig.titleTurn)
        let record = try XCTUnwrap(MakerOption.of(.cover, disc: false).first { $0.id == "cover-vinyl" }).on(gig)
        XCTAssertNil(record.titleTurn)
    }
}
