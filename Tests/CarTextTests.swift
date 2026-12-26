import MediaPlayer
import XCTest
@testable import Spotifast

/// Everything told to the car, over Bluetooth and CarPlay, and to the lock
/// screen fits the display chosen in Settings.
final class CarTextTests: XCTestCase {
    private let long = CarText.Song(name: "A rather long song name (feat. Somebody Else) - Remastered 2011", speed: "0.85×", reverb: true,
                                    artist: "Somebody, Somebody Else, A Third Somebody", album: "The very long name of an album (Deluxe Edition)")
    private let line = "a piece of the line now", next = "and the piece after it"

    func testEveryFieldFitsEveryDisplay() {
        for width in CarText.widths {
            // As `follows` does it: lyrics come already cut into pieces.
            let sung = PlayerLine.split("I been silly but not about the things you said to me, and to the others as well", room: width)
            for below in PlayerLine.Below.allCases {
                for lyric in [nil, sung[0]] {
                    for after in [nil, sung[1]] {
                        let f = CarText.fields(long, line: lyric, next: after, later: after, below: below, width: width)
                        for text in [f.title, f.artist, f.album] {
                            XCTAssertLessThanOrEqual(PlayerLine.width(text), width, "\(width): \(text)")
                            XCTAssertFalse(text.isEmpty)
                        }
                        if let lyric { XCTAssertEqual(f.title, lyric) }
                    }
                }
            }
            let there = CarText.elsewhere(name: long.name, artist: long.artist, device: "Demo PC", width: width)
            XCTAssertLessThanOrEqual(PlayerLine.width(there.title), width)
            XCTAssertLessThanOrEqual(PlayerLine.width(there.artist), width)
        }
    }

    func testAShortNameStaysAsItIs() {
        let song = CarText.Song(name: "Song", artist: "Artist", album: "Album")
        XCTAssertEqual(CarText.fields(song, line: nil, next: nil, later: nil, below: .song, width: 24), .init(title: "Song", artist: "Artist", album: "Album"))
        XCTAssertEqual(CarText.fields(song, line: line, next: next, later: nil, below: .song, width: 24), .init(title: line, artist: next, album: "Song · Artist"))
        XCTAssertEqual(CarText.fields(song, line: line, next: nil, later: next, below: .lyric, width: 24), .init(title: line, artist: "Song · Artist", album: next))
        XCTAssertEqual(CarText.elsewhere(name: "Song", artist: "Artist", device: "PC", width: 24), .init(title: "Song", artist: "Artist · on PC", album: ""))
    }

    func testWhatGoesFirstWhenItIsTooLong() {
        func title(_ name: String, _ speed: String? = nil, _ reverb: Bool = false) -> String { CarText.title(.init(name: name, speed: speed, reverb: reverb, artist: ""), 24) }
        XCTAssertEqual(title("Short one", "0.85×"), "Short one · 0.85×")
        XCTAssertEqual(title("Short one", "0.85×", true), "Short one · 0.85×")
        XCTAssertEqual(title("A song of twenty lets", "0.85×"), "A song of twenty lets")
        XCTAssertEqual(title("Bohemian Song - Remastered 2011"), "Bohemian Song")
        XCTAssertEqual(title("(No) Song (feat. Somebody Else)"), "(No) Song")
        XCTAssertEqual(title("The one song everybody knows better"), "The one song everybody…")
        XCTAssertEqual(CarText.cut("Donaudampfschifffahrtsgesellschaft", 12), "Donaudampfs…")
    }

    func testTheWidthChosen() {
        XCTAssertEqual(CarText.width(stored: nil), 24)
        XCTAssertEqual(CarText.width(stored: 31), 31)
        XCTAssertEqual(CarText.width(stored: 3), 12)
        XCTAssertEqual(CarText.width(stored: 999), 60)
        XCTAssertEqual(CarText.width(stored: 0), 0)
        let whole = CarText.fields(long, line: nil, next: nil, later: nil, below: .song, width: 0)
        XCTAssertEqual(whole.title, long.name + " · 0.85× + reverb")
        XCTAssertEqual(whole.artist, long.artist)
        XCTAssertEqual(CarText.lyric(0), PlayerLine.fits, "a lyric still comes in pieces")
    }

    /// What really reaches Apple's player, and a new width at once.
    @MainActor func testApplesPlayerGetsTextThatFits() {
        let center = MPNowPlayingInfoCenter.default(), before = center.nowPlayingInfo
        defer { center.nowPlayingInfo = before; UserDefaults.standard.removeObject(forKey: CarText.key) }
        let model = AppModel(sample: ())
        model.title = long.name; model.artist = long.artist; model.albumName = long.album
        for width in [nil, 16, 40] as [Int?] {
            UserDefaults.standard.set(width, forKey: CarText.key)
            model.keepSystemPlayerRight(now: Date().addingTimeInterval(Double(width ?? 1) * 10))
            if width == nil { model.tellSystemAgain() }
            for key in [MPMediaItemPropertyTitle, MPMediaItemPropertyArtist, MPMediaItemPropertyAlbumTitle] {
                let text = center.nowPlayingInfo?[key] as? String ?? ""
                XCTAssertFalse(text.isEmpty)
                XCTAssertLessThanOrEqual(PlayerLine.width(text), width ?? 24, text)
            }
        }
        model.elsewhere = Elsewhere(device: "Demo PC", uri: "spotify:track:x", positionMs: 0, durationMs: 9000, playing: true, at: Date(),
                                    track: nil)
        XCTAssertLessThanOrEqual(PlayerLine.width(center.nowPlayingInfo?[MPMediaItemPropertyArtist] as? String ?? "?"), 40)
    }
}
