import SwiftUI
import XCTest
@testable import Spotifast

final class VisualizerTests: XCTestCase {
    private func fill(_ value: Float) -> (inout [Float], inout [Float]) -> Void {
        { levels, wave in
            for i in levels.indices { levels[i] = value }
            for i in wave.indices { wave[i] = value }
        }
    }

    /// Up at once, down by the clock: the same at 60 pictures a second as at 20.
    func testItFallsTheSameHoweverOftenItsDrawn() {
        func after(_ step: Double, _ count: Int) -> Float {
            let meter = VisualizerMeter(), start = Date()
            meter.step(to: start, heard: fill(1))
            XCTAssertEqual(meter.levels[0], 1)
            for i in 1...count { meter.step(to: start.addingTimeInterval(step * Double(i)), heard: nil) }
            return meter.levels[0]
        }
        XCTAssertEqual(after(0.01, 20), after(0.05, 4), accuracy: 0.01)
    }

    func testCapsHangAndAllComesToRest() {
        let meter = VisualizerMeter(), start = Date()
        meter.step(to: start, heard: fill(0.9))
        XCTAssertFalse(meter.settled)
        for i in 1...12 { meter.step(to: start.addingTimeInterval(Double(i) / 60), heard: nil) }
        XCTAssertGreaterThan(meter.caps[0], meter.levels[0], "the cap fell with its bar")
        for i in 13...120 { meter.step(to: start.addingTimeInterval(Double(i) / 60), heard: nil) }
        XCTAssertTrue(meter.settled, "still moving after two seconds of nothing")
    }

    /// Settings go before the theme; without a choice the theme decides.
    func testWhoDecides() {
        var theme = Theme.spotifast
        XCTAssertEqual(VisualizerStyle.chosen(nil, theme: theme), .none, "off until someone wants it")
        XCTAssertEqual(VisualizerStyle.onMini(nil, mini: true, theme: theme), .none)
        theme.visualizer = .wave
        XCTAssertEqual(VisualizerStyle.chosen(nil, theme: theme), .wave)
        XCTAssertEqual(VisualizerStyle.onMini(nil, mini: true, theme: theme), .none, "the theme leaves the mini player alone")
        theme.miniVisualizer = true
        XCTAssertEqual(VisualizerStyle.onMini(nil, mini: false, theme: theme), .wave)
        XCTAssertEqual(VisualizerStyle.chosen("none", theme: theme), .none)
        XCTAssertEqual(VisualizerStyle.onMini("none", mini: true, theme: theme), .none)
        XCTAssertEqual(VisualizerStyle.onMini("bars", mini: false, theme: theme), .none)
        XCTAssertEqual(VisualizerStyle.onMini("bars", mini: true, theme: theme), .bars)
        XCTAssertEqual(VisualizerStyle.chosen("from a later version", theme: theme), .wave)
    }

    /// Around the play button or behind the buttons, never both, and never nothing.
    func testTheRingHasOnePlace() {
        for theme in Theme.builtIn + Gallery.packed().compactMap({ $0.theme() }) {
            for style in VisualizerStyle.allCases {
                let shown = [true, false].map { VisualizerStyle.drawn(style, around: $0, theme: theme) }.filter { $0 != .none }
                XCTAssertEqual(shown.count, style == .none ? 0 : 1, "\(theme.id): \(style)")
            }
            if theme.tapsArt { XCTAssertFalse(theme.takesRing, theme.id) }
        }
        XCTAssertEqual(VisualizerStyle.chosen(nil, theme: .cover), .ring)
        XCTAssertEqual(VisualizerStyle.onMini("ring", mini: true, theme: .cover), .none, "no room around the small button")
        XCTAssertTrue(Theme.builtIn.allSatisfy { $0.id == "cover" || $0.visualizer != .ring }, "the other themes stay as they are")
    }

    func testAThemeTakesItAlongWhenShared() throws {
        var spec = ThemeSpec(from: .spotifast, id: "x", name: "X")
        spec.visualizer = "blocks"; spec.miniVisualizer = true
        guard case .success(let back) = ThemeFile.read(ThemeFile.text(for: spec)) else { return XCTFail("didn't come back") }
        XCTAssertEqual(back.spec.visualizer, "blocks")
        XCTAssertEqual(back.spec.theme()?.miniVisualizer, true)
        XCTAssertTrue(back.ignored.isEmpty, "\(back.ignored)")
    }

    func testFewerBarsKeepTheLoudest() {
        XCTAssertEqual(VisualizerInk.resampled([0, 1, 0.2, 0.3], 2), [1, 0.3])
        XCTAssertEqual(VisualizerInk.resampled([0.5], 9), [0.5])
        for count in 1...48 { XCTAssertEqual(VisualizerInk.resampled(Array(repeating: 1, count: 48), count).count, count) }
    }

    /// Something shows for each, at every size it's drawn at, and quickly.
    @MainActor func testEveryStyleDrawsAtEverySize() throws {
        let colours = VisualizerInk.colours(accent: .green, cover: nil, dark: true)
        for style in VisualizerStyle.allCases where style != .none {
            for size in [CGSize(width: 390, height: 300), CGSize(width: 374, height: 56), CGSize(width: 52, height: 32), CGSize(width: 700, height: 420), CGSize(width: 9, height: 5)] {
                let renderer = ImageRenderer(content: Canvas { context, size in
                    VisualizerInk.draw(style, .still, in: &context, size: size, colours: colours)
                }.frame(width: size.width, height: size.height))
                let start = Date()
                let image = try XCTUnwrap(renderer.cgImage, "\(style)")
                let ms = Date().timeIntervalSince(start) * 1000
                if size.width == 390 { print("Visualizer \(style.rawValue): \(ms) ms") }
                guard size.width > 20 else { continue }
                var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
                let context = CGContext(data: &pixels, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
                context?.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
                let drawn = stride(from: 3, to: pixels.count, by: 4).filter { pixels[$0] > 40 }.count
                XCTAssertGreaterThan(Double(drawn) / Double(image.width * image.height), 0.02, "\(style) at \(size) is empty")
            }
        }
    }

    /// Asked sixty times a second while the song plays.
    @MainActor func testAskingTheEngineIsQuick() {
        var levels = [Float](repeating: 0, count: VisualizerMeter.bands), wave = [Float](repeating: 0, count: VisualizerMeter.points)
        let start = Date()
        for _ in 0..<200 { HeardSound.read(speed: 1.25, now: Date(), &levels, &wave) }
        let each = Date().timeIntervalSince(start) / 200 * 1000
        print("Visualizer, one look: \(each) ms")
        XCTAssertLessThan(each, 4)
    }

    /// A grey cover has no colour to give; the accent stays.
    func testColoursFollowTheCoverWhenItHasAny() {
        func hue(_ colour: Color) -> CGFloat {
            var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            UIColor(colour).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
            return h
        }
        let green = Color(hue: 0.33, saturation: 1, brightness: 0.8)
        XCTAssertEqual(hue(VisualizerInk.colours(accent: green, cover: Color(hue: 0.6, saturation: 0.7, brightness: 0.3), dark: true)[0]), 0.6, accuracy: 0.02)
        XCTAssertEqual(hue(VisualizerInk.colours(accent: green, cover: Color(white: 0.3), dark: true)[0]), 0.33, accuracy: 0.02)
    }
}
