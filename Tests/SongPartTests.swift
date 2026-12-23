import XCTest
@testable import Spotifast

/// "Repeat a part" and the lines picked to share.
final class SongPartTests: XCTestCase {
    private let total = 200_000.0

    func testItStartsWhereTheSongIs() {
        let part = SongPart.start(uri: "a", at: 60_000, total: total)
        XCTAssertEqual([part.from, part.to], [60_000, 75_000])
        let late = SongPart.start(uri: "a", at: 199_000, total: total)
        XCTAssertEqual([late.from, late.to], [total - SongPart.tail - SongPart.shortest, total - SongPart.tail], "it stays inside the song")
        XCTAssertFalse(SongPart.fits(3000)); XCTAssertTrue(SongPart.fits(total))
    }

    /// Whatever is typed in, the part is never too short, turned round or past the song.
    func testTheEndsPushEachOther() {
        var part = SongPart(uri: "a", from: 60_000, to: 75_000)
        part.set(from: 80_000, total: total)
        XCTAssertEqual([part.from, part.to], [80_000, 82_000])
        part.set(to: 50_000, total: total)
        XCTAssertEqual([part.from, part.to], [48_000, 50_000])
        for ms in stride(from: -10_000.0, through: 220_000, by: 7_300) {
            for first in [true, false] {
                if first { part.set(from: ms, total: total) } else { part.set(to: ms, total: total) }
                XCTAssertGreaterThanOrEqual(part.from, 0)
                XCTAssertGreaterThanOrEqual(part.to - part.from, SongPart.shortest)
                XCTAssertLessThanOrEqual(part.to, total - SongPart.tail)
            }
        }
    }

    /// Start and end: never too short, never past the song, and the song's own end means none.
    func testAPickedStartAndEnd() {
        var trim = SongTrim()
        XCTAssertTrue(trim.isWhole)
        trim.set(from: 12_000, total: total); trim.set(to: 150_000, total: total)
        XCTAssertEqual(trim, SongTrim(from: 12_000, to: 150_000))
        trim.set(from: 149_000, total: total)
        XCTAssertEqual(trim.from, 145_000)
        trim.set(to: 10_000, total: total)
        XCTAssertEqual(trim.to, 150_000)
        trim.set(to: 199_500, total: total)
        XCTAssertNil(trim.to)
        trim.set(from: -5, total: total)
        XCTAssertTrue(trim.isWhole)
    }

    /// It ends when played to, not when you move past it; Play after it starts over.
    func testAPickedEndIsPassedOnce() {
        let trim = SongTrim(from: 12_000, to: 150_000)
        XCTAssertTrue(trim.passed(from: 149_900, to: 150_020))
        XCTAssertFalse(trim.passed(from: 150_020, to: 150_140))
        XCTAssertFalse(trim.passed(from: 170_000, to: 170_120))
        XCTAssertFalse(SongTrim(from: 12_000, to: nil).passed(from: 0, to: 200_000))
        XCTAssertEqual(trim.start(at: 0), 12_000)
        XCTAssertEqual(trim.start(at: 150_100), 12_000)
        XCTAssertEqual(trim.start(at: 70_000), 70_000)
        XCTAssertEqual(trim.start(at: 170_000), 170_000)
    }

    @MainActor func testLinesPickedStayTogether() {
        func tap(_ n: Int, _ r: ClosedRange<Int>) -> ClosedRange<Int> { LyricsShareView.tap(n, in: r) }
        XCTAssertEqual(tap(4, 3...3), 3...4)
        XCTAssertEqual(tap(2, 3...4), 2...4)
        XCTAssertEqual(tap(9, 3...4), 9...9, "far away starts again there")
        XCTAssertEqual(tap(3, 3...5), 4...5)
        XCTAssertEqual(tap(5, 3...5), 3...4)
        XCTAssertEqual(tap(3, 3...3), 3...3, "one line always stays")
        XCTAssertEqual(tap(8, 3...7), 8...8, "no more than \(LyricsShareView.most)")
    }
}
