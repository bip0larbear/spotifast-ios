import XCTest
@testable import Spotifast

/// Finishing what's typed, your own music in Search, the bar that shrinks,
/// and an artist's newest record.
final class SearchHelpTests: XCTestCase {
    private func song(_ name: String, _ artist: String) -> Track {
        Track(uri: "spotify:track:\(name)\(artist)", name: name, artists: artist, album: "", durationMs: 1, cover: nil)
    }

    func testSuggestionsFinishWhatIsTyped() {
        var found = SearchResults()
        found.artists = [MusicItem(id: "1", kind: .artist, name: "Beyoncé", subtitle: "", cover: nil)]
        found.tracks = [song("Beyond (feat. Somebody) - Remastered 2011", "Leon, Else"), song("Other", "Beyoncé")]
        XCTAssertEqual(SearchHints.find("beyo", in: found, recents: ["beyond the sea"]), ["beyond the sea", "Beyoncé", "Beyond Leon", "Beyoncé Other"])
        XCTAssertEqual(SearchHints.find("BEYONCE", in: found), ["Beyoncé Other"], "what is typed already is no suggestion")
        XCTAssertEqual(SearchHints.find("b", in: found), [])
        XCTAssertEqual(SearchHints.short("(I Can't) Go"), "(I Can't) Go")
    }

    func testYourOwnMusicIsFoundByAnyWords() {
        let yours = LibrarySearch([[song("Café Night", "Zoë"), song("Night Bus", "Ann")], [song("Café Night", "Zoë")]])
        XCTAssertEqual(yours.songs("night").count, 2, "a song in two lists is one song")
        XCTAssertEqual(yours.songs("zoe cafe").map(\.name), ["Café Night"])
        XCTAssertEqual(yours.songs("  ").count, 0)
        let list = MusicItem(id: "1", kind: .playlist, name: "Gym Mix", subtitle: "Playlist · Somebody", cover: nil)
        XCTAssertEqual(LibrarySearch.items("mix", in: [list]), [list])
        XCTAssertEqual(LibrarySearch.items("playlist", in: [list]), [], "not by the word under its name")
    }

    func testTheBarFoldsOnTheWayDownOnly() {
        var rule = FoldRule()
        func go(_ y: CGFloat) -> Bool? { rule.moved(to: y, top: -100, end: 1000) }
        XCTAssertNil(go(0))
        XCTAssertNil(go(20), "a little is nothing")
        XCTAssertEqual(go(60), true)
        XCTAssertNil(go(40))
        XCTAssertNil(go(10), "on the way up it stays small")
        XCTAssertEqual(go(400), true)
        XCTAssertEqual(go(1000), true)
        XCTAssertNotEqual(go(1028), false); XCTAssertNotEqual(go(1000), false, "the end springing back is not reading up")
        XCTAssertEqual(go(-100), false, "the top always shows the tabs")
    }

    func testTheNewestRecordIsTheirOwn() {
        func album(_ id: String, _ day: String?) -> MusicItem { MusicItem(id: id, kind: .album, name: id, subtitle: "", cover: nil, released: day) }
        let shelves = [ArtistShelves.Shelf(name: "Albums", items: [album("a", "2024-03"), album("b", "2023-01-01")]),
                       ArtistShelves.Shelf(name: "Singles and EPs", items: [album("c", "2024-03-09"), album("d", nil)]),
                       ArtistShelves.Shelf(name: "Appears On", items: [album("e", "2026-01-01")])]
        XCTAssertEqual(ArtistShelves.latest(shelves)?.id, "c")
        XCTAssertNil(ArtistShelves.latest([shelves[2]]))
    }

    func testCreditsAreReadInTheirGroups() throws {
        let read = try XCTUnwrap(SongCredits(json: Demo.credits))
        XCTAssertEqual(read.groups.map(\.title), ["Performers", "Writers", "Producers"])
        XCTAssertEqual(read.groups[0].people[0].artist, "demoartist1")
        XCTAssertEqual(read.groups[0].people[1].roles, "Bass, Drums")
        XCTAssertNil(read.groups[0].people[1].artist)
        XCTAssertEqual(read.groups[1].people[0].initials, "SW")
        XCTAssertNil(SongCredits(json: "{}")); XCTAssertNil(SongCredits(json: "no"))
    }

    func testANewWayForLongTitlesAndTheBarTravelWithATheme() {
        var spec = ThemeSpec(from: .midnight, id: "x", name: "x")
        XCTAssertEqual(spec.theme()?.barFolds, false); XCTAssertEqual(spec.theme()?.titleLaps, false)
        spec.barFolds = true; spec.titleLaps = true; spec.playerGrows = true
        guard let look = spec.theme() else { return XCTFail("no theme") }
        XCTAssertTrue(look.barFolds && look.titleLaps && look.playerGrows)
        let back = ThemeSpec(from: look, id: "y", name: "y")
        XCTAssertEqual(back.barFolds, true); XCTAssertEqual(back.titleLaps, true); XCTAssertEqual(back.playerGrows, true)
    }
}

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

    /// Search's first page: each name once, the latest first, only the first artist of a song.
    func testWhoseItIsIsSaidOnce() {
        func says(_ kind: MusicItem.Kind, _ subtitle: String) -> String { MusicItem(id: "1", kind: kind, name: "x", subtitle: subtitle, cover: nil).by }
        XCTAssertEqual(says(.playlist, "Playlist · Somebody"), "Somebody")
        XCTAssertEqual(says(.album, "Album · Playlist · Two"), "Playlist · Two")
        XCTAssertEqual(says(.artist, "Artist"), "")
        XCTAssertEqual(says(.liked, "Playlist"), "Playlist")
    }

    func testSearchStartsWithTheArtistsYouPlayed() {
        func by(_ artists: String) -> Track { Track(uri: "spotify:track:\(artists)", name: "x", artists: artists, album: "", durationMs: 1, cover: nil) }
        XCTAssertEqual(SearchView.artists(in: [by("B, A"), by("A"), by("b"), by(""), by(String(repeating: "long ", count: 8)), by("C")]), ["B", "A", "C"])
        XCTAssertEqual(SearchView.artists(in: (0..<30).map { by("Artist \($0)") }).count, 10)
    }

    /// A preset called by its number doesn't say it twice.
    func testAPresetNamedByItsNumber() {
        for (name, speed, twice) in [("0.8×", 0.8, true), ("1x", 1, true), ("1,25", 1.25, true), ("Gym", 1.25, false), ("2×", 1.5, false)] {
            XCTAssertEqual(SpeedPreset(name: name, speed: speed, reverb: false).namedByNumber, twice, name)
        }
    }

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
