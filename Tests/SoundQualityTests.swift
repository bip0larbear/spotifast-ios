import XCTest
@testable import Spotifast

/// The sound quality picked in Settings, and what Automatic makes of a weak signal.
final class SoundQualityTests: XCTestCase {
    func testAPickedQualityIsKeptWhateverTheSignal() {
        let sizes: [SoundQuality: UInt32] = [.veryHigh: 320, .high: 160, .normal: 96]
        for (quality, kbps) in sizes {
            XCTAssertEqual(quality.kbps(weak: false, savesData: false), kbps)
            XCTAssertEqual(quality.kbps(weak: true, savesData: true), kbps)
        }
    }

    func testAutomaticStepsDownOnlyWhenItHelps() {
        XCTAssertEqual(SoundQuality.automatic.kbps(weak: false, savesData: false), 320)
        XCTAssertEqual(SoundQuality.automatic.kbps(weak: true, savesData: false), 160)
        XCTAssertEqual(SoundQuality.automatic.kbps(weak: false, savesData: true), 160)
    }

    func testNothingPickedIsTheBest() {
        let store = UserDefaults(suiteName: "quality-\(UUID().uuidString)")!
        XCTAssertEqual(SoundQuality.saved(SoundQuality.wifiKey, in: store), .veryHigh)
        store.set("160", forKey: SoundQuality.cellularKey)
        XCTAssertEqual(SoundQuality.saved(SoundQuality.cellularKey, in: store), .high)
        XCTAssertEqual(SoundQuality.saved(SoundQuality.wifiKey, in: store), .veryHigh)
    }

    /// At the edge of the Wi-Fi: back and forth changes nothing, one that lasts does.
    func testOnlyAConnectionThatLastsChangesTheQuality() {
        let now = Date()
        var c = SettledConnection()
        XCTAssertTrue(c.heard(pays: false, saves: false, now: now), "the first one counts at once")
        for i in 0..<5 {
            XCTAssertFalse(c.heard(pays: i % 2 == 0, saves: false, now: now.addingTimeInterval(Double(i) * 3)))
            XCTAssertFalse(c.settle(now: now.addingTimeInterval(Double(i) * 3 + 2)))
            XCTAssertFalse(c.pays)
        }
        XCTAssertFalse(c.settle(now: now.addingTimeInterval(21)))
        XCTAssertTrue(c.settle(now: now.addingTimeInterval(23)))
        XCTAssertTrue(c.pays)
        XCTAssertFalse(c.settle(now: now.addingTimeInterval(60)), "told once")
    }

    func testAPauseToldLateDoesNotStopTheMusic() {
        let now = Date()
        XCTAssertTrue(LatePause.ignore(userPaused: false, playAskedAt: now.addingTimeInterval(-0.3), now: now))
        XCTAssertFalse(LatePause.ignore(userPaused: true, playAskedAt: now.addingTimeInterval(-0.3), now: now), "a real pause")
        XCTAssertFalse(LatePause.ignore(userPaused: false, playAskedAt: now.addingTimeInterval(-30), now: now))
    }

    /// What Spotify never allows is asked for again a week later, not on every page.
    func testARefusalIsRemembered() {
        let store = UserDefaults(suiteName: "refused-test")!
        store.removePersistentDomain(forName: "refused-test")
        let now = Date()
        Refused.note("x", WebError.failed("Spotify is having trouble right now."), now: now, in: store)
        XCTAssertTrue(Refused.mayAsk("x", now: now, in: store), "a passing trouble isn't a no")
        Refused.note("x", WebError.failed(WebError.notAllowed + " Forbidden"), now: now, in: store)
        XCTAssertFalse(Refused.mayAsk("x", now: now.addingTimeInterval(3600), in: store))
        XCTAssertTrue(Refused.mayAsk("x", now: now.addingTimeInterval(8 * 86400), in: store))
    }

    /// One hold-up isn't a weak signal; two close together are.
    func testAWeakSignalTakesTwoSignsAndIsForgotten() {
        let now = Date()
        var signal = SignalNote()
        signal.started(after: 1, now: now)
        signal.started(after: 8, now: now)
        XCTAssertFalse(signal.isWeak(now: now), "one slow song halved the quality")
        signal.ranDry(now: now.addingTimeInterval(1200))
        XCTAssertFalse(signal.isWeak(now: now.addingTimeInterval(1200)), "two far apart")
        let weak = now.addingTimeInterval(1300)
        signal.ranDry(now: weak)
        XCTAssertTrue(signal.isWeak(now: weak))
        XCTAssertFalse(signal.recovered(now: weak.addingTimeInterval(60)))
        XCTAssertTrue(signal.recovered(now: weak.addingTimeInterval(301)))
        XCTAssertFalse(signal.recovered(now: weak.addingTimeInterval(302)), "told once")
        signal.ranDry(now: weak.addingTimeInterval(400)); signal.ranDry(now: weak.addingTimeInterval(410))
        signal.connectionChanged()
        XCTAssertFalse(signal.isWeak(now: weak.addingTimeInterval(411)))
    }

    /// Going between Wi-Fi and cellular holds the sound up; that's the move.
    func testAMoveBetweenNetworksIsNotAWeakSignal() {
        let now = Date()
        var signal = SignalNote()
        for i in 0..<6 {
            let at = now.addingTimeInterval(Double(i) * 20)
            signal.connectionMoved(now: at)
            signal.ranDry(now: at.addingTimeInterval(9))
            XCTAssertFalse(signal.isWeak(now: at.addingTimeInterval(9)))
        }
        XCTAssertNotEqual(GapCause.name(now: now, outputChanged: nil, offlineSince: nil, reconnecting: false, movedAt: now), GapCause.tooSlow)
        XCTAssertEqual(GapCause.name(now: now, outputChanged: nil, offlineSince: nil, reconnecting: false, movedAt: now.addingTimeInterval(-60)), GapCause.tooSlow)
    }

    func testOnePressCountsOnce() {
        let now = Date()
        var press = OnePress()
        XCTAssertTrue(press.counts(now: now))
        XCTAssertFalse(press.counts(now: now.addingTimeInterval(0.1)), "pause and play from one press")
        XCTAssertFalse(press.counts(now: now.addingTimeInterval(0.6)))
        XCTAssertTrue(press.counts(now: now.addingTimeInterval(1)), "a press of its own")
    }

    func testAPauseNobodyAskedForIsUndoneOnce() {
        let now = Date()
        XCTAssertTrue(OwnPause.playsOn(userPaused: false, playing: true, lastTime: .distantPast, now: now))
        XCTAssertFalse(OwnPause.playsOn(userPaused: true, playing: true, lastTime: .distantPast, now: now), "you paused it")
        XCTAssertFalse(OwnPause.playsOn(userPaused: false, playing: false, lastTime: .distantPast, now: now), "it wasn't playing")
        XCTAssertFalse(OwnPause.playsOn(userPaused: false, playing: true, lastTime: now.addingTimeInterval(-3), now: now), "over and over")
    }
}

/// Queued songs going along to another device.
final class QueueAlongTests: XCTestCase {
    private let songs = (1...19).map { Track(uri: "spotify:track:\($0)", name: "", artists: "", album: "", durationMs: 0, cover: nil) }

    /// A pause as the car connects isn't another device taking over.
    func testTheQueueOnlyGoesToADeviceThatPlays() {
        func there(_ name: String, playing: Bool) -> RemotePlayback {
            RemotePlayback(device: SpotifyDevice(id: "1", name: name, type: "Computer", active: true), track: songs[0], progressMs: 0, playing: playing, context: nil)
        }
        XCTAssertTrue(AppModel.takesQueue(there("Desk", playing: true), playingHere: false))
        XCTAssertFalse(AppModel.takesQueue(there("Desk", playing: false), playingHere: false))
        XCTAssertFalse(AppModel.takesQueue(there("Desk", playing: true), playingHere: true))
        XCTAssertFalse(AppModel.takesQueue(there("Spotifast", playing: true), playingHere: false))
    }

    @MainActor func testADeviceNotReadyIsWaitedForThenLeftAlone() async {
        var asked: [String] = [], waited: [Double] = []
        // Ready at the third try: every song once, in order.
        var no = 2
        var sent = await SpotifyAPI.oneByOne(songs, pause: { waited.append($0) }) { song in
            if no > 0 { no -= 1; throw WebError.noDevice }
            asked.append(song.uri)
        }
        XCTAssertEqual(sent, 19); XCTAssertEqual(asked, songs.map(\.uri)); XCTAssertEqual(waited, [1, 2])
        // Never ready: four requests, not one for every song.
        var tries = 0
        sent = await SpotifyAPI.oneByOne(songs, pause: { _ in }) { _ in tries += 1; throw WebError.noDevice }
        XCTAssertEqual(sent, 0); XCTAssertEqual(tries, 4)
        // Anything else stops at once: it may have been added.
        tries = 0
        sent = await SpotifyAPI.oneByOne(songs, pause: { _ in }) { _ in tries += 1; if tries == 3 { throw WebError.failed("x") } }
        XCTAssertEqual(sent, 2); XCTAssertEqual(tries, 3)
    }
}

final class CrossfadeTests: XCTestCase {
    private func song(_ name: String, album: String?) -> Track {
        Track(uri: "spotify:track:\(name)", name: name, artists: "", album: "", durationMs: 200_000, cover: nil, albumId: album, artistId: nil)
    }

    func testAnAlbumPlaysStraightThrough() {
        XCTAssertFalse(Crossfade.fits(song("a", album: "x"), then: song("b", album: "x"), shuffled: false))
        XCTAssertTrue(Crossfade.fits(song("a", album: "x"), then: song("b", album: "x"), shuffled: true))
        XCTAssertTrue(Crossfade.fits(song("a", album: "x"), then: song("b", album: "y"), shuffled: false))
        XCTAssertTrue(Crossfade.fits(song("a", album: nil), then: song("b", album: nil), shuffled: false))
    }

    func testItsLengthFitsTheSongAndWhatThePlayerKeeps() {
        XCTAssertEqual(Crossfade.ms(seconds: 6, speed: 1, songMs: 200_000), 6000)
        XCTAssertEqual(Crossfade.ms(seconds: 4, speed: 1.5, songMs: 200_000), 6000)
        XCTAssertEqual(Crossfade.ms(seconds: 8, speed: 2, songMs: 200_000), 9500)
        XCTAssertEqual(Crossfade.ms(seconds: 8, speed: 1, songMs: 12_000), 3000)
        XCTAssertTrue(Crossfade.choices.first == 0, "off comes first")
    }
}
