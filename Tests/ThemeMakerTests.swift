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

    /// Bent and straight again, a theme is as it was.
    func testBendingComesBack() throws {
        for start in starts where start.layers?.contains(where: { $0.kind == .title }) != true {
            let bent = start.bending(.arch, from: start)
            XCTAssertEqual(bent.titleBend, .arch, start.layout ?? "")
            // A cover you had is still there, under it.
            XCTAssertEqual(bent.noCover == true, start.noCover == true, start.layout ?? "")
            // A record stays a record, and a full-screen cover stays one.
            XCTAssertEqual(bent.layout ?? PlayerLayout.classic.rawValue, start.layout ?? PlayerLayout.classic.rawValue)
            if start.noCover != true, start.layout != PlayerLayout.fullArt.rawValue { XCTAssertEqual(try XCTUnwrap(bent.theme()).coverPlace, ThemeSpec.underTitle, start.layout ?? "") }
            XCTAssertEqual(try XCTUnwrap(bent.theme()).layers.filter { $0.kind == .title }.count, 1)
            let back = try XCTUnwrap(bent.bending(.wave, from: start).bending(.straight, from: start).theme()), was = try XCTUnwrap(start.theme())
            XCTAssertEqual(back.layers, was.layers)
            XCTAssertEqual(back.noTitle, was.noTitle)
            XCTAssertEqual(EditorTool.cover.mark(back), EditorTool.cover.mark(was))
            XCTAssertEqual(EditorTool.seek.mark(back), EditorTool.seek.mark(was))
        }
    }

    /// 3D letters are one of the shapes: marked alone, and gone with Straight.
    func testRaisedLettersComeAndGo() throws {
        for start in starts where start.layers?.contains(where: { $0.kind == .title }) != true {
            let raised = start.bending(.straight, raised: true, from: start)
            XCTAssertTrue(raised.titleRaised, start.layout ?? "")
            XCTAssertEqual(raised.noCover == true, start.noCover == true, start.layout ?? "")
            let bent = raised.bending(.arch, from: start)
            XCTAssertFalse(bent.titleRaised)
            XCTAssertEqual(bent.titleBend, .arch)
            XCTAssertEqual(bent, start.bending(.arch, from: start))
            XCTAssertTrue(bent.bending(.straight, raised: true, from: start).titleRaised)
            let back = try XCTUnwrap(raised.bending(.straight, from: start).theme()), was = try XCTUnwrap(start.theme())
            XCTAssertEqual(back.layers, was.layers)
            XCTAssertEqual(EditorTool.cover.mark(back), EditorTool.cover.mark(was))
        }
    }

    /// A title you bent stays with every set that has none of its own, and without stickers.
    func testABentTitleKeepsItsPlace() throws {
        let plain = ThemeSpec(from: Theme.everything[0], id: "own-t", name: "T"), bent = plain.bending(.arch, from: plain)
        var bare = bent
        bare.takeOffStickers()
        XCTAssertEqual(bare, bent)
        for set in LayerSet.all {
            let new = set.on(bare, from: bent), look = try XCTUnwrap(new.theme())
            XCTAssertEqual(look.layers.filter { $0.kind == .title }.count, 1, set.id)
            XCTAssertEqual(new.titleBend == .arch, !set.titled || set.id == "soul", set.id)
            XCTAssertEqual(LayerSet.all.filter { $0.isOn(new) }.map(\.id), [set.id])
            var off = new
            off.takeOffStickers()
            XCTAssertEqual(off.titleBend == .arch, !set.titled, set.id)
            if set.titled { XCTAssertFalse(off.noCover == true, set.id) }
        }
    }

    /// Your own words: put on, changed where they are, kept with another set, never empty or too many.
    func testYourOwnWords() throws {
        let plain = ThemeSpec(from: Theme.everything[0], id: "own-t", name: "T")
        XCTAssertNil(plain.saying("  \n", at: nil))
        var (spec, at) = try XCTUnwrap(plain.saying("  Road trip ", at: nil))
        XCTAssertEqual(spec.layers?[at].words, "Road trip")
        spec.layer(at) { $0.x = 0.3; $0.y = 0.6 }
        let changed = try XCTUnwrap(spec.saying(String(repeating: "a", count: 90), at: at))
        XCTAssertEqual(changed.1, at)
        XCTAssertEqual(changed.0.layers?[at].words?.count, ThemeLayer.longest)
        XCTAssertEqual(changed.0.layers?[at].x, 0.3)
        XCTAssertNil(spec.saying("Hi", at: 7))
        for set in LayerSet.all {
            let dressed = set.on(plain, from: spec)
            XCTAssertEqual(dressed.layers?.filter { $0.words == "Road trip" }.count, 1, set.name)
            XCTAssertTrue(set.isOn(dressed), set.name)
        }
        while let more = spec.saying("One more", at: nil) { spec = more.0 }
        XCTAssertEqual(spec.layers?.count, ThemeLayer.most)
    }

    /// Another cover takes the bent title away, not the stickers.
    func testAnotherCoverKeepsTheStickers() throws {
        var spec = ThemeSpec(from: Theme.everything[0], id: "own-t", name: "T")
        PhotoExtra.moon.put(true, &spec)
        let bent = spec.bending(.arch, from: spec)
        for item in MakerOption.of(.cover, disc: false) where item.id != "cover-none" {
            let new = item.on(bent)
            XCTAssertEqual(new.titleBend, .straight, item.id)
            XCTAssertTrue(PhotoExtra.moon.isOn(new), item.id)
        }
    }

    /// One set is marked at a time, also after its stickers were dragged and made smaller.
    func testTheSetYouWearIsMarked() {
        let plain = ThemeSpec(from: Theme.everything[0], id: "own-t", name: "T")
        for set in LayerSet.all {
            var spec = set.on(plain, from: plain)
            for at in (spec.layers ?? []).indices { spec.layer(at) { $0.x = 0.4; $0.size *= 0.8; $0.turn += 15 } }
            XCTAssertEqual(LayerSet.all.filter { $0.isOn(spec) }.map(\.id), [set.id])
        }
    }

    /// Another set of stickers keeps the ones you added yourself, where you put them.
    func testAnotherSetKeepsYourOwnStickers() throws {
        let plain = ThemeSpec(from: Theme.everything[0], id: "own-t", name: "T")
        let sets = LayerSet.all
        let first = try XCTUnwrap(sets.first { $0.id == "sunrise" })
        var spec = first.on(plain, from: plain)
        PhotoExtra.moon.put(true, &spec)
        let moon = try XCTUnwrap(spec.layers?.firstIndex { $0.kind == .moon })
        spec.layer(moon) { $0.x = 0.3 }
        XCTAssertEqual(first.on(plain, from: spec), spec, "Sunrise lost its mark")
        for set in sets {
            let new = set.on(plain, from: spec)
            XCTAssertTrue(set.isOn(new), set.id)
            XCTAssertTrue(PhotoExtra.moon.isOn(new), set.id)
            XCTAssertTrue(new.layers?.contains { $0.kind == .moon && $0.x == 0.3 } == true, set.id)
            // And the last set is gone.
            if set.id != "sunrise" { XCTAssertFalse(first.isOn(new), set.id) }
        }
    }

    /// The name of the song wears the colour, only where it can be read.
    func testAColouredTitleIsForDarkPlayers() throws {
        var spec = ThemeSpec(from: Theme.everything[0], id: "own-t", name: "T")
        spec.titleColoured = true
        for palette in Palette.all {
            palette.paint(&spec); spec.lightPlayer = !palette.dark
            XCTAssertEqual(try XCTUnwrap(spec.theme()).colouredTitle, palette.dark, palette.name)
        }
        spec.layout = PlayerLayout.fullArt.rawValue
        XCTAssertFalse(try XCTUnwrap(spec.theme()).colouredTitle, "over the cover it stays white")
    }

    func testCoverAndLettersGrowAndShrink() {
        var spec = ThemeSpec(from: Theme.everything[0], id: "own-t", name: "T")
        spec.layout = PlayerLayout.classic.rawValue; spec.noCover = false
        for _ in 0..<20 { spec.sizeCover(by: 1 / 1.15) }
        XCTAssertEqual(spec.coverScale ?? 0, CoverPlace.scales.lowerBound, accuracy: 0.001)
        for _ in 0..<40 { spec.sizeCover(by: 1.15) }
        XCTAssertEqual(spec.coverScale ?? 0, CoverPlace.scales.upperBound, accuracy: 0.001)
        for _ in 0..<5 { spec.sizeTitle(up: true) }
        XCTAssertEqual(spec.titleSize, TitleSize.huge.rawValue)
        for _ in 0..<5 { spec.sizeTitle(up: false) }
        XCTAssertEqual(spec.titleSize, TitleSize.regular.rawValue)
    }

    func testStickersOnEveryPage() {
        var spec = ThemeSpec(from: Theme.everything[0], id: "own-t", name: "T")
        XCTAssertFalse(spec.stickersEverywhere)
        spec.layers = StarterLook.sleeve
        spec.stickersEverywhere = true
        XCTAssertTrue(spec.stickersEverywhere)
        XCTAssertTrue(spec.layers?.filter { ThemeLayer.sung.contains($0.kind) }.allSatisfy { $0.pages != true } == true)
        spec.stickersEverywhere = false
        XCTAssertEqual(spec.layers, StarterLook.sleeve)
    }

    /// The sun stands round the cover, not under the title; bare paper needs no edge round its words.
    func testWordsStayReadable() throws {
        let sun = try XCTUnwrap(LayerSet.all.first { $0.id == "sunrise" }?.layers.last)
        for screen in [CGSize(width: 375, height: 667), CGSize(width: 393, height: 852), CGSize(width: 440, height: 956)] {
            let box = sun.frame(in: screen)
            XCTAssertLessThan(box.maxY, screen.height * 0.37)
            XCTAssertFalse(ReadableOverStickers.needed(StarterLook.concrete, from: 0.47, to: 0.56, in: screen))
            XCTAssertTrue(ReadableOverStickers.needed([ThemeLayer(shape: "circle", x: 0.5, y: 0.5, size: 0.7)], from: 0.37, to: 0.56, in: screen))
        }
    }

    /// Over a photo the sun goes to a corner: in the middle it hid the face.
    func testTheSunLeavesAPhotoAlone() throws {
        let sunrise = try XCTUnwrap(LayerSet.all.first { $0.id == "sunrise" })
        var spec = ThemeSpec(from: Theme.everything[0], id: "own-t", name: "T")
        spec.picture = "own-photo"; spec.noCover = true; spec.layers = sunrise.layers
        sunrise.dress(&spec)
        let screen = CGSize(width: 375, height: 667), sun = try XCTUnwrap(spec.layers?.last).frame(in: screen)
        XCTAssertFalse(sun.contains(CGPoint(x: screen.width / 2, y: screen.height * 0.26)))
        XCTAssertGreaterThan(sun.minX, screen.width * 0.6)
    }

    /// Home shows the photo or stickers on top when asked, never the song's own name.
    func testThePictureOnHome() throws {
        var spec = ThemeSpec(from: Theme.everything[0], id: "own-t", name: "T")
        spec.homeArt = true
        XCTAssertFalse(HomeTop.on(try XCTUnwrap(spec.theme())), "nothing to show")
        spec.layers = [ThemeLayer.fresh(.title)]
        XCTAssertFalse(HomeTop.on(try XCTUnwrap(spec.theme())))
        spec.layers = StarterLook.sleeve
        let look = try XCTUnwrap(spec.theme())
        XCTAssertTrue(HomeTop.on(look))
        XCTAssertTrue(ThemeSpec(from: look, id: "own-t", name: "T").homeArt == true)
        spec.homeArt = nil
        XCTAssertFalse(HomeTop.on(try XCTUnwrap(spec.theme())))
        XCTAssertFalse(Theme.everything.contains(where: HomeTop.on), "a ready theme changed")
        for x in [0, 0.2, 0.5, 0.9, 1] { XCTAssertGreaterThanOrEqual(HomeTop.beside(ThemeLayer(shape: "ring", x: x)).x, 0.65) }
        for screen in [CGSize(width: 375, height: 667), CGSize(width: 440, height: 956), CGSize(width: 1024, height: 1366)] {
            XCTAssertLessThan(HomeTop.height(photo: true, in: screen), screen.height * 0.37)
        }
    }

    /// Three lines of title don't shrink a cover that was small already.
    func testALongTitleLeavesTheCover() {
        let small = CoverPlace(scale: 0.46, x: 0.5, y: 0)
        let roomy = small.frame(in: CGSize(width: 375, height: 270)), low = small.frame(in: CGSize(width: 375, height: 170))
        XCTAssertEqual(roomy.width, low.width, accuracy: 1)
        XCTAssertLessThanOrEqual(CoverPlace(scale: 0.9, x: 0.5, y: 0.5).frame(in: CGSize(width: 375, height: 170)).maxY, 170.5)
    }
}
