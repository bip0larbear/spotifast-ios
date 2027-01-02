import XCTest
import UIKit
@testable import Spotifast

extension Theme {
    /// Afterglow as it was until build 281, now one of "More themes".
    static var colorStripes: Theme { Gallery.packed().first { $0.id == "color-stripes" }!.theme()! }
}

final class RoomLightTests: XCTestCase {
    private func cover(_ colours: [UIColor]) -> CGImage {
        let size = CGSize(width: 90, height: 90)
        return UIGraphicsImageRenderer(size: size).image { c in
            for (i, colour) in colours.enumerated() {
                colour.setFill()
                c.fill(CGRect(x: 0, y: CGFloat(i) * 90 / CGFloat(colours.count), width: 90, height: 90 / CGFloat(colours.count) + 1))
            }
        }.cgImage!
    }

    /// Each point as it's seen on the page: red, green, blue, 0 to 1.
    private func seen(_ light: CGImage) -> [(Float, Float, Float)] {
        let side = RoomLight.side
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        bytes.withUnsafeMutableBytes { room in
            let c = CGContext(data: room.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            c.setFillColor(red: 11 / 255, green: 11 / 255, blue: 12 / 255, alpha: 1)
            c.fill(CGRect(x: 0, y: 0, width: side, height: side))
            c.draw(light, in: CGRect(x: 0, y: 0, width: side, height: side))
        }
        func part(_ at: Int) -> Float { Float(bytes[at]) / 255 }
        var points: [(Float, Float, Float)] = []
        for at in stride(from: 0, to: bytes.count, by: 4) { points.append((part(at), part(at + 1), part(at + 2))) }
        return points
    }

    /// Whatever the cover, white words on its light can be read, and the small ones in a paler white too.
    func testWordsAreClearInEveryLight() throws {
        for colours in [[UIColor.white], [.black], [.yellow], [.cyan, .white], [.red, .blue], [.green], [.gray, .black], [.white, .black]] {
            let light = try XCTUnwrap(RoomLight.make(cover(colours)))
            XCTAssertEqual(light.width, RoomLight.side)
            let lightest: Float = seen(light).map { RoomLight.lightness($0.0, $0.1, $0.2) }.max() ?? 1
            XCTAssertGreaterThan(1.05 / (lightest + 0.05), 5.5, "\(colours)")
        }
    }

    /// The cover's own colour in the middle, and nothing left of it at the edges: no seam.
    func testTheLightFadesIntoThePage() throws {
        let points = seen(try XCTUnwrap(RoomLight.make(cover([.red])))), side = RoomLight.side
        let middle = points[side / 2 * side + side / 2]
        XCTAssertGreaterThan(middle.0, 0.35); XCTAssertLessThan(middle.1, 0.1)
        for at in 0..<side {
            let edges: [Int] = [at, (side - 1) * side + at, at * side, at * side + side - 1]
            for edge in edges { XCTAssertLessThan(points[edge].0, 0.07, "a seam at the edge") }
        }
        // The top of the cover lights the top of the page.
        let two = seen(try XCTUnwrap(RoomLight.make(cover([.red, .blue]))))
        XCTAssertGreaterThan(two[side / 3 * side + side / 2].0, two[side / 3 * side + side / 2].2)
        XCTAssertGreaterThan(two[side * 2 / 3 * side + side / 2].2, two[side * 2 / 3 * side + side / 2].0)
    }

    /// Colors that meet stay colors, a yellow never turns olive, and grey stays grey.
    func testTheLightHasNoMud() throws {
        let side = RoomLight.side
        func middle(_ colours: [UIColor]) throws -> (Float, Float, Float) { seen(try XCTUnwrap(RoomLight.make(cover(colours))))[side * 45 / 100 * side + side / 2] }
        let orange = UIColor(red: 0.94, green: 0.45, blue: 0.3, alpha: 1), teal = UIColor(red: 0.07, green: 0.29, blue: 0.3, alpha: 1)
        let pair = try middle([orange, teal])
        XCTAssertGreaterThan(pair.0 - pair.2, 0.12, "orange over teal went grey: \(pair)")
        let gold = try middle([UIColor(red: 1, green: 0.86, blue: 0.5, alpha: 1)])
        XCTAssertGreaterThan(gold.0, gold.1 * 1.2, "olive: \(gold)")
        let grey = try middle([.white, .black])
        XCTAssertLessThan(max(grey.0, grey.1, grey.2) - min(grey.0, grey.1, grey.2), 0.03)
    }

    /// A cream cover gives a pale, warm light, also round a picture in other colors. Cream inside a dark cover changes nothing.
    func testAPaleCoverGivesAPaleLight() throws {
        let side = RoomLight.side, cream = UIColor(red: 0.95, green: 0.92, blue: 0.85, alpha: 1), pink = UIColor(red: 0.85, green: 0.62, blue: 0.62, alpha: 1)
        func framed(_ round: UIColor, _ inside: UIColor) -> CGImage {
            UIGraphicsImageRenderer(size: CGSize(width: 90, height: 90)).image { c in
                round.setFill(); c.fill(CGRect(x: 0, y: 0, width: 90, height: 90))
                inside.setFill(); c.fill(CGRect(x: 25, y: 25, width: 40, height: 40))
            }.cgImage!
        }
        for art in [cover([cream]), framed(cream, pink)] {
            let edge = seen(try XCTUnwrap(RoomLight.make(art)))[(side - RoomLight.cover) / 2 * side + side / 2]
            XCTAssertGreaterThan(edge.0, edge.2 + 0.01, "not warm: \(edge)"); XCTAssertLessThan(edge.0 - edge.2, 0.14, "brown: \(edge)")
        }
        let teal = UIColor(red: 0.07, green: 0.29, blue: 0.3, alpha: 1)
        let low = seen(try XCTUnwrap(RoomLight.make(framed(teal, cream))))[side * 70 / 100 * side + side / 2]
        XCTAssertGreaterThan(low.2, low.0, "cream took the teal's place: \(low)")
    }

    func testTheNumberStandsOverItsMark() {
        XCTAssertEqual(SpeedTicks.number(0.43, width: 340), 0.43 * 340, accuracy: 0.01)
        XCTAssertEqual(SpeedTicks.number(0, width: 340), 28); XCTAssertEqual(SpeedTicks.number(1, width: 340), 312)
    }

    /// A share of the page like 212.22 points never came to rest, and the app stood still.
    func testHomesCoverIsAWholeNumberOfPoints() {
        for width in [288, 343, 361, 361.5, 370, 398, 408, 700.25] as [CGFloat] {
            let side = CoverBeside.side(width)
            XCTAssertEqual(side, side.rounded()); XCTAssertLessThan(side, width * 0.6)
        }
    }

    /// Every preset right over its own button, whichever you keep, and a drag lands where the finger is.
    func testEachPresetStandsOverItsButton() {
        let rows: [[Double]] = [SpeedChoice.usual, [1.25], [0.25, 2], [0.85, 1, 1.15, 1.3], [0.5, 0.6, 0.7, 0.8, 0.9, 1, 1.1, 1.2]]
        for row in rows {
            let scale = SpeedScale(presets: row), wide: CGFloat = 300
            for (i, speed) in row.enumerated() {
                let middle = (CGFloat(i) + 0.5) / CGFloat(row.count)
                XCTAssertEqual(scale.place(speed), middle, accuracy: 0.0001, "\(row) \(speed)")
                XCTAssertEqual(scale.speed(at: middle), speed, accuracy: 0.0001)
                XCTAssertTrue(scale.lines.contains { $0.long && abs($0.at - middle) < 0.0001 }, "no long line over \(speed)")
                XCTAssertEqual(scale.dragged(from: row[0], along: (middle - scale.place(row[0])) * wide, width: wide), speed, accuracy: 0.001)
            }
            XCTAssertEqual(scale.lines.filter(\.long).count, row.count)
            XCTAssertEqual(scale.lines.first?.at, 0); XCTAssertEqual(scale.lines.last?.at, 1)
            XCTAssertEqual(scale.dragged(from: 1, along: 900, width: wide), 2, accuracy: 0.001)
            XCTAssertEqual(scale.dragged(from: 1, along: -900, width: wide), 0.25, accuracy: 0.001)
            // Always faster to the right.
            let places = stride(from: 0.25, through: 2, by: 0.05).map { scale.place($0) }
            XCTAssertEqual(places, places.sorted())
        }
        // Two with one speed, one of them with reverb.
        XCTAssertEqual(SpeedScale(presets: [0.8, 0.8, 1]).place(0.8), 0.5 / 3, accuracy: 0.0001)
    }

    func testTheRulerGoesWithTheFinger() {
        let plain = SpeedScale()
        XCTAssertEqual(plain.place(0.25), 0); XCTAssertEqual(plain.place(2), 1)
        XCTAssertEqual(plain.place(9), 1)
        let wide: CGFloat = 345
        XCTAssertEqual(plain.dragged(from: 1, along: 0, width: wide), 1, accuracy: 0.001)
        // The mark stays under the finger, on a line.
        for to in [0.25, 0.8, 1.15, 1.5, 2] {
            let along = (plain.place(to) - plain.place(1)) * wide
            XCTAssertEqual(plain.dragged(from: 1, along: along, width: wide), to, accuracy: 0.001)
        }
        XCTAssertEqual(plain.dragged(from: 1, along: 900, width: wide), 2, accuracy: 0.001)
        XCTAssertEqual(plain.dragged(from: 1, along: -900, width: wide), 0.25, accuracy: 0.001)
        XCTAssertEqual(plain.dragged(from: 1, along: 3, width: wide), 1, accuracy: 0.001, "a shaky tap changes nothing")
    }
}
