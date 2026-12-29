import XCTest
@testable import Spotifast

/// History over the queue, and what stays at the top while it's scrolled.
final class QueueInsideTests: XCTestCase {
    private func song(_ n: Int) -> Track {
        Track(uri: "spotify:track:\(n)", name: "Song \(n)", artists: "Artist", album: "Album", durationMs: 200_000, cover: nil)
    }
    private let start = Date(timeIntervalSince1970: 1_000)

    func testHistoryHasWhatPlayedNotWhatWasSkipped() {
        var heard = HeardSongs()
        heard.started(song(1), at: start)
        heard.started(song(2), at: start + 60)
        heard.started(song(3), at: start + 62) // 2 was skipped after two seconds
        heard.started(song(3), at: start + 90) // the same one again, loaded anew
        XCTAssertEqual(heard.songs.map(\.name), ["Song 1", "Song 3"])
        XCTAssertEqual(heard.before(song(3).uri).map(\.name), ["Song 1"], "the song playing is in its own history")
        XCTAssertEqual(heard.before("other").count, 2)
        for n in 10..<200 { heard.started(song(n), at: start + Double(n) * 100) }
        XCTAssertEqual(heard.songs.count, HeardSongs.most)
        XCTAssertEqual(heard.times?.count, HeardSongs.most, "times are kept for songs that are gone")
        XCTAssertEqual(heard.songs.last?.name, "Song 199")
    }

    /// Spotify's own list (newest first) starts it off, once.
    func testHistoryStartsWithSpotifysAndStaysClear() {
        var heard = HeardSongs()
        heard.started(song(1), at: start)
        heard.seed([song(3), song(1), song(2)])
        XCTAssertEqual(heard.songs.map(\.name), ["Song 2", "Song 3", "Song 1"])
        heard.songs = []
        heard.seed([song(3)])
        XCTAssertTrue(heard.songs.isEmpty, "cleared songs came back")
    }

    /// Home: what played here among what Spotify knows of, each once.
    func testHomeHasSongsPlayedHereToo() {
        var heard = HeardSongs()
        heard.started(song(1), at: start)
        heard.started(song(2), at: start + 100)
        heard.started(song(3), at: start + 300)
        let theirs = [song(4), song(1), song(5)]
        let at = [song(4).uri: start + 200, song(1).uri: start - 50, song(5).uri: start - 100]
        XCTAssertEqual(heard.mixed(with: theirs, at: at).map(\.name), ["Song 3", "Song 4", "Song 2", "Song 1", "Song 5"])
        XCTAssertEqual(heard.mixed(with: theirs, at: [:]).map(\.name), ["Song 3", "Song 2", "Song 1", "Song 4", "Song 5"])
        XCTAssertEqual(HeardSongs().mixed(with: theirs, at: at).map(\.name), ["Song 4", "Song 1", "Song 5"])
        XCTAssertEqual(heard.mixed(with: theirs, at: at, most: 2).count, 2)
    }

    /// The title and the artist set off together, lap after lap.
    func testLongLinesGoRoundTogether() {
        let pace = LapPace(), rest = LapPace.rest
        let title = UUID(), artist = UUID()
        pace.laps = [title: 8, artist: 5]
        func wait(after seconds: Double) -> Double { pace.wait(now: pace.start.addingTimeInterval(seconds)) }
        XCTAssertEqual(wait(after: 0), rest, accuracy: 0.001)
        XCTAssertEqual(wait(after: rest + 5), 3 + rest, accuracy: 0.001, "the short one waits for the long one")
        XCTAssertEqual(wait(after: rest + 8), rest, accuracy: 0.001)
        XCTAssertEqual(wait(after: rest + 0.01), 0, accuracy: 0.001, "a moment late still goes along")
        pace.laps[title] = nil
        XCTAssertEqual(wait(after: rest + 5), rest, accuracy: 0.001)
    }

    func testTheHeadingStaysWhileSongsGoUnderIt() {
        let s = QueueSizes(heard: 4, queued: 2)
        XCTAssertEqual(s.home, 44 + 4 * 57)
        XCTAssertEqual(QueuePin.at(s.home, s), QueuePin(), "open, nothing covers the song playing")
        XCTAssertTrue(QueuePin.at(s.home + s.now + 1, s).songs)
        XCTAssertFalse(QueuePin.at(s.home + s.now + 100, s).second)
        XCTAssertTrue(QueuePin.at(s.home + s.now + 60 + 2 * 57, s).second, "past the songs you queued")
        XCTAssertEqual(QueuePin.at(100, s), QueuePin(history: true))
        XCTAssertEqual(QueuePin.at(s.home - 20, s).push, 24, "the song playing pushes History away")
        XCTAssertEqual(QueuePin.at(-30, s), QueuePin(), "pulled past the top")
        XCTAssertEqual(QueueSizes().home, 0)
        // What the list says goes before what was added up.
        var real = s
        real.nowTop = 250; real.secondTop = 500
        XCTAssertEqual(QueuePin.at(250, real), QueuePin())
        XCTAssertTrue(QueuePin.at(500 - 54, real).second)
        XCTAssertEqual([s.nowRow, s.secondRow, QueueSizes().nowRow], [5, 10, 0])
        XCTAssertFalse(QueuePin.at(10, QueueSizes()).history)
    }
}
