import XCTest
@testable import Spotifast

final class OwnSoundsTests: XCTestCase {
    private let a: [Double] = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10]

    func testReadySoundsAreAllDifferentAndGentle() {
        let all = AppModel.eqPresets
        XCTAssertEqual(all.count, 23)
        XCTAssertEqual(Set(all.map(\.name)).count, all.count)
        XCTAssertEqual(Set(all.map { "\($0.gains)" }).count, all.count, "two sound the same")
        for one in all {
            XCTAssertEqual(one.gains.count, 10, one.name)
            XCTAssertTrue(one.gains.allSatisfy { abs($0) <= 6 }, one.name)
        }
    }

    func testSavingRenamingAndDeleting() {
        var own = OwnSounds()
        XCTAssertNil(own.save(a, as: "   "))
        XCTAssertNil(own.save([1, 2], as: "Short"))
        XCTAssertEqual(own.save(a, as: "  Car ")?.name, "Car")
        own.save(a.reversed(), as: "Headphones")
        own.save(a.map { $0 * 3 }, as: "car")
        XCTAssertEqual(own.all.map(\.name), ["car", "Headphones"], "a name used before is replaced, in its place")
        XCTAssertEqual(own.all[0].gains.last, 12, "no louder than the bands go")
        XCTAssertFalse(own.rename("car", to: "HEADPHONES"), "never over another one")
        XCTAssertTrue(own.rename("car", to: "Car"))
        let gone = own.remove("Car")
        XCTAssertEqual(own.all.map(\.name), ["Headphones"])
        own.putBack(gone!.sound, at: gone!.at)
        XCTAssertEqual(own.all.map(\.name), ["Car", "Headphones"])
        own.putBack(gone!.sound, at: 0)
        XCTAssertEqual(own.all.count, 2, "Undo twice adds nothing")
        XCTAssertLessThanOrEqual(OwnSounds.clean(String(repeating: "long ", count: 20)).count, OwnSounds.longest)
    }

    func testTheOfferedNameIsFree() {
        var own = OwnSounds()
        XCTAssertEqual(own.freeName, "My sound")
        own.save(a, as: "my sound")
        XCTAssertEqual(own.freeName, "My sound 2")
    }

    func testKeptBetweenStarts() throws {
        var own = OwnSounds()
        own.save(a, as: "Car")
        let back = try JSONDecoder().decode(OwnSounds.self, from: JSONEncoder().encode(own))
        XCTAssertEqual(back, own)
    }

    /// The words stop at their first and last line, wherever the song is.
    func testLyricsStopAtTheirEnds() {
        for line in [CGFloat(0), 300, 900] {
            XCTAssertEqual(GlideLyrics.held(-5000, at: line, last: 900), line - 900)
            XCTAssertEqual(GlideLyrics.held(5000, at: line, last: 900), line)
            XCTAssertEqual(GlideLyrics.held(-5000, at: line, last: 900, give: 28), line - 928)
        }
        XCTAssertEqual(GlideLyrics.held(-100, at: 300, last: 900), -100, "between them it follows the finger")
        XCTAssertEqual(GlideLyrics.held(40, at: 0, last: 0), 0, "one line stays put")
    }

    /// The last row at the bottom, or the top of a page that fits.
    func testWhereAPageEnds() {
        XCTAssertEqual(ScrollEnds.end(content: 2000, page: 800, top: 50, bottom: 90), 1290)
        XCTAssertEqual(ScrollEnds.end(content: 300, page: 800, top: 50, bottom: 90), -50)
        XCTAssertEqual(ScrollEnds.stop(content: 300, page: 800, top: 50, bottom: 90), -50 + ScrollEnds.give)
    }
}
