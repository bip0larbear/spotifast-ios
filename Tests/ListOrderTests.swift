import XCTest
@testable import Spotifast

/// The moves sent to Spotify must give the order that was on the screen.
final class ListOrderTests: XCTestCase {
    private func list(_ n: Int) -> ListOrder {
        ListOrder((0..<n).map { Track(uri: "\($0)", name: "\($0)", artists: "", album: "", durationMs: 1, cover: nil, albumId: nil, artistId: nil) })
    }

    /// What Spotify does with a move.
    private func spotify(_ start: Int, _ moves: [ListOrder.Move]) -> [String] {
        var songs = (0..<start).map(String.init)
        for m in moves {
            let song = songs.remove(at: m.from)
            songs.insert(song, at: m.to > m.from ? m.to - 1 : m.to)
        }
        return songs
    }

    func testMovesUpAndDown() {
        var order = list(5)
        order.move(from: 0, to: 3)
        XCTAssertEqual(order.tracks.map(\.uri), ["1", "2", "0", "3", "4"])
        order.move(from: 4, to: 0)
        XCTAssertEqual(order.tracks.map(\.uri), ["4", "1", "2", "0", "3"])
        XCTAssertEqual(order.moves.count, 2)
        XCTAssertEqual(spotify(5, order.moves), order.tracks.map(\.uri))
    }

    func testTheSameSongMovedAgainIsOneMoveAndBackIsNone() {
        var order = list(6)
        order.move(from: 1, to: 4)
        order.move(from: 3, to: 6)
        XCTAssertEqual(order.moves, [.init(from: 1, to: 6)])
        order.move(from: 5, to: 1)
        XCTAssertEqual(order.moves, [])
        XCTAssertEqual(order.tracks.map(\.uri), (0..<6).map(String.init))
    }

    func testDroppingInPlaceOrOutsideChangesNothing() {
        var order = list(3)
        for (from, to) in [(1, 1), (1, 2), (7, 0), (0, 9), (-1, 0)] { order.move(from: from, to: to) }
        XCTAssertEqual(order.moves, [])
    }

    func testManyRandomMovesEndTheSameOnSpotify() {
        for _ in 0..<200 {
            var order = list(9)
            for _ in 0..<12 { order.move(from: .random(in: 0..<9), to: .random(in: 0...9)) }
            XCTAssertEqual(spotify(9, order.moves), order.tracks.map(\.uri))
        }
    }
}
