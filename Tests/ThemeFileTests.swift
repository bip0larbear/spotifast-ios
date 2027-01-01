import SwiftUI
import XCTest
@testable import Spotifast

/// Shared themes are plain text read by ThemeFile: only known keys, checked
/// values, a size cap, and nothing fetched. Bad, huge and hostile input must
/// be refused or trimmed without crashing.
final class ThemeFileTests: XCTestCase {
    func testLayersAreSharedAndCheckedOnTheWayIn() throws {
        var spec = ThemeSpec(from: .midnight, id: "t", name: "Layers")
        spec.layers = LayerSet.all[0].layers + [ThemeLayer(shape: "words", turn: -12, colour: "#FF0000", front: true, words: "Loud", face: "poster", edge: true), ThemeLayer(shape: "square", tall: 0.25)]
        let text = ThemeFile.text(for: spec)
        let back = try ThemeFile.read(text).get()
        XCTAssertEqual(back.ignored, [])
        XCTAssertEqual(back.spec.layers, spec.layers)
        XCTAssertEqual(back.spec.theme()?.layers.count, 4)
        // Full, it still fits in what the app agrees to read.
        spec.layers = Array(repeating: ThemeLayer(shape: "words", x: 0.123, y: 0.456, turn: -123.456, colour: "#FF0000", strength: 0.789, front: true, pages: true,
                                                  words: String(repeating: "W", count: 24)), count: ThemeLayer.most)
        spec.twoLooks = true
        XCTAssertLessThan(ThemeFile.text(for: spec).utf8.count, ThemeFile.maxBytes)
        // Only the app's shapes and colours, within reason.
        let bad = try ThemeFile.read(text.replacingOccurrences(of: "\"rays\"", with: "\"http\"").replacingOccurrences(of: "\"size\" : 1,", with: "\"size\" : 900,")).get()
        XCTAssertEqual(bad.spec.layers?.count, 3)
        XCTAssertFalse(bad.ignored.isEmpty)
        XCTAssertLessThanOrEqual(bad.spec.layers?.map(\.size).max() ?? 9, 1.6)
    }

    /// Every option a finished look names exists: a misspelt one would be
    /// dropped without a word.
    func testFinishedLooksAreMadeOfRealOptions() throws {
        for look in StarterLook.all {
            XCTAssertTrue(Palette.all.contains { $0.name == look.palette }, look.palette)
            let spec = look.spec(id: "x", name: "x"), theme = try XCTUnwrap(spec.theme(), look.name)
            let back = ThemeSpec(from: theme, id: "x", name: "x")
            XCTAssertEqual(back.titleFace, spec.titleFace, look.name)
            XCTAssertEqual(back.layout, spec.layout, look.name)
            XCTAssertEqual(back.seekBar, spec.seekBar, look.name)
            XCTAssertEqual(back.playButton, spec.playButton, look.name)
            XCTAssertEqual(back.home, spec.home, look.name)
            XCTAssertEqual(back.header, spec.header, look.name)
            XCTAssertEqual(back.layers ?? [], spec.layers ?? [], look.name)
            var hidden = spec; hidden.dropHidden()
            XCTAssertEqual(hidden, spec, "\(look.name) sets something its layout can't show")
        }
    }

    /// A cover wider than its space still follows the finger, and no ready
    /// theme is turned or printed.
    func testACoverPastTheEdgesFollowsTheFinger() {
        let room = CGSize(width: 320, height: 460), big = CoverPlace(scale: 1.25, x: 0.5, y: 0.5)
        let moved = big.moved(by: CGSize(width: 12, height: -8), in: room)
        XCTAssertEqual(moved.frame(in: room).minX - big.frame(in: room).minX, 12, accuracy: 0.01)
        XCTAssertEqual(moved.frame(in: room).minY - big.frame(in: room).minY, -8, accuracy: 0.01)
        // In a low space it grows down, not up over the top bar.
        XCTAssertEqual(big.frame(in: CGSize(width: 320, height: 280)).minY, 0)
        for look in Theme.builtIn { XCTAssertTrue(look.coverInk == .natural && look.coverTurn == 0 && look.titleTurn == 0, look.name) }
    }

    /// The dashed box round a layer stays in the picture, however big it is.
    func testALayersOutlineStaysInThePicture() {
        let screen = CGSize(width: 375, height: 667), inside = CGRect(origin: .zero, size: screen)
        for set in LayerSet.all { for layer in set.layers {
            XCTAssertTrue(inside.contains(layer.outline(in: screen)), "\(set.name): \(layer.shape)")
        } }
        for shape in LayerShape.allCases {
            let new = ThemeLayer.fresh(shape)
            XCTAssertEqual(new, new.tidy(), shape.name)
            XCTAssertTrue(inside.contains(new.outline(in: screen)), shape.name)
            // A title under the cover starts lower than this.
            if new.front == true, shape != .frame, !ThemeLayer.sung.contains(shape) { XCTAssertLessThan(new.outline(in: screen).maxY, screen.height * 0.4, "\(shape.name) lands on the title") }
        }
    }

    func testAFingerFindsTheUppermostLayer() {
        let screen = CGSize(width: 400, height: 800)
        let layers = [ThemeLayer(shape: "square", x: 0.5, y: 0.5, size: 0.5), ThemeLayer(shape: "stripe", x: 0.5, y: 0.5, size: 1, turn: 90), ThemeLayer(shape: "frame")]
        XCTAssertEqual(ThemeLayer.at(CGPoint(x: 200, y: 400), in: layers, screen: screen), 1)
        XCTAssertEqual(ThemeLayer.at(CGPoint(x: 200, y: 580), in: layers, screen: screen), 1, "a turned stripe is touched where it's seen")
        XCTAssertEqual(ThemeLayer.at(CGPoint(x: 120, y: 400), in: layers, screen: screen), 0)
        XCTAssertNil(ThemeLayer.at(CGPoint(x: 20, y: 20), in: layers, screen: screen), "the border can't be dragged")
    }

    private let good = """
    {"spotifastTheme": 1, "name": "Sunset", "background": "#101014", "tile": "#1E1E26",
     "text": "#FFFFFF", "dim": "#9A9AA8", "accent": "#FF7A3D", "dark": true, "radius": 12,
     "font": "rounded", "seekBar": "wave", "layout": "disc", "playButton": "bigRound", "glass": false}
    """

    private func spec(_ text: String) -> ThemeSpec? {
        if case .success(let r) = ThemeFile.read(text, id: "own-test") { return r.spec }
        return nil
    }
    private func problem(_ text: String) -> ThemeFile.Problem? {
        if case .failure(let p) = ThemeFile.read(text, id: "own-test") { return p }
        return nil
    }

    func testAGoodThemeReadsBack() {
        let s = try! XCTUnwrap(spec(good))
        XCTAssertEqual(s.name, "Sunset")
        XCTAssertEqual(s.accent, "#FF7A3D")
        XCTAssertEqual(s.layout, "disc")
        XCTAssertNotNil(s.theme())
    }

    /// Every option a theme can have comes through sharing, for every built-in look.
    /// Your own picture is on this phone only: sharing never says it's there, and a theme can't name one.
    func testYourPictureIsNeverShared() throws {
        var spec = ThemeSpec(from: .midnight, id: "a", name: "Mine")
        spec.picture = "secret-name"; spec.pictureFade = 0.5; spec.pictureX = 0.2; spec.pictureZoom = 2
        XCTAssertEqual(spec.theme()?.picture, "secret-name")
        let text = ThemeFile.text(for: spec)
        XCTAssertFalse(text.contains("secret-name") || text.contains("picture"))
        let sneaky = text.replacingOccurrences(of: "\"name\"", with: "\"picture\" : \"../x\",\n  \"name\"")
        let back = try ThemeFile.read(sneaky).get()
        XCTAssertNil(back.spec.picture)
    }

    /// A photo in the cover's stead was painted over by the cover's own colours:
    /// Now Playing had neither, only stickers on brown.
    func testAPhotoThatLeadsIsNeverPaintedOver() throws {
        var spec = ThemeSpec(from: .midnight, id: "a", name: "Mine")
        spec.picture = "x"; spec.pictureLit = true; spec.noCover = true
        // As saved by a build that let both be on.
        spec.calmPlayer = true; spec.artBlur = true
        let look = try XCTUnwrap(spec.theme())
        XCTAssertFalse(look.calmPlayer || look.artBlur, "the cover's colours lie over the photo")
        // Switched on later, in the editor.
        var later = spec
        later.calmPlayer = false; later.artBlur = false
        let before = later
        later.calmPlayer = true
        later.settle(from: before)
        XCTAssertNotEqual(later.calmPlayer, true)
        // Beside the cover, a picture for the pages leaves the player as chosen.
        spec.pictureLit = nil; spec.noCover = false
        XCTAssertEqual(spec.theme()?.calmPlayer, true)
        // Shared, or with the photo gone, the cover is back.
        spec.noCover = true
        XCTAssertNotEqual(try ThemeFile.read(ThemeFile.text(for: spec)).get().spec.noCover, true, "shared, there's nothing to see")
        let had = spec
        spec.picture = nil
        spec.settle(from: had)
        XCTAssertNotEqual(spec.noCover, true)
    }

    func testAPictureIsMadeSmallAndTidiedAway() throws {
        let big = UIGraphicsImageRenderer(size: CGSize(width: 3000, height: 1000), format: { let f = UIGraphicsImageRendererFormat(); f.scale = 1; return f }())
            .jpegData(withCompressionQuality: 0.8) { UIColor.red.setFill(); $0.fill(CGRect(x: 0, y: 0, width: 3000, height: 1000)) }
        let id = try XCTUnwrap(OwnPicture.keep(big))
        XCTAssertEqual(OwnPicture.image(id)?.cgImage?.width, OwnPicture.longest)
        XCTAssertNil(OwnPicture.keep(Data("not a picture".utf8)))
        let file = OwnPicture.folder.appendingPathComponent(id + ".jpg")
        OwnPicture.tidy(keeping: [])
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path), "a new one is kept: its theme may not be saved yet")
        OwnPicture.tidy(keeping: [id], olderThan: 0)
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        OwnPicture.tidy(keeping: [], olderThan: 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    func testSharingKeepsEveryOption() {
        for look in Theme.builtIn + [Theme.disc.with { $0.discStyle = .vinyl }, Theme.midnight.with { $0.titleFace = .poster; $0.artistFace = .script; $0.titleSize = .huge; $0.titleCaps = true; $0.grain = true; $0.smallCover = true },
                                       Theme.midnight.with { $0.coverOwn = CoverPlace(scale: 0.5, x: 0.25, y: 1); $0.titleSpot = .onCover; $0.titleSide = .right; $0.titleWraps = true },
                                       Theme.midnight.with { $0.noCover = true; $0.lightPlayer = true },
                                       Theme.midnight.with { $0.fadeTo = Color(red: 1, green: 0, blue: 0); $0.tabBar = Color.red.opacity(0.94); $0.grain = true; $0.wear = 0.75; $0.playButton = .words; $0.buttonsSide = .left; $0.oneShape = true; $0.noSeek = true; $0.quiet = true; $0.buttonSize = 0.8; $0.seekPlace = 0.25; $0.buttonsPlace = 1; $0.coverInk = .main; $0.coverTurn = -9; $0.titleTurn = 4; $0.coverOwn = CoverPlace(scale: 1.25, x: 0.5, y: 0.5) }] {
            var spec = ThemeSpec(from: look, id: "own-same", name: "Shared")
            // As round as the editor goes.
            if look.coverOwn != nil { spec.radius = 24 }
            guard case .success(let found) = ThemeFile.read(ThemeFile.text(for: spec), id: "own-same") else { XCTFail("\(look.id) didn't read back"); continue }
            XCTAssertEqual(found.spec, spec, look.id)
            XCTAssertTrue(found.ignored.isEmpty, "\(look.id): \(found.ignored)")
        }
    }

    func testASecondColourAndWearAreCheckedToo() throws {
        func read(_ more: String) throws -> ThemeFile.Result {
            try ThemeFile.read(good.replacingOccurrences(of: "\"name\"", with: more + ", \"name\""), id: "own-test").get()
        }
        XCTAssertEqual(try read("\"fadeTo\": \"ff0000\"").spec.fadeTo, "#FF0000")
        for bad in ["\"album\"", "\"red\"", "7", "\"#12345\""] {
            let found = try read("\"fadeTo\": \(bad)")
            XCTAssertNil(found.spec.fadeTo, bad)
            XCTAssertEqual(found.ignored, ["fadeTo (not a color)"], bad)
        }
        XCTAssertEqual(try read("\"wear\": 40").spec.wear, 1)
        XCTAssertEqual(try read("\"wear\": -1").spec.theme()?.wear, Grain.range.lowerBound)
        // Off by themselves, and the bars go with the foot.
        let plain = try XCTUnwrap(try read("\"rowLines\": false").spec.theme())
        XCTAssertNil(plain.fadeTo)
        XCTAssertEqual(plain.foot.hex, plain.background.hex)
        XCTAssertEqual(try read("\"fadeTo\": \"#FF0000\"").spec.theme()?.foot.hex, "#FF0000")
    }

    func testMoreWearIsMoreMarksInTheSamePlaces() {
        XCTAssertTrue(Grain.scratches(Grain.usual).isEmpty, "a theme made before the slider looks as it did")
        let some = Grain.scratches(0.6), all = Grain.scratches(1)
        XCTAssertGreaterThan(some.count, 5)
        XCTAssertGreaterThan(all.count, some.count)
        XCTAssertEqual(Array(all.prefix(some.count)), some, "marks jumped about under the slider")
        XCTAssertEqual(Grain.folds(0.6), 0)
        XCTAssertEqual(Grain.folds(1), 1, accuracy: 0.001)
    }

    func testAFadeStartsFromTheThemesOwnColours() {
        var spec = ThemeSpec(from: .midnight, id: "own-same", name: "Fade")
        spec.fades = true
        XCTAssertNotNil(spec.fadeTo)
        XCTAssertNotEqual(spec.fadeTo, spec.background)
        XCTAssertEqual(spec.coverTint, false, "the cover's colour would hide it")
        Palette.all[0].paint(&spec)
        XCTAssertNil(spec.fadeTo, "a ready set of colours kept the old second one")
    }

    func testShareThenAddGivesTheSameTheme() {
        let s = try! XCTUnwrap(spec(good))
        let again = try! XCTUnwrap(spec(ThemeFile.text(for: s)))
        XCTAssertEqual(again, s)
    }

    func testTheIdNeverComesFromTheText() {
        // A shared theme can't take over a built-in theme or one of yours.
        let hostile = good.replacingOccurrences(of: "\"name\"", with: "\"id\": \"midnight\", \"name\"")
        XCTAssertEqual(spec(hostile)?.id, "own-test")
    }

    // MARK: color.ini colour schemes

    private let ini = """
    ; made for the desktop app
    [Dark]
    text = FFFFFF
    subtext=#B0B0B0 ; note
    main               = 101010
    sidebar            = 000000
    card               = 202020
    button             = FF5500
    [Light]
    text = 111111
    main = FAFAFA
    button-active = 0055FF
    [Broken]
    main = ${xrdb:background}
    text = javascript:alert(1)
    """

    func testAColourSchemeFileGivesItsSchemes() throws {
        guard case .success(let found) = ThemeFile.read(ini, id: "own-test") else { return XCTFail("not read") }
        XCTAssertEqual(found.schemes.map(\.name), ["Dark", "Light"], "one without colours is skipped")
        XCTAssertEqual(found.spec, found.schemes[0])
        let dark = found.spec, light = found.schemes[1]
        XCTAssertEqual([dark.id, dark.background, dark.tile, dark.text, dark.dim, dark.accent],
                       ["own-test", "#101010", "#202020", "#FFFFFF", "#B0B0B0", "#FF5500"])
        XCTAssertEqual(dark.dark, true)
        XCTAssertEqual([light.background, light.accent], ["#FAFAFA", "#0055FF"])
        XCTAssertEqual(light.dark, false)
        XCTAssertNotEqual(light.id, dark.id)
        XCTAssertNotNil(dark.theme()); XCTAssertNotNil(light.theme())
    }

    func testAHugeColourFileIsRefused() {
        XCTAssertEqual(problem(ini + String(repeating: "\nx = 1", count: 20_000)), .tooBig)
        let many = (0..<500).map { "[S\($0)]\nmain=101010\ntext=FFFFFF\nbutton=FF5500" }.joined(separator: "\n")
        guard case .success(let found) = ThemeFile.read(many) else { return XCTFail() }
        XCTAssertEqual(found.schemes.count, ColorIni.maxSchemes)
    }

    // MARK: Palettes

    func testPalettesAreRealColoursAndReadable() {
        XCTAssertEqual(Set(Palette.all.map(\.id)).count, Palette.all.count)
        func light(_ hex: String) -> Double {
            // One from the cover is checked with every cover (ThemeFamilyTests).
            let v = UInt32((hex == CoverRole.album ? "#121212" : hex).dropFirst(), radix: 16)!
            let c = [16, 8, 0].map { s -> Double in
                let x = Double(v >> UInt32(s) & 255) / 255
                return x <= 0.03928 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]
        }
        func contrast(_ a: String, _ b: String) -> Double { (max(light(a), light(b)) + 0.05) / (min(light(a), light(b)) + 0.05) }
        for p in Palette.all {
            for hex in [p.background, p.tile, p.text, p.dim, p.accent] { XCTAssertEqual(ThemeFile.hex(hex), hex, p.name) }
            XCTAssertEqual(ColorIni.isDark(p.background), p.dark, p.name)
            XCTAssertGreaterThanOrEqual(contrast(p.text, p.background), 4.5, "\(p.name): text")
            XCTAssertGreaterThanOrEqual(contrast(p.dim, p.background), 4.5, "\(p.name): small text")
            XCTAssertGreaterThanOrEqual(contrast(p.accent, p.background), 3, "\(p.name): buttons")
        }
    }

    /// A theme's own like button goes with it, and the usual ones stay.
    func testTheLikeButtonsPictureIsTheThemes() {
        XCTAssertEqual(Theme.glassTheme.mark, .heart)
        XCTAssertEqual(Theme.midnight.mark, .plus)
        XCTAssertEqual(Gallery.packed().first { $0.id == "moving-glass" }?.theme()?.mark, .star)
        for mark in LikeMark.allCases {
            for name in [mark.symbol(true), mark.symbol(false), mark.badge, mark.off] { XCTAssertNotNil(UIImage(systemName: name), name) }
        }
    }

    /// Words run over the stickers on Home and the lists: they stay readable,
    /// and a sticker that was no trouble is left as it was picked.
    func testStickersOnThePagesLeaveTheWordsReadable() {
        for theme in Theme.builtIn {
            for colour in ["#FFD23F", "#FFFFFF", "#000000", "#D62828", "text", "accent", "tile"] {
                let layer = ThemeLayer(shape: "circle", x: 0.5, y: 0.3, size: 0.5, colour: colour)
                let share = theme.pageStrength(of: layer)
                XCTAssertLessThanOrEqual(share, layer.strength)
                guard share > 0.12 else { continue }
                let ground = theme.background.under(theme.colour(of: layer, onPages: true), CGFloat(share))
                XCTAssertGreaterThanOrEqual(theme.text.contrast(with: ground), min(4.5, theme.text.contrast(with: theme.background) * 0.8) - 0.01, "\(theme.id), \(colour)")
            }
        }
        let night = Theme.midnight
        XCTAssertEqual(night.pageStrength(of: ThemeLayer(shape: "circle", x: 0.5, y: 0.3, size: 0.5, colour: "background")), 1)
        XCTAssertLessThan(night.pageStrength(of: ThemeLayer(shape: "circle", x: 0.5, y: 0.3, size: 0.5, colour: "#FFD23F")), 0.6)
    }

    /// White words can be read on the calm player, whatever the cover.
    func testTheCalmPlayerIsDarkEnough() {
        for hue in stride(from: CGFloat(0), to: 1, by: 0.1) {
            for (s, b) in [(CGFloat(0), CGFloat(1)), (0.3, 1), (1, 1), (0.6, 0.1)] {
                let ground = CalmColours.ground(UIColor(hue: hue, saturation: s, brightness: b, alpha: 1))
                for colour in [ground.top, ground.foot] {
                    XCTAssertGreaterThan(1.05 / (CalmColours.lightness(colour) + 0.05), 4.5, "hue \(hue), \(s), \(b)")
                }
            }
        }
    }

    /// Someone looking through the themes meets nearly every part the editor
    /// can swap: in a built-in theme or in one of More themes.
    func testTheThemesShowWhatTheEditorCanDo() {
        let themes = Theme.builtIn + Gallery.packed().compactMap { $0.theme() }
        func all<S: CaseIterable & Hashable>(_ part: KeyPath<Theme, S>, _ what: String) {
            let missing = Set(S.allCases).subtracting(themes.map { $0[keyPath: part] })
            XCTAssertTrue(missing.isEmpty, "\(what): no theme shows \(missing)")
        }
        all(\.seekBar, "seek bar"); all(\.playButton, "play button"); all(\.layout, "layout"); all(\.titleSpot, "title's place"); all(\.discStyle, "disc")
        all(\.home, "Home"); all(\.library, "Library"); all(\.rows, "rows"); all(\.tabs, "tabs"); all(\.header, "header"); all(\.bar, "tab bar"); all(\.headings, "headings")
        let parts: [(String, KeyPath<Theme, Bool>)] = [
            ("titleLaps", \.titleLaps), ("barFolds", \.barFolds), ("playerGrows", \.playerGrows), ("queueInside", \.queueInside), ("calmPlayer", \.calmPlayer), ("artistMiddle", \.artistMiddle), ("miniVisualizer", \.miniVisualizer), ("quiet", \.quiet), ("noSeek", \.noSeek),
            ("grain", \.grain), ("noCover", \.noCover), ("oneShape", \.oneShape), ("reflection", \.reflection), ("stripes", \.stripes), ("volumeBar", \.volumeBar), ("glass", \.glass)]
        for (name, part) in parts { XCTAssertTrue(themes.contains { $0[keyPath: part] }, "no theme shows \(name)") }
        XCTAssertTrue(themes.contains { !$0.layers.isEmpty }, "no theme has stickers")
        XCTAssertTrue(themes.contains { $0.coverTurn != 0 }, "no theme tilts the cover")
        XCTAssertTrue(themes.contains { $0.visualizer != .none }, "no theme moves with the music")
    }

    /// The gallery inside the app: every theme loads whole, nothing in it is
    /// left out, and its words can be read in both looks.
    func testTheGalleryIsWholeAndReadable() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "gallery", withExtension: "json"), "the app has no gallery")
        let data = try Data(contentsOf: url)
        let raw = try XCTUnwrap((try JSONSerialization.jsonObject(with: data) as? [String: Any])?["themes"] as? [[String: Any]])
        let specs = Gallery.packed()
        XCTAssertEqual(specs.count, raw.count, "a theme of the gallery was refused")
        XCTAssertEqual(Set(specs.map(\.name)).count, specs.count, "two with one name")
        func light(_ hex: String) -> Double {
            // One from the cover is checked with every cover (ThemeFamilyTests).
            let v = UInt32((hex == CoverRole.album ? "#121212" : hex).dropFirst(), radix: 16)!
            let c = [16, 8, 0].map { s -> Double in
                let x = Double(v >> UInt32(s) & 255) / 255
                return x <= 0.03928 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]
        }
        func contrast(_ a: String, _ b: String) -> Double { (max(light(a), light(b)) + 0.05) / (min(light(a), light(b)) + 0.05) }
        for (fields, spec) in zip(raw, specs) {
            var fields = fields
            fields[ThemeFile.marker] = 1
            let text = try XCTUnwrap(String(data: JSONSerialization.data(withJSONObject: fields), encoding: .utf8))
            guard case .success(let result) = ThemeFile.read(text) else { XCTFail("\(spec.name) can't be read"); continue }
            XCTAssertEqual(result.ignored, [], spec.name)
            XCTAssertNotNil(spec.theme(), spec.name)
            XCTAssertFalse((spec.detail ?? "").isEmpty, "\(spec.name): nothing said about it")
            var looks = [ThemeLook(background: spec.background, tile: spec.tile, text: spec.text, dim: spec.dim, accent: spec.accent, fadeTo: spec.fadeTo)]
            if let other = spec.other { looks.append(other) }
            for look in looks {
                for back in [look.background, look.tile] {
                    XCTAssertGreaterThanOrEqual(contrast(look.text, back), 4.5, "\(spec.name): text")
                    XCTAssertGreaterThanOrEqual(contrast(look.dim, back), 4.5, "\(spec.name): small text")
                }
                if look.accent != CoverRole.album { XCTAssertGreaterThanOrEqual(contrast(look.accent, look.background), 3, "\(spec.name): buttons") }
                // The small player of a light theme is its tile.
                if light(look.background) > 0.4 { XCTAssertGreaterThanOrEqual(contrast(look.accent, look.tile), 3, "\(spec.name): the small player") }
            }
        }
    }

    /// The photos inside the app are there, and a theme can name only those.
    func testThePhotosInsideTheApp() throws {
        XCTAssertEqual(Set(PackedPhoto.themes.compactMap { PackedPhoto.of($0.picture) }), Set(PackedPhoto.allCases), "a photo no theme uses, or the other way round")
        for spec in PackedPhoto.themes {
            let id = try XCTUnwrap(spec.picture)
            XCTAssertNotNil(OwnPicture.image(id), id)
            XCTAssertNotNil(OwnPicture.small(id, look: .mono, dark: .black, light: .white), id)
            XCTAssertTrue(HomeTop.on(try XCTUnwrap(spec.theme())), id)
            guard case .success(let back) = ThemeFile.read(ThemeFile.text(for: spec)) else { XCTFail("\(id) can't be shared"); continue }
            XCTAssertEqual(back.spec.picture, id); XCTAssertEqual(back.spec.noCover, spec.noCover); XCTAssertEqual(back.spec.pictureForm, spec.pictureForm)
        }
        let text = ThemeFile.text(for: try XCTUnwrap(PackedPhoto.themes.first))
        for bad in ["../photo-dunes", "https://x.test/a.jpg", "packed-dunes", ""] {
            guard case .success(let read) = ThemeFile.read(text.replacingOccurrences(of: "\"night-drive\"", with: "\"\(bad)\"")) else { XCTFail(bad); continue }
            XCTAssertNil(read.spec.picture, bad)
        }
        XCTAssertNil(PackedPhoto.of("own-photo")); XCTAssertNil(PackedPhoto.of("packed-../x"))
    }

    /// Added from the gallery it gets an id of its own, and is known again
    /// even under another name.
    func testAGalleryThemeIsKnownOnceAdded() throws {
        let spec = try XCTUnwrap(Gallery.packed().first)
        XCTAssertFalse(Gallery.isAdded(spec, in: []))
        var mine = Gallery.own(spec).filled()
        XCTAssertTrue(mine.id.hasPrefix("own-"))
        mine.name = "Renamed"
        XCTAssertTrue(Gallery.isAdded(spec, in: [mine]))
        mine.accent = "#123456"
        XCTAssertFalse(Gallery.isAdded(spec, in: [mine]), "changed since: not the same theme")
    }

    /// A palette changes colours only.
    func testAPaletteKeepsTheLayout() {
        let before = ThemeSpec(from: .emberNight, id: "x", name: "Mine")
        var after = before
        Palette.all[1].paint(&after)
        XCTAssertNotEqual(after, before)
        XCTAssertEqual([after.layout, after.seekBar, after.playButton, after.chrome, after.font], [before.layout, before.seekBar, before.playButton, before.chrome, before.font])
        XCTAssertEqual(after.name, "Mine")
    }

    func testTooBigIsRefusedBeforeReading() {
        let huge = good.replacingOccurrences(of: "Sunset", with: String(repeating: "A", count: 20_000))
        XCTAssertEqual(problem(huge), .tooBig)
    }

    func testNotJSONOrNotAnObject() {
        for text in ["", "hello", "[1, 2, 3]", "\"just text\"", "42", "{", "{\"a\": }", "null",
                     "<script>alert(1)</script>", String(repeating: "[", count: 5000)] {
            XCTAssertNotNil(problem(text), "accepted: \(text.prefix(40))")
        }
    }

    func testOtherJSONIsNotATheme() {
        XCTAssertEqual(problem(##"{"background": "#000000", "tile": "#000000", "text": "#FFFFFF", "dim": "#888888", "accent": "#FF0000"}"##),
                       .notATheme)
    }

    func testBadColoursAreRefused() {
        for bad in ["red", "#FFF", "#GGGGGG", "#1234567", "rgb(1,2,3)", "url(http://x)", "", "#12 456"] {
            let text = good.replacingOccurrences(of: "#FF7A3D", with: bad)
            XCTAssertEqual(problem(text), .missingColour("accent"), "accepted colour \(bad)")
        }
        let notString = good.replacingOccurrences(of: "\"#FF7A3D\"", with: "16711680")
        XCTAssertEqual(problem(notString), .missingColour("accent"))
    }

    func testUnknownKeysAndAddressesAreIgnored() {
        let hostile = good.replacingOccurrences(of: "\"name\"", with: """
        "script": "fetch('https://evil.example')", "image": "https://evil.example/x.png",
        "url": "https://evil.example", "code": {"run": true}, "name"
        """)
        guard case .success(let r) = ThemeFile.read(hostile, id: "own-test") else { return XCTFail("refused") }
        XCTAssertEqual(r.ignored.count, 4)
        XCTAssertNotNil(r.spec.theme())
    }

    func testPartsOnlyFromTheAppsOwnLists() {
        var text = good.replacingOccurrences(of: "\"rounded\"", with: "\"Comic Sans\"")
        text = text.replacingOccurrences(of: "\"wave\"", with: "\"../../etc/passwd\"")
        text = text.replacingOccurrences(of: "\"disc\"", with: "1")
        text = text.replacingOccurrences(of: "\"bigRound\"", with: "\"https://x\"")
        let s = try! XCTUnwrap(spec(text))
        XCTAssertNil(s.font); XCTAssertNil(s.seekBar); XCTAssertNil(s.layout); XCTAssertNil(s.playButton)
    }

    func testNumbersAndFlagsAreChecked() {
        XCTAssertEqual(spec(good.replacingOccurrences(of: "\"radius\": 12", with: "\"radius\": 1e308"))?.radius, 24)
        XCTAssertEqual(spec(good.replacingOccurrences(of: "\"radius\": 12", with: "\"radius\": -50"))?.radius, 0)
        XCTAssertNil(spec(good.replacingOccurrences(of: "\"radius\": 12", with: "\"radius\": \"big\""))?.radius)
        XCTAssertNil(spec(good.replacingOccurrences(of: "\"dark\": true", with: "\"dark\": 1"))?.dark)
        XCTAssertNil(spec(good.replacingOccurrences(of: "\"dark\": true", with: "\"dark\": \"yes\""))?.dark)
    }

    func testNamesArePlainAndShort() {
        let long = String(repeating: "x", count: 500)
        XCTAssertEqual(spec(good.replacingOccurrences(of: "Sunset", with: long))?.name.count, 30)
        let sneaky = spec(good.replacingOccurrences(of: "Sunset", with: "Sun\\u0000set\\n\\u202Eevil\\t"))
        XCTAssertEqual(sneaky?.name, "Sun set evil")
        XCTAssertEqual(spec(good.replacingOccurrences(of: "Sunset", with: "   "))?.name, "Shared theme")
    }

    func testPackSkipsBadThemesAndKeepsGoodOnes() {
        let pack = """
        {"themes": [
          {"id": "Good One!", "name": "A", "background": "#000000", "tile": "#111111", "text": "#FFFFFF", "dim": "#888888", "accent": "#FF0000"},
          {"id": "bad", "name": "B", "background": "nope"},
          "not a theme",
          {"id": "good-one", "name": "duplicate id", "background": "#000000", "tile": "#111111", "text": "#FFFFFF", "dim": "#888888", "accent": "#FF0000"}
        ]}
        """
        let specs = ThemeFile.readPack(Data(pack.utf8))
        XCTAssertEqual(specs.map(\.id), ["goodone", "good-one"])
    }

    func testPackTooBigLoadsNothing() {
        let big = Data(repeating: 0x20, count: ThemeFile.maxPackBytes + 1)
        XCTAssertTrue(ThemeFile.readPack(big).isEmpty)
    }

    func testRandomGarbageNeverCrashes() {
        var rng = SystemRandomNumberGenerator()
        let pieces = ["{", "}", "[", "]", ",", ":", "\"", "spotifastTheme", "1", "true", "null", "#FFFFFF", "name", "\\u0000", " "]
        for _ in 0..<2000 {
            let text = (0..<Int.random(in: 0...60, using: &rng)).map { _ in pieces.randomElement(using: &rng)! }.joined()
            _ = ThemeFile.read(text)
        }
    }

    /// A cut-out stays on this phone: not in a shared theme, read from none, and its picture is kept while used.
    func testACutOutStaysOnThisPhone() throws {
        var spec = ThemeSpec(from: .midnight, id: "own-x", name: "Mine")
        var cut = ThemeLayer.fresh(.cutout)
        cut.photo = "abc"; cut.tall = 1.5
        spec.layers = [ThemeLayer(shape: "star"), cut]
        spec.picture = "back"
        let text = ThemeFile.text(for: spec)
        XCTAssertFalse(text.contains("cutout")); XCTAssertFalse(text.contains("abc"))
        let back = try ThemeFile.read(text).get()
        XCTAssertEqual(back.spec.layers?.map(\.shape), ["star"])
        XCTAssertEqual(try ThemeFile.read(text.replacingOccurrences(of: "\"star\"", with: "\"cutout\"")).get().spec.layers ?? [], [])
        XCTAssertEqual(Set(spec.photos), ["back", "abc"])
        XCTAssertEqual(cut.frame(in: CGSize(width: 400, height: 800)).height, 400 * CGFloat(cut.size) * 1.5, accuracy: 0.1)
        // Thin or wide, a new one is clear of the title on the smallest phone.
        for tall in [0.3, 1, 1.5, 4] {
            var new = ThemeLayer.fresh(.cutout)
            new.tall = tall; new.size = min(new.size, ThemeLayer.clearOfTitle / tall)
            XCTAssertLessThan(new.frame(in: CGSize(width: 375, height: 667)).maxY, 667 * 0.6, "\(tall)")
        }
        // Saved and opened again on this phone, it's all there.
        XCTAssertEqual(try JSONDecoder().decode(ThemeSpec.self, from: JSONEncoder().encode(spec)).layers, spec.layers)
    }
}
