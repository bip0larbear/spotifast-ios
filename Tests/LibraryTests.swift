import XCTest
@testable import Spotifast

/// Library's Recents order, and what an album's page says at its foot.
final class LibraryTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suite = "LibraryTests"

    override func setUp() {
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDown() { defaults.removePersistentDomain(forName: suite) }

    private func item(_ id: String) -> MusicItem { MusicItem(id: id, kind: .playlist, name: id, subtitle: "", cover: nil) }

    func testTheLastPlayedComesFirstAndTheRestKeepTheirOrder() {
        let items = ["a", "b", "c", "d"].map(item)
        XCTAssertEqual(LibraryRecents.sorted(items, in: defaults).map(\.id), ["a", "b", "c", "d"])
        LibraryRecents.opened("c", at: Date(timeIntervalSince1970: 10), in: defaults)
        LibraryRecents.opened("d", at: Date(timeIntervalSince1970: 20), in: defaults)
        XCTAssertEqual(LibraryRecents.sorted(items, in: defaults).map(\.id), ["d", "c", "a", "b"])
        LibraryRecents.opened("c", at: Date(timeIntervalSince1970: 30), in: defaults)
        XCTAssertEqual(LibraryRecents.sorted(items, in: defaults).map(\.id), ["c", "d", "a", "b"])
    }

    func testOnlySoManyAreKept() {
        for n in 0..<(LibraryRecents.limit + 5) { LibraryRecents.opened("\(n)", at: Date(timeIntervalSince1970: Double(n)), in: defaults) }
        let kept = defaults.dictionary(forKey: LibraryRecents.key) ?? [:]
        XCTAssertEqual(kept.count, LibraryRecents.limit)
        XCTAssertNil(kept["0"])
        XCTAssertNotNil(kept["\(LibraryRecents.limit + 4)"])
    }

    func testAReleaseDateIsAsExactAsSpotifyHasIt() {
        let us = Locale(identifier: "en_US")
        XCTAssertEqual(PageInfo.date("2024-03-03", precision: "day", locale: us), "March 3, 2024")
        XCTAssertEqual(PageInfo.date("1981-12", precision: "month", locale: us), "December 1981")
        XCTAssertEqual(PageInfo.date("1981", precision: "year", locale: us), "1981")
        XCTAssertNil(PageInfo.date("", precision: nil, locale: us))
    }

    func testTheRightsLinesCarryTheirSignOnce() {
        let lines = PageInfo.rights([["text": "2024 Label", "type": "C"], ["text": "(P) 2024 Label", "type": "P"],
                                     ["text": "© 2024 Label", "type": "C"], ["text": " ", "type": "C"]])
        XCTAssertEqual(lines, ["© 2024 Label", "℗ 2024 Label"])
    }

    func testTheTopResultIsWhatWasTyped() {
        func thing(_ name: String, _ kind: MusicItem.Kind) -> MusicItem { MusicItem(id: name, kind: kind, name: name, subtitle: "", cover: nil) }
        func song(_ name: String) -> Track { Track(uri: "spotify:track:\(name)", name: name, artists: "", album: "", durationMs: 1, cover: nil) }
        var found = SearchResults()
        XCTAssertNil(SearchTop.best("x", in: found))
        found.playlists = [thing("Mix", .playlist)]
        XCTAssertEqual(SearchTop.best("x", in: found), .item(found.playlists[0]))
        found.tracks = [song("Halo"), song("Other")]
        found.artists = [thing("Beyonce Fans", .artist), thing("Beyoncé", .artist)]
        XCTAssertEqual(SearchTop.best("beyonce ", in: found), .item(found.artists[1]), "the artist typed, accent or not")
        XCTAssertEqual(SearchTop.best("halo", in: found), .song(found.tracks[0]))
        XCTAssertEqual(SearchTop.best("hal", in: found), .song(found.tracks[0]))
        XCTAssertNil(SearchTop.best("  ", in: found))
    }

    func testASongKnowsItsDiscAndWhetherItIsExplicit() {
        let song: Json.Dict = ["uri": "spotify:track:1", "name": "One", "explicit": true, "disc_number": 2]
        XCTAssertEqual(Json.track(song)?.explicit, true)
        XCTAssertEqual(Json.track(song)?.disc, 2)
        // Not marked: nothing kept, so a list from an older build reads the same.
        XCTAssertNil(Json.track(["uri": "spotify:track:1", "name": "One", "explicit": false])?.explicit)
    }

    func testASongKeptByAnOlderBuildStillOpens() throws {
        let old = #"{"uri":"spotify:track:1","name":"One","artists":"A","album":"B","durationMs":1000}"#
        let track = try JSONDecoder().decode(Track.self, from: Data(old.utf8))
        XCTAssertNil(track.explicit)
        XCTAssertNil(track.disc)
    }
}
