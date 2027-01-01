import SwiftUI
import XCTest
import UIKit
@testable import Spotifast

/// Titles with their own letters, a theme from a photo, and icons that exist.
final class ThemeLettersTests: XCTestCase {
    func testEveryLetterStyleIsOnThePhone() {
        for face in TitleFace.allCases {
            if let file = face.file { XCTAssertNotNil(UIFont(name: file, size: 20), "\(face.name) isn't on this iPhone") }
            XCTAssertEqual(face.uiFont(20) == nil, face == .same)
        }
    }

    /// Drawn inside the app, which sets its own type for everything in it.
    @MainActor func testTitlesAreDrawnInTheirOwnLetters() throws {
        let words = "Ragtime Gospel"
        func width(_ theme: Theme) throws -> CGFloat {
            let title = Text(words).font(theme.title(.title2, .title2)).titled(theme).lineLimit(1).fixedSize()
            return try XCTUnwrap(ImageRenderer(content: VStack { title }.fontDesign(theme.fontDesign)).uiImage).size.width
        }
        for design in [Font.Design.default, .serif] {
            for face in TitleFace.allCases where face != .same {
                let theme = Theme.midnight.with { $0.titleFace = face; $0.fontDesign = design }
                let font = try XCTUnwrap(face.uiFont(UIFont.preferredFont(forTextStyle: .title2).pointSize))
                let real = (words as NSString).size(withAttributes: [.font: font]).width
                XCTAssertEqual(try width(theme), real, accuracy: 4, "\(face.name) isn't drawn in its own letters")
            }
        }
    }

    /// A symbol that doesn't exist draws nothing: an empty button.
    func testEverySymbolInTheAppExists() throws {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Sources")
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).filter { $0.pathExtension == "swift" }
        guard !files.isEmpty else { throw XCTSkip("the source isn't here") }
        let patterns = [#"(?:systemName|systemImage|icon): "([a-z0-9.]+)""#, #"[tT]oggle\("[^"]+", "([a-z0-9.]+)""#]
        var seen = Set<String>()
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            for pattern in patterns {
                let find = try NSRegularExpression(pattern: pattern)
                for match in find.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                    guard let range = Range(match.range(at: 1), in: text) else { continue }
                    let name = String(text[range])
                    if seen.insert(name).inserted { XCTAssertNotNil(UIImage(systemName: name), "\(file.lastPathComponent): no symbol \(name)") }
                }
            }
        }
        XCTAssertGreaterThan(seen.count, 60)
        for tool in EditorTool.allCases { XCTAssertNotNil(UIImage(systemName: tool.icon), tool.title) }
        for chrome in PlayerChrome.allCases { XCTAssertNotNil(UIImage(systemName: chrome.symbol), chrome.name) }
    }

    private func photo(_ colours: [UIColor]) -> CGImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 90, height: 90), format: format).image { context in
            for (i, colour) in colours.enumerated() {
                colour.setFill()
                context.fill(CGRect(x: 0, y: i * 90 / colours.count, width: 90, height: 90 / colours.count + 1))
            }
        }.cgImage!
    }

    func testAPhotosColoursCanAlwaysBeRead() throws {
        func light(_ hex: String) throws -> CGFloat {
            var w: CGFloat = 0
            UIColor(try XCTUnwrap(ThemeSpec.color(hex))).getWhite(&w, alpha: nil)
            return w
        }
        for colours in [[UIColor.white], [.black], [.gray], [.yellow, .white], [.systemOrange, .brown, .black], [.blue, .systemPink]] {
            let palette = try XCTUnwrap(PhotoColours.palette(from: photo(colours)))
            XCTAssertLessThan(try light(palette.background), 0.15)
            XCTAssertGreaterThan(try light(palette.text), 0.85)
            XCTAssertGreaterThan(try light(palette.dim), 0.5)
        }
        // An orange photo gives an orange theme, a grey one no colour at all.
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0
        UIColor(ThemeSpec.color(try XCTUnwrap(PhotoColours.palette(from: photo([.orange, .black]))).accent)!).getHue(&h, saturation: &s, brightness: &b, alpha: nil)
        XCTAssertEqual(h, 30.0 / 360, accuracy: 0.04)
        UIColor(ThemeSpec.color(try XCTUnwrap(PhotoColours.palette(from: photo([.gray]))).accent)!).getHue(&h, saturation: &s, brightness: &b, alpha: nil)
        XCTAssertLessThan(s, 0.02)
    }

    func testAPictureAlwaysFillsItsPlace() {
        let room = CGSize(width: 393, height: 852)
        for picture in [CGSize(width: 1800, height: 1200), CGSize(width: 900, height: 1800), room] {
            for spot in [PictureSpot(), PictureSpot(x: 0, y: 1, zoom: 2.5), PictureSpot(x: 1, y: 0, zoom: 9)] {
                let place = spot.frame(of: picture, in: room).insetBy(dx: -0.01, dy: -0.01)
                XCTAssertTrue(place.contains(CGRect(origin: .zero, size: room)), "a gap at \(spot)")
            }
        }
        // Dragged right, the picture goes right, and stops at its edge.
        let wide = CGSize(width: 1800, height: 1200)
        let start = PictureSpot(), moved = start.moved(by: CGSize(width: 50, height: 0), picture: wide, room: room)
        XCTAssertEqual(moved.frame(of: wide, in: room).minX - start.frame(of: wide, in: room).minX, 50, accuracy: 0.5)
        XCTAssertEqual(start.moved(by: CGSize(width: 9_000, height: 0), picture: wide, room: room).x, 0)
        XCTAssertEqual(PictureSpot(x: .nan, y: 7, zoom: -1), PictureSpot(x: 0.5, y: 1, zoom: 1))
    }

    func testACoverStaysInItsSpace() {
        let room = CGSize(width: 300, height: 420)
        for place in [CoverPlace.small, CoverPlace(scale: 0.5, x: nil, y: nil), CoverPlace(scale: 9, x: -4, y: .nan)] {
            for drag in [CGSize.zero, CGSize(width: 900, height: -900), CGSize(width: -30, height: 40)] {
                let there = place.moved(by: drag, in: room).frame(in: room)
                // One made wider than its space covers it from side to side.
                if there.width > room.width { XCTAssertTrue(there.minX <= 0.01 && there.maxX >= room.width - 0.01 && there.minY >= 0, "\(place) by \(drag)"); continue }
                XCTAssertTrue(CGRect(origin: .zero, size: room).insetBy(dx: -0.01, dy: -0.01).contains(there), "\(place) by \(drag)")
            }
        }
        let half = CoverPlace(scale: 0.5, x: 0.5, y: 0.5)
        XCTAssertEqual(half.moved(by: CGSize(width: 40, height: 0), in: room).frame(in: room).minX - half.frame(in: room).minX, 40, accuracy: 0.5)
    }

    /// The player turns light only where everything on it can be read.
    func testALightPlayerNeedsALightPage() throws {
        for look in Theme.builtIn { XCTAssertFalse(look.lightPlaying, "\(look.name) changed") }
        var spec = ThemeSpec(from: .midnight, id: "custom-test", name: "Test")
        for palette in Palette.all {
            palette.paint(&spec)
            XCTAssertFalse(try XCTUnwrap(spec.theme()).lightPlaying, "\(palette.name) turned the player light unasked")
            var asked = spec
            asked.lightPlayer = true
            XCTAssertEqual(try XCTUnwrap(asked.theme()).lightPlaying, !palette.dark, palette.name)
        }
        spec.lightPlayer = true; spec.layout = "fullArt"
        XCTAssertFalse(try XCTUnwrap(spec.theme()).lightPlaying, "white words lie on the cover there")
    }

    func testEveryMoodCanBeRead() throws {
        func light(_ colour: Color) -> CGFloat { var w: CGFloat = 0; UIColor(colour).getWhite(&w, alpha: nil); return w }
        for colours in [[UIColor.orange, .black], [.white], [.gray], [.blue, .systemPink]] {
            let found = try XCTUnwrap(PhotoColours.palettes(from: photo(colours)))
            for start in [Theme.midnight, .emberNight, .disc] { for mood in PhotoMood.all {
                var spec = ThemeSpec(from: start, id: "custom-test", name: "Test")
                let before = spec
                spec.picture = "x"
                mood.paint(&spec, photo: found.dark, day: found.bright)
                var settled = spec
                settled.settle(from: before)
                XCTAssertEqual(settled, spec, "\(mood.name) asks for things that can't go together")
                let look = try XCTUnwrap(spec.theme())
                XCTAssertGreaterThan(abs(light(look.text) - light(look.background)), 0.6, mood.name)
                XCTAssertGreaterThan(abs(light(look.dim) - light(look.background)), 0.35, mood.name)
                XCTAssertEqual(look.scheme == .light, mood.bright, mood.name)
            } }
        }
    }

    /// A hundred mixes: all readable, never the same twice running, and nothing of one is left in the next.
    func testMixesSuitThePhoto() throws {
        func light(_ colour: Color) -> CGFloat { var w: CGFloat = 0; UIColor(colour).getWhite(&w, alpha: nil); return w }
        let found = try XCTUnwrap(PhotoColours.palettes(from: photo([.orange, .black])))
        var spec = ThemeSpec(from: .midnight, id: "custom-test", name: "Test")
        spec.picture = "x"
        PhotoExtra.moon.put(true, &spec)
        var last = spec
        for n in 1...100 {
            let mood = PhotoMood.mix(n)
            mood.paint(&spec, photo: found.dark, day: found.bright)
            XCTAssertNotEqual(spec, last, "mix \(n) changed nothing"); last = spec
            var fresh = ThemeSpec(from: .midnight, id: "custom-test", name: "Test")
            fresh.picture = "x"; PhotoExtra.moon.put(true, &fresh)
            mood.paint(&fresh, photo: found.dark, day: found.bright)
            XCTAssertEqual(spec.layers, fresh.layers, "mix \(n) kept something of the one before")
            XCTAssertTrue(PhotoExtra.moon.isOn(spec), "mix \(n) took the moon away")
            var settled = spec; settled.settle(from: last)
            XCTAssertEqual(settled, spec, "mix \(n) asks for things that can't go together")
            let look = try XCTUnwrap(spec.theme())
            XCTAssertGreaterThan(abs(light(look.text) - light(look.background)), 0.6, "mix \(n)")
            if let palette = mood.palette { XCTAssertEqual(Palette.all.first { $0.name == palette }?.dark, !mood.bright, palette) }
        }
        PhotoExtra.moon.put(false, &spec)
        XCTAssertFalse(PhotoExtra.moon.isOn(spec))
    }

    /// Everything the app puts on a theme is a size it may be: otherwise the
    /// first touch changes it, and it isn't known as the moon any more.
    func testReadyMadeStickersAreWithinTheLimits() {
        for layer in PhotoMood.dressing + PhotoExtra.allCases.flatMap(\.layers) {
            XCTAssertEqual(layer.tidy(), layer, "\(layer.shape) \(layer.size)")
        }
    }

    /// A mix of a mood you chose keeps its print and colours; a moved moon is still the moon.
    func testAMixKeepsTheFeeling() throws {
        let night = try XCTUnwrap(PhotoMood.all.first { $0.id == "night" })
        var looks = Set<String>()
        for n in 1...12 {
            let mix = PhotoMood.mix(n, like: night)
            XCTAssertFalse(mix.bright); XCTAssertTrue(mix.palette == nil || ["Lamplight", "Soul", "Coffee"].contains(mix.palette), mix.palette ?? "")
            XCTAssertNotEqual(mix.look, PhotoMood.mix(n + 1, like: night).look, "two alike in a row")
            looks.insert("\(mix.face) \(mix.seek) \(mix.play)")
        }
        XCTAssertGreaterThan(looks.count, 10)
        var spec = ThemeSpec(from: .midnight, id: "x", name: "x")
        PhotoExtra.moon.put(true, &spec)
        for i in 0..<(spec.layers?.count ?? 0) { spec.layer(i) { $0.x -= 0.1; $0.y += 0.05 } }
        XCTAssertTrue(PhotoExtra.moon.isOn(spec))
        PhotoExtra.moon.put(false, &spec)
        XCTAssertNil(spec.layers)
    }

    /// A mix recolours whoever is in the photo only where the mood picked does.
    func testAMixNeverRecoloursUnasked() {
        for feel in [nil] + PhotoMood.all.map(Optional.some) {
            for n in 1...40 {
                let look = PhotoMood.mix(n, like: feel).look, asked = feel?.look ?? .natural
                XCTAssertTrue(look == .natural || look.sparesSubject || look == .mono && ["neon", "loud", "poster"].contains(feel?.id) || look == .twoColours && asked == .twoColours,
                              "mix \(n) of \(feel?.name ?? "nothing") is in \(look.name)")
            }
        }
    }

    /// The lamp and the blur are for the room: whoever is in the photo keeps their colours.
    func testWhoeverIsInThePhotoKeepsTheirColours() throws {
        let side = 60, format = UIGraphicsImageRendererFormat()
        format.scale = 1; format.opaque = false
        let blue = UIColor(red: 0.2, green: 0.3, blue: 0.9, alpha: 1), middle = CGRect(x: 20, y: 20, width: 20, height: 20)
        func draw(_ room: Bool) throws -> CGImage {
            try XCTUnwrap(UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { c in
                if room { blue.setFill(); c.fill(CGRect(x: 0, y: 0, width: side, height: side)) }
                blue.setFill(); c.fill(middle)
            }.cgImage)
        }
        let made = PictureLook.cosy.treat(try draw(true), dark: .black, light: .red, alone: try draw(false))
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let context = try XCTUnwrap(CGContext(data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(made, in: CGRect(x: 0, y: 0, width: side, height: side))
        func blueness(_ x: Int, _ y: Int) -> Int { Int(pixels[(y * side + x) * 4 + 2]) }
        XCTAssertGreaterThan(blueness(30, 30), 185, "they were tinted")
        XCTAssertLessThan(blueness(6, 30), blueness(30, 30) - 40, "the room wasn't lit")
        XCTAssertEqual(made.width, side)
    }

    /// No shape a mix brings lies over the face in the photo.
    func testMixesLeaveTheFaceAlone() {
        let face = PhotoMood.face
        for room in [CGSize(width: 390, height: 844), CGSize(width: 375, height: 667)] {
            // Light and a border round the screen don't hide anything.
            for layer in PhotoMood.mixLayers.flatMap({ $0 }) where layer.kind != .glow && layer.kind != .frame {
                for x in stride(from: face.minX, through: face.maxX, by: 0.04) {
                    for y in stride(from: face.minY, through: face.maxY, by: 0.04) {
                        XCTAssertNil(ThemeLayer.at(CGPoint(x: x * room.width, y: y * room.height), in: [layer], screen: room), "\(layer.shape) at \(x), \(y) on \(room)")
                    }
                }
            }
        }
    }

    /// A mix without a photo hangs together, can be read, and keeps what you say.
    func testMixesOfAnyTheme() throws {
        func light(_ colour: Color) -> CGFloat { var w: CGFloat = 0; UIColor(colour).getWhite(&w, alpha: nil); return w }
        let start = ThemeSpec(from: .midnight, id: "own-x", name: "Mine")
        var last = start, seen = Set<String>()
        for n in 1...60 {
            let new = NewMix.of(last, n, keep: [])
            XCTAssertEqual(new.id, "own-x"); XCTAssertEqual(new.name, "Mine")
            XCTAssertNotEqual(new.background + (new.titleFace ?? ""), last.background + (last.titleFace ?? ""), "mix \(n) is the one before")
            var settled = new; settled.settle(from: last)
            XCTAssertEqual(settled, new, "mix \(n) asks for things that can't go together")
            let look = try XCTUnwrap(new.theme())
            XCTAssertGreaterThan(abs(light(look.text) - light(look.background)), 0.45, "mix \(n)")
            seen.insert("\(new.background) \(new.titleFace ?? "") \(new.layout) \(new.playButton ?? "")")
            let kept = NewMix.of(last, n, keep: Set(MixKeep.allCases))
            XCTAssertEqual(kept.background, last.background); XCTAssertEqual(kept.titleFace, last.titleFace); XCTAssertEqual(kept.layers, last.layers)
            for part in MixKeep.allCases {
                let one = NewMix.of(last, n, keep: [part])
                var settled = one; settled.settle(from: last)
                XCTAssertEqual(settled, one, "mix \(n) keeping \(part.name) asks for things that can't go together")
            }
            last = new
        }
        XCTAssertGreaterThan(seen.count, 50)
    }

    /// Every quick step changes its part, there and back again, and can't go past the end.
    func testQuickStepsGoThereAndBack() throws {
        var start = ThemeSpec(from: .midnight, id: "x", name: "x")
        start.layers = [ThemeLayer.fresh(.star)]
        for tool in [EditorTool.cover, .title, .seek, .buttons, .layers] {
            func tools(_ spec: ThemeSpec) throws -> [QuickTool] { QuickTool.all(for: tool, look: try XCTUnwrap(spec.theme()), layer: 0) }
            let ids = try tools(start).map(\.id)
            XCTAssertFalse(ids.isEmpty, "\(tool)"); XCTAssertEqual(Set(ids).count, ids.count, "\(tool)")
            for id in ids {
                var spec = start
                for _ in 0..<40 {
                    guard let one = try tools(spec).first(where: { $0.id == id }) else { break }
                    let old = spec
                    one.act(&spec); spec.settle(from: old)
                    // Titles start at their smallest.
                    if old == start, !(tool == .title && id == "Size-less") { XCTAssertNotEqual(spec, start, "\(tool) \(id) did nothing") }
                    XCTAssertNotNil(spec.theme()); XCTAssertEqual(spec.layers, spec.layers?.map { $0.tidy() }, "\(id) went past the end")
                    if id == "hide" { break }
                }
            }
            // Hidden, it can be shown again.
            if ids.contains("hide") {
                var spec = start
                for _ in 0..<2 { let old = spec; try XCTUnwrap(tools(spec).first { $0.id == "hide" }).act(&spec); spec.settle(from: old) }
                XCTAssertEqual(try XCTUnwrap(spec.theme()).noCover, false); XCTAssertEqual(try XCTUnwrap(spec.theme()).noSeek, false)
            }
        }
    }

    /// Dragged rows stay on the screen, clear of the top bar, and snap home.
    func testRowsMoveWithinTheScreen() {
        XCTAssertEqual(Theme.shift(nil), 0); XCTAssertEqual(Theme.shift(Theme.usualPlace), 0, accuracy: 0.001)
        XCTAssertEqual(Theme.shift(0), -0.5, accuracy: 0.001); XCTAssertEqual(Theme.shift(1), 0, accuracy: 0.001, "no room under the usual place")
        XCTAssertTrue(Theme.low(1)); XCTAssertTrue(Theme.low(0.9)); XCTAssertFalse(Theme.low(nil)); XCTAssertFalse(Theme.low(Theme.usualPlace)); XCTAssertFalse(Theme.low(0))
        XCTAssertEqual(Theme.shift(Theme.place(nil, moved: -0.2)), -0.2, accuracy: 0.001)
        XCTAssertNil(Theme.place(nil, moved: 0.01)); XCTAssertEqual(Theme.place(nil, moved: -3), 0); XCTAssertEqual(Theme.place(nil, moved: 3), 1)
    }

    /// Names of any length fill the block and never leave it.
    func testBigTitlesFitTheirBlock() {
        let room = CGSize(width: 330, height: 240)
        for name in ["Me", "Loud", "Love me do", "Queue song 1 with a fairly long title", "Supercalifragilisticexpialidocious", "", String(repeating: "word ", count: 60)] {
            for face in TitleFace.allCases {
                let lines = NameBlock.lines(name, face, in: room)
                XCTAssertEqual(lines.isEmpty, name.isEmpty)
                XCTAssertLessThanOrEqual(lines.reduce(0) { $0 + $1.height }, room.height + 1, "\(name) \(face)")
                for line in lines {
                    XCTAssertLessThanOrEqual((line.words as NSString).size(withAttributes: [.font: NameBlock.font(face, line.size)]).width, room.width * 1.03, "\(name) \(face)")
                }
            }
        }
        XCTAssertEqual(NameBlock.split(["Queue", "song", "1", "with", "a", "title"], 3).joined(separator: " "), "Queue song 1 with a title")
        XCTAssertGreaterThan(NameBlock.lines("Queue song 1 with a fairly long title", .poster, in: room).count, 1)
    }

    /// Bent letters stay in their block, whatever the name; emoji fall back to plain text.
    func testBentLettersStayInTheirBlock() throws {
        let room = CGSize(width: 330, height: 200)
        for name in ["Me", "Queue song 1 with a fairly long title", "Ünïcødé (feat. Ø)", "夜に駆ける"] {
            for bend in LetterBend.allCases {
                for (spread, lead) in [(0.0, 1.0), (0.3, 1.4), (-0.06, 0.75)] {
                    var layer = ThemeLayer.fresh(.title)
                    layer.bend = bend.rawValue; layer.spread = spread; layer.lead = lead; layer.stack = lead > 1
                    let box = try XCTUnwrap(LetterBlock.path(name, .poster, layer.tidy(), in: room), "\(name) \(bend)").boundingBoxOfPath
                    XCTAssertTrue(CGRect(origin: .zero, size: room).insetBy(dx: -1, dy: -1).contains(box), "\(name) \(bend) \(spread) \(lead): \(box)")
                    XCTAssertGreaterThan(box.width, 40)
                }
            }
        }
        XCTAssertNil(LetterBlock.path("Fire 🔥", .poster, ThemeLayer.fresh(.title), in: room))
        XCTAssertNil(LetterBlock.path("", .poster, ThemeLayer.fresh(.title), in: room))
        XCTAssertFalse(ThemeLayer.fresh(.title).lettered, "a plain title is drawn as before")
        for bend in LetterBend.allCases {
            for u in stride(from: -1.0, through: 1, by: 0.1) { for v in [0.0, 0.5, 1] { XCTAssertTrue((-0.001...1.001).contains(bend.moved(u, v).y) && abs(bend.moved(u, v).x) <= 1.001, "\(bend)") } }
        }
    }

    /// Another photo each day, each in its own place, round and round; one photo stays the same.
    func testPhotosTakeTurnsByTheDay() throws {
        var spec = ThemeSpec(from: .midnight, id: "x", name: "x")
        spec.picture = "a"; spec.pictureX = 0.1; spec.pictureZoom = 2
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        func day(_ n: Int) -> Date { Calendar.current.date(byAdding: .day, value: n, to: start)! }
        XCTAssertEqual(spec.today(day(1)), spec)
        spec.otherPhotos = [DayPhoto(id: "b", x: 0.4), DayPhoto(id: "c")]
        let week = (0..<6).map { spec.today(day($0)) }
        XCTAssertEqual(Set(week.prefix(3).compactMap(\.picture)), ["a", "b", "c"])
        XCTAssertEqual(week.prefix(3).map(\.picture), week.suffix(3).map(\.picture))
        XCTAssertEqual(week.first { $0.picture == "b" }?.pictureX, 0.4)
        XCTAssertNil(week.first { $0.picture == "c" }?.pictureZoom)
        XCTAssertEqual(week.first { $0.picture == "a" }?.pictureZoom, 2)
        // None of them is tidied away, and none is ever shared.
        XCTAssertEqual(Set(spec.photos), ["a", "b", "c"])
        XCTAssertFalse(ThemeFile.text(for: spec).contains("otherPhotos"))
        // Another one first: that one can be moved then. Taken off, the next takes its place.
        spec.lead(with: 0)
        XCTAssertEqual(spec.picture, "b"); XCTAssertEqual(spec.otherPhotos?.first, DayPhoto(id: "a", x: 0.1, zoom: 2))
        spec.dropPhoto(); XCTAssertEqual(spec.picture, "a"); XCTAssertEqual(spec.pictureX, 0.1)
        spec.dropPhoto(); spec.dropPhoto(); XCTAssertNil(spec.picture); XCTAssertNil(spec.otherPhotos)
    }

    /// A brown room at night is a darker brown, not red, and the lamp in it stays lit.
    func testANightRoomIsBrownWithItsLampOn() throws {
        func colours(_ image: CGImage) throws -> [(r: Double, g: Double, b: Double)] {
            var pixels = [UInt8](repeating: 0, count: 90 * 90 * 4)
            let context = try XCTUnwrap(CGContext(data: &pixels, width: 90, height: 90, bitsPerComponent: 8, bytesPerRow: 360, space: CGColorSpaceCreateDeviceRGB(),
                                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: 90, height: 90))
            return [4, 60].map { y in let i = (y * 90 + 45) * 4; return (Double(pixels[i]), Double(pixels[i + 1]), Double(pixels[i + 2])) }
        }
        let brown = UIColor(red: 0.5, green: 0.33, blue: 0.22, alpha: 1), lamp = UIColor(red: 0.98, green: 0.92, blue: 0.75, alpha: 1)
        let room = try colours(PictureLook.cosy.treat(photo([lamp] + Array(repeating: brown, count: 9)), dark: .black, light: .red))
        XCTAssertLessThan(room[1].r, 115, "the room isn't darker")
        XCTAssertGreaterThan(room[1].g, room[1].r * 0.5, "a brown wall turned red")
        XCTAssertGreaterThan(room[0].r, 200, "the lamp went out")
        // A white wall isn't a lamp: at night it's dark too.
        XCTAssertLessThan(try colours(PictureLook.cosy.treat(photo([lamp, brown]), dark: .black, light: .red))[0].r, 200)
    }

    /// A lettering goes along when a theme is shared, and nonsense doesn't get in.
    func testLetteringIsShared() throws {
        var spec = ThemeSpec(from: .midnight, id: "own-same", name: "Mine")
        spec.layers = LayerSet.all.first { $0.id == "soul" }?.layers; spec.noTitle = true
        XCTAssertEqual(try ThemeFile.read(ThemeFile.text(for: spec), id: "own-same").get().spec.layers, spec.layers)
        let bad = ThemeFile.text(for: spec).replacingOccurrences(of: "\"arch\"", with: "\"pretzel\"")
        XCTAssertEqual(try ThemeFile.read(bad, id: "own-same").get().spec.layers?.last?.bent, .straight)
    }

    /// On top of Home the photo's room is squatter than the phone: on a small iPhone the dog lost its eyes.
    func testTheSameFaceOnHomeAsOnThePlayer() {
        for phone in [CGSize(width: 375, height: 667), CGSize(width: 393, height: 852), CGSize(width: 440, height: 956), CGSize(width: 744, height: 1133)] {
            let room = CGSize(width: phone.width, height: HomeTop.height(photo: true, in: phone) / 0.46)
            for form in PhotoForm.allCases {
                for picture in [CGSize(width: 1000, height: 2170), CGSize(width: 1200, height: 1800), CGSize(width: 1000, height: 1000)] {
                    for spot in [PictureSpot(), PictureSpot(x: 0.3, y: 0.2, zoom: 1.5)] {
                        let there = form.frame(of: picture, spot: spot, in: phone), here = form.frame(of: picture, spot: spot, in: room, like: phone)
                        let boxThere = form.window(in: phone), boxHere = form.window(in: room)
                        let centred = form == .taped || form == .circle
                        let a = ((centred ? boxThere.midY : phone.height * 0.26) - there.minY) / there.height
                        let b = ((centred ? boxHere.midY : room.height * 0.26) - here.minY) / here.height
                        XCTAssertEqual(a, b, accuracy: 0.05, "\(form) \(phone) \(picture) \(spot)")
                    }
                }
            }
        }
    }

    /// A print always fills its frame, with what's in the photo's upper middle inside it, under the top row and over the title.
    func testEveryFormFitsThePage() {
        for screen in [CGSize(width: 375, height: 667), CGSize(width: 393, height: 852), CGSize(width: 440, height: 956), CGSize(width: 744, height: 1133)] {
            for form in PhotoForm.allCases {
                let box = form.window(in: screen)
                if form == .taped || form == .circle {
                    XCTAssertGreaterThan(box.minY, screen.height * 0.1); XCTAssertLessThan(box.maxY, screen.height * 0.44)
                }
                for picture in [CGSize(width: 1200, height: 1800), CGSize(width: 1800, height: 900), CGSize(width: 1000, height: 1000)] {
                    for spot in [PictureSpot(), PictureSpot(x: 0, y: 1, zoom: 2), PictureSpot(x: 1, y: 0, zoom: 4)] {
                        let place = form.frame(of: picture, spot: spot, in: screen)
                        XCTAssertTrue(place.insetBy(dx: -1, dy: -1).contains(box), "\(form) \(screen) \(picture)")
                        XCTAssertEqual(place.width / place.height, picture.width / picture.height, accuracy: 0.01)
                    }
                }
            }
        }
        // One round of mixes shows the photo in every way.
        XCTAssertEqual(Set((1...5).map { PhotoMood.mix($0).form }).count, PhotoForm.allCases.count)
    }

    /// The usual title only goes while a big one is there.
    func testATitleIsAlwaysSomewhere() throws {
        var spec = ThemeSpec(from: .midnight, id: "x", name: "x"), old = spec
        spec.layers = [.fresh(.title)]; spec.settle(from: old)
        XCTAssertTrue(try XCTUnwrap(spec.theme()).noTitle)
        old = spec; spec.layers = [.fresh(.star)]; spec.settle(from: old)
        XCTAssertFalse(try XCTUnwrap(spec.theme()).noTitle)
        spec.noTitle = true
        XCTAssertFalse(try XCTUnwrap(spec.theme()).noTitle, "no title anywhere")
    }

    /// Every way to print a picture keeps its size and changes it.
    func testPicturePrintsChangeThePicture() throws {
        func corner(_ image: CGImage) throws -> [UInt8] {
            var p = [UInt8](repeating: 0, count: 4)
            let context = try XCTUnwrap(CGContext(data: &p, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return p
        }
        let plain = photo([.systemTeal, .orange, .white])
        for look in PictureLook.allCases where look != .natural && look != .soft {
            let made = look.treat(plain, dark: .black, light: .red)
            XCTAssertEqual(made.width, plain.width); XCTAssertEqual(made.height, plain.height)
            let change = zip(try corner(plain), try corner(made)).map { abs(Int($0) - Int($1)) }.max() ?? 0
            XCTAssertGreaterThan(change, 8, look.name)
        }
        XCTAssertEqual(PictureLook.soft.treat(plain, dark: .black, light: .red).width, plain.width)
    }

    func testASmallCoverNeedsTheCoverLayout() {
        var disc = ThemeSpec(from: .disc, id: "custom-test", name: "Test")
        let before = disc
        disc.smallCover = true
        disc.settle(from: before)
        XCTAssertEqual(disc.layout, "classic")
        let small = disc
        disc.layout = "fullArt"
        disc.settle(from: small)
        XCTAssertEqual(disc.smallCover, false)
    }

    /// A face or a pet stays on the screen, whatever the photo's shape.
    func testThePhotosSubjectStaysInView() {
        let room = CGSize(width: 390, height: 844)
        for (picture, subject) in [(CGSize(width: 1800, height: 1200), CGRect(x: 0.75, y: 0.3, width: 0.2, height: 0.3)),
                                   (CGSize(width: 1800, height: 1200), CGRect(x: 0.02, y: 0.6, width: 0.15, height: 0.2)),
                                   (CGSize(width: 800, height: 3000), CGRect(x: 0.4, y: 0.8, width: 0.2, height: 0.1)),
                                   (CGSize(width: 1170, height: 2532), CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.2))] {
            let spot = PictureSpot(keeping: subject, of: picture, in: room), frame = spot.frame(of: picture, in: room)
            let middle = CGPoint(x: frame.minX + subject.midX * frame.width, y: frame.minY + subject.midY * frame.height)
            XCTAssertTrue(CGRect(origin: .zero, size: room).contains(middle), "\(picture): the subject is off the screen")
            XCTAssertTrue(frame.insetBy(dx: -1, dy: -1).contains(CGRect(origin: .zero, size: room)), "\(picture): the photo doesn't fill the screen")
        }
        // Room to choose: it goes to the middle.
        let wide = CGSize(width: 1800, height: 1200), face = CGRect(x: 0.6, y: 0.3, width: 0.1, height: 0.2)
        let frame = PictureSpot(keeping: face, of: wide, in: room).frame(of: wide, in: room)
        XCTAssertEqual(frame.minX + face.midX * frame.width, room.width / 2, accuracy: 1)
    }
}
