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

    func testTheNumberStandsUnderItsMark() {
        XCTAssertEqual(SpeedTicks.number(0.43, width: 340), 0.43 * 340, accuracy: 0.01)
        XCTAssertEqual(SpeedTicks.number(0, width: 340), 50); XCTAssertEqual(SpeedTicks.number(1, width: 340), 290)
    }

    /// A share of the page like 212.22 points never came to rest, and the app stood still.
    func testHomesCoverIsAWholeNumberOfPoints() {
        for width in [288, 343, 361, 361.5, 370, 398, 408, 700.25] as [CGFloat] {
            let side = CoverBeside.side(width)
            XCTAssertEqual(side, side.rounded()); XCTAssertLessThan(side, width * 0.6)
        }
    }

    func testTheRulerGoesWithTheFinger() {
        XCTAssertEqual(SpeedTicks.place(0.25), 0); XCTAssertEqual(SpeedTicks.place(2), 1)
        XCTAssertEqual(SpeedTicks.place(9), 1)
        let wide: CGFloat = 345
        XCTAssertEqual(SpeedTicks.dragged(from: 1, along: 0, width: wide), 1, accuracy: 0.001)
        // The mark stays under the finger, on a line.
        for to in [0.25, 0.8, 1.15, 1.5, 2] {
            let along = (SpeedTicks.place(to) - SpeedTicks.place(1)) * wide
            XCTAssertEqual(SpeedTicks.dragged(from: 1, along: along, width: wide), to, accuracy: 0.001)
        }
        XCTAssertEqual(SpeedTicks.dragged(from: 1, along: 900, width: wide), 2, accuracy: 0.001)
        XCTAssertEqual(SpeedTicks.dragged(from: 1, along: -900, width: wide), 0.25, accuracy: 0.001)
        XCTAssertEqual(SpeedTicks.dragged(from: 1, along: 3, width: wide), 1, accuracy: 0.001, "a shaky tap changes nothing")
    }
}
