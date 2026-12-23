import XCTest
@testable import Spotifast

/// The orders a playlist can show in, and what's pinned in Library.
final class ListSortTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suite = "ListSortTests"

    override func setUp() {
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDown() { defaults.removePersistentDomain(forName: suite) }

    private func song(_ name: String, _ artist: String, _ album: String, _ seconds: Int) -> Track {
        Track(uri: "spotify:track:\(name)", name: name, artists: artist, album: album, durationMs: seconds * 1000, cover: nil)
    }

    private lazy var songs = [song("beta", "Zed", "Two", 200), song("Álpha", "ann", "One", 100), song("Gamma", "Ann", "One", 300), song("delta", "Zed", "One", 100)]

    private func names(_ sort: ListSort) -> [String] { sort.apply(songs).map(\.name) }

    func testEveryOrder() {
        XCTAssertEqual(names(.own), ["beta", "Álpha", "Gamma", "delta"])
        XCTAssertEqual(names(.title), ["Álpha", "beta", "delta", "Gamma"], "capitals and accents don't count")
        XCTAssertEqual(names(.artist), ["Álpha", "Gamma", "delta", "beta"], "an artist's songs by album, then as listed")
        XCTAssertEqual(names(.album), ["Álpha", "Gamma", "delta", "beta"])
        XCTAssertEqual(names(.shortest), ["Álpha", "delta", "beta", "Gamma"])
        XCTAssertEqual(names(.longest), ["Gamma", "beta", "Álpha", "delta"])
        XCTAssertEqual(names(.reversed), ["delta", "Gamma", "Álpha", "beta"])
    }

    func testEachListKeepsItsOwnOrder() {
        ListSort.save(.title, for: "a", in: defaults)
        XCTAssertEqual(ListSort.saved("a", in: defaults), .title)
        XCTAssertEqual(ListSort.saved("b", in: defaults), .own)
        ListSort.save(.own, for: "a", in: defaults)
        XCTAssertEqual(ListSort.saved("a", in: defaults), .own)
    }

    func testTheKeptOrderFollowsTheListAndTheSort() {
        let memo = SortMemo()
        XCTAssertEqual(memo.sorted(songs, by: .title).first?.name, "Álpha")
        XCTAssertEqual(memo.sorted(songs, by: .longest).first?.name, "Gamma")
        XCTAssertEqual(memo.sorted(Array(songs.prefix(1)), by: .longest).map(\.name), ["beta"])
        XCTAssertEqual(memo.sorted(songs, by: .own), songs)
    }

    /// Ten thousand songs sort in a blink on a phone.
    func testALongListSortsFast() {
        let many = (0..<10_000).map { song("Song \($0 * 7919 % 10_000)", "Artist \($0 % 300)", "Album \($0 % 900)", $0 % 400) }
        let start = Date()
        XCTAssertEqual(ListSort.artist.apply(many).count, many.count)
        XCTAssertLessThan(Date().timeIntervalSince(start), 1.5)
    }

    @MainActor func testPinsComeFirstTheLastPinnedOnTop() {
        let pins = Pins(defaults: defaults)
        let items = ["a", "b", "c", "d"].map { MusicItem(id: $0, kind: .playlist, name: $0, subtitle: "", cover: nil) }
        XCTAssertEqual(pins.first(items), items)
        pins.toggle(items[1]); pins.toggle(items[3])
        XCTAssertEqual(pins.first(items).map(\.id), ["d", "b", "a", "c"])
        XCTAssertEqual(Pins(defaults: defaults).first(items).map(\.id), ["d", "b", "a", "c"], "kept for next time")
        pins.toggle(items[3])
        XCTAssertEqual(pins.first(items).map(\.id), ["b", "a", "c", "d"])
    }
}
