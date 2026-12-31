import XCTest
@testable import Spotifast

final class QueueSpotTests: XCTestCase {
    private func song(_ uri: String) -> Track { Track(uri: uri, name: uri, artists: "", album: "", durationMs: 1000, cover: nil) }

    func testARowKeepsItsNameWhenItMoves() {
        var queue = ["a", "b", "c", "d"].map(song)
        let before = QueueSpot.all(queue)
        queue.move(fromOffsets: [1], toOffset: 4)
        let after = QueueSpot.all(queue)
        XCTAssertEqual(after.map(\.id), ["a", "c", "d", "b"])
        XCTAssertEqual(after.map(\.at), [0, 1, 2, 3])
        XCTAssertEqual(Set(before.map(\.id)), Set(after.map(\.id)))
    }

    func testTheSameSongTwiceIsTwoRows() {
        let ids = QueueSpot.all(["a", "b", "a", "a"].map(song)).map(\.id)
        XCTAssertEqual(Set(ids).count, 4)
    }
}
