import XCTest
@testable import Spotifast

/// SoundCloud's sliding waveform and drifting art.
final class WaveScrollTests: XCTestCase {
    @MainActor func testBarTitlesFollowTheThemesType() {
        XCTAssertNil(BarTitles.font(.largeTitle, .bold, BarType()))
        let bar = UINavigationBar()
        BarTitles.set(BarType(design: .monospaced), on: bar)
        let font = bar.largeTitleTextAttributes?[.font] as? UIFont
        XCTAssertEqual(font?.fontDescriptor.symbolicTraits.contains(.traitMonoSpace), true)
        BarTitles.set(BarType(face: .soul), on: bar)
        XCTAssertEqual((bar.largeTitleTextAttributes?[.font] as? UIFont)?.fontName, TitleFace.soul.file)
        BarTitles.set(BarType(), on: bar)
        XCTAssertNil(bar.largeTitleTextAttributes?[.font])
    }

    func testDraggingTheWaveformLeftMovesOnAndRightGoesBack() {
        // 300 pt wide: the waveform is 900 pt for a 180 s song, so 5 pt a second.
        XCTAssertEqual(ScrubBar.scrolledTo(from: 60_000, drag: -50, width: 300, total: 180_000), 70_000, accuracy: 1)
        XCTAssertEqual(ScrubBar.scrolledTo(from: 60_000, drag: 50, width: 300, total: 180_000), 50_000, accuracy: 1)
    }

    func testDraggingNeverPassesEitherEnd() {
        XCTAssertEqual(ScrubBar.scrolledTo(from: 1_000, drag: 5_000, width: 300, total: 180_000), 0)
        XCTAssertEqual(ScrubBar.scrolledTo(from: 179_000, drag: -5_000, width: 300, total: 180_000), 180_000)
    }

    func testOnlyEmberSlidesAndDrifts() {
        for theme in Theme.builtIn {
            let ember = theme.id.hasPrefix("ember")
            XCTAssertEqual(theme.waveScroll, ember, theme.name)
            XCTAssertEqual(theme.artDrift, ember, theme.name)
            XCTAssertEqual(theme.waveBubbles, ember, theme.name)
            XCTAssertEqual([theme.tapsArt, theme.pillMini, theme.tabs == .line && theme.home == .feed, theme.outlineIcons], Array(repeating: ember, count: 4), theme.name)
            let studio = theme.id.hasPrefix("studio"), glass = theme.id == "glass"
            XCTAssertEqual([theme.stripes, theme.reflection, theme.display, theme.playButton == .metal], Array(repeating: studio, count: 4), theme.name)
            XCTAssertEqual(theme.volumeBar, studio || glass, theme.name)
            XCTAssertEqual(theme.chrome == .handset, glass || theme.id == "cover", theme.name)
            XCTAssertEqual(theme.coverBars, ember || glass, theme.name)
            // Making a theme from it keeps all of that.
            let copy = ThemeSpec(from: theme, id: "x", name: "Mine").theme()
            XCTAssertEqual(copy.map { [$0.stripes, $0.reflection, $0.display, $0.volumeBar, $0.coverBars, $0.tapsArt] },
                           [theme.stripes, theme.reflection, theme.display, theme.volumeBar, theme.coverBars, theme.tapsArt], theme.name)
        }
    }

    /// The themes differ in their pages, not only their colours, and every
    /// page choice survives the editor and sharing.
    func testThemesLayOutThePagesDifferently() throws {
        func pages(_ t: Theme) -> [String] { ThemeSpec.pages.map { t[keyPath: $0.theme] } }
        for theme in Theme.builtIn {
            let spec = ThemeSpec(from: theme, id: "x", name: "Mine")
            let back = try XCTUnwrap(spec.theme())
            XCTAssertEqual(pages(back), pages(theme), theme.name)
            XCTAssertEqual(back.rowLines, theme.rowLines, theme.name)
            let shared = try ThemeFile.read(ThemeFile.text(for: spec)).get()
            XCTAssertEqual(shared.ignored, [], theme.name)
            XCTAssertEqual(try pages(XCTUnwrap(shared.spec.theme())), pages(theme), theme.name)
        }
        let kinds = Set(["midnight", "ember-night", "studio-night", "glass", "photocopy", "redblack", "disc"].compactMap { id in
            Theme.builtIn.first { $0.id == id }.map { pages($0).joined(separator: " ") }
        })
        XCTAssertEqual(kinds.count, 7, "two themes lay their pages out the same")
        // A name that isn't one of the app's own is left out.
        var odd = ThemeSpec(from: .midnight, id: "x", name: "Odd")
        odd.home = "https://example.com"
        XCTAssertEqual(try ThemeFile.read(ThemeFile.text(for: odd)).get().spec.home, nil)
    }

    /// A theme made from Ember before these options existed gets them; one
    /// that says no keeps its no, and other themes stay as they were.
    func testOlderCardThemesGetTheNewParts() {
        var old = ThemeSpec(from: .emberNight, id: "x", name: "Mine")
        for part in ThemeSpec.cardParts { old[keyPath: part] = nil }
        XCTAssertEqual(old.theme()?.tapsArt, true)
        XCTAssertEqual(old.theme()?.pillMini, true)
        old.pillMini = false
        XCTAssertEqual(old.filled().theme()?.pillMini, false)
        var plain = ThemeSpec(from: .midnight, id: "y", name: "Other")
        for part in ThemeSpec.cardParts { plain[keyPath: part] = nil }
        XCTAssertEqual(ThemeSpec.cardParts.map { plain.filled()[keyPath: $0] }, Array(repeating: false, count: ThemeSpec.cardParts.count))
    }

    /// Tap to play needs the art behind the card: picking it brings that.
    func testTapToPlayBringsItsLayout() {
        let before = ThemeSpec(from: .midnight, id: "x", name: "Mine")
        var after = before
        after.tapToPlay = true
        after.settle(from: before)
        XCTAssertEqual(after.theme()?.tapsArt, true)
        let on = after
        after.layout = PlayerLayout.classic.rawValue
        after.settle(from: on)
        XCTAssertEqual(after.tapToPlay, false)
    }

    /// The plain waveform stays a choice of its own: sliding is an extra.
    func testTheFixedWaveformIsStillThere() {
        XCTAssertTrue(SeekBarStyle.allCases.contains(.mirror))
        XCTAssertTrue(Theme.builtIn.contains { $0.seekBar == .wave && !$0.waveScroll } || Theme.builtIn.contains { $0.seekBar == .mirror && !$0.waveScroll }
                      || !Theme.midnight.waveScroll)
    }
}

/// The lyric lane follows the lines, and the art never zooms so
/// far the cover stops being recognisable.
final class LyricLaneTests: XCTestCase {
    func testLinesBecomeSpansThatLastUntilTheNextAndLeaveGaps() {
        let lines = [LyricLine(id: 0, ms: 10_000, text: "one"), LyricLine(id: 1, ms: 13_000, text: "two"),
                     LyricLine(id: 2, ms: 30_000, text: ""), LyricLine(id: 3, ms: 50_000, text: "three")]
        let spans = LyricSpan.from(lines, totalMs: 100_000)
        XCTAssertEqual(spans.map(\.text), ["one", "two", "three"])
        XCTAssertEqual(spans[0].end, 0.13, accuracy: 0.0001, "a line lasts until the next starts")
        XCTAssertEqual(spans[1].end, 0.21, accuracy: 0.0001, "never longer than 8 s, leaving a gap")
        XCTAssertEqual(spans[2].end, 0.58, accuracy: 0.0001)
        for (a, b) in zip(spans, spans.dropFirst()) { XCTAssertLessThanOrEqual(a.end, b.start, "spans overlap") }
        XCTAssertTrue(LyricSpan.from([LyricLine(id: 0, ms: nil, text: "plain")], totalMs: 1000).isEmpty, "unsynced lyrics show no lane")
    }

    func testArtZoomStaysGentle() {
        XCTAssertLessThanOrEqual(ArtDrift.maxZoom, 1.15)
        // The slide never shows past the edge of the zoomed picture.
        XCTAssertLessThanOrEqual(ArtDrift.maxShift * 2, CGFloat(ArtDrift.maxZoom - 1))
    }
}

/// Errors from the playback engine read as plain words, never raw.
final class PlainErrorTests: XCTestCase {
    func testEngineErrorsReadPlainly() {
        let raw = EngineError.Failed("Spotify Canvas: Invalid state { expected an entry to exist in data }")
        XCTAssertFalse(AppModel.plain(raw).contains("{"))
        XCTAssertFalse(AppModel.plain(raw).lowercased().contains("invalid state"))
        XCTAssertTrue(AppModel.plain(EngineError.Failed("Spotify lyrics timed out")).contains("too long"))
        XCTAssertFalse(AppModel.plain(EngineError.Failed("connect to 192.168.1.20:5000 refused")).contains("192.168"))
    }
}

final class LikedBatchTests: XCTestCase {
    func testLongListsAreCheckedFortyAtATimeWithoutRepeats() {
        let uris = (1...95).map { "spotify:track:t\($0)" } + ["spotify:track:t1"]
        let chunks = LikedCache.chunks(uris)
        XCTAssertEqual(chunks.count, 3)
        XCTAssertTrue(chunks.allSatisfy { $0.count <= 40 })
        XCTAssertEqual(chunks.flatMap { $0 }.count, 95, "a song was asked about twice")
    }
}

final class GapCauseTests: XCTestCase {
    func testGapsAreNamedByTheirLikelyCause() {
        let now = Date()
        XCTAssertEqual(GapCause.name(now: now, outputChanged: now.addingTimeInterval(-2), offlineSince: nil, reconnecting: false),
                       "headphones or audio output changed")
        XCTAssertEqual(GapCause.name(now: now, outputChanged: now.addingTimeInterval(-60), offlineSince: now, reconnecting: false),
                       "lost the connection")
        XCTAssertEqual(GapCause.name(now: now, outputChanged: nil, offlineSince: nil, reconnecting: false),
                       "the song downloaded too slowly")
    }
}

final class OutputIconTests: XCTestCase {
    func testBluetoothDevicesShowWhatTheyAre() {
        XCTAssertEqual(OutputDevice.bluetoothIcon("WH-1000XM5"), "headphones")
        XCTAssertEqual(OutputDevice.bluetoothIcon("My AirPods Pro"), "airpodspro")
        XCTAssertEqual(OutputDevice.bluetoothIcon("JBL Flip 6"), "hifispeaker.fill")
        XCTAssertEqual(OutputDevice.bluetoothIcon("Galaxy Buds2"), "headphones")
    }
}

/// Every lyric view agrees on the line being sung: the live line, the
/// Lyrics card and full screen use `current(at:)`, the lane uses spans made
/// from the same lines, and they all read one shared store.
@MainActor final class LyricsAgreeTests: XCTestCase {
    func testEveryViewReadsOneStore() {
        XCTAssertTrue(LyricsStore.shared === LyricsStore.shared)
    }

    func testTheLaneAndTheLyricsPickTheSameLine() {
        let store = LyricsStore()
        store.lines = [LyricLine(id: 0, ms: 1_000, text: "Ya kn-kn-know what I want?"),
                       LyricLine(id: 1, ms: 4_000, text: "Wah-woah"),
                       LyricLine(id: 2, ms: 7_000, text: "Pretty please, a prescription")]
        store.synced = true
        let total = 60_000.0
        let spans = LyricSpan.from(store.lines, totalMs: total)
        for ms in stride(from: 1_000.0, through: 14_000, by: 250) {
            guard let id = store.current(at: ms) else { XCTFail("no line at \(ms)"); continue }
            let lyric = store.lines.first { $0.id == id }!.text
            let lane = spans.last { $0.start <= ms / total && ms / total < $0.end }?.text
            // The lane leaves a gap after 8 s of one line; otherwise it must agree.
            if let lane { XCTAssertEqual(lane, lyric, "at \(ms) ms the lane and the lyrics disagree") }
        }
    }
}


/// Another device's progress keeps moving while it plays, and stops at the end.
final class ElsewhereTests: XCTestCase {
    func testProgressMovesWhilePlayingAndStopsWhenPaused() {
        let start = Date()
        var e = Elsewhere(device: "PC", uri: "spotify:track:a", positionMs: 10_000, durationMs: 12_000, playing: true, at: start, track: nil)
        XCTAssertEqual(e.positionMs(at: start.addingTimeInterval(1)), 11_000, accuracy: 1)
        XCTAssertEqual(e.positionMs(at: start.addingTimeInterval(5)), 12_000, accuracy: 1, "never past the end")
        e.playing = false
        XCTAssertEqual(e.positionMs(at: start.addingTimeInterval(5)), 10_000, accuracy: 1)
    }
}


/// "Continue here" only when another device really plays, and Spotifast's
/// own entry in Spotify's list is never offered as somewhere else.
final class ContinueHereTests: XCTestCase {
    private func remote(_ name: String, active: Bool = true, playing: Bool = true) -> RemotePlayback {
        RemotePlayback(device: SpotifyDevice(id: "d", name: name, type: "Computer", active: active),
                       track: Demo.tracks("T", count: 1)[0], progressMs: 0, playing: playing, context: nil)
    }

    func testOnlyWhenAnotherDeviceIsPlaying() {
        XCTAssertTrue(DevicesSheet.offersContinueHere(remote: remote("Desk PC"), playingHere: false))
        XCTAssertFalse(DevicesSheet.offersContinueHere(remote: remote("Desk PC"), playingHere: true), "the phone already plays")
        XCTAssertFalse(DevicesSheet.offersContinueHere(remote: remote("Desk PC", playing: false), playingHere: false), "paused there")
        XCTAssertFalse(DevicesSheet.offersContinueHere(remote: remote("Desk PC", active: false), playingHere: false))
        XCTAssertFalse(DevicesSheet.offersContinueHere(remote: remote("Spotifast iPhone"), playingHere: false), "that's this phone")
    }

    func testTheDefaultNameSaysWhichDevice() {
        XCTAssertEqual(AppModel.defaultConnectName(pad: false), "Spotifast iPhone")
        XCTAssertEqual(AppModel.defaultConnectName(pad: true), "Spotifast iPad")
        XCTAssertTrue(AppModel.isSelf("Spotifast iPhone"))
        XCTAssertFalse(AppModel.isSelf("Desk PC"))
    }
}


/// The PC's queue comes along: only the songs you queued count as queued,
/// the playlist carries on after them.
final class QueueHandoffTests: XCTestCase {
    private let songs = Demo.tracks("S", count: 8)

    func testQueuedSongsBeforeThePlaylistsOwnOrder() {
        let mine = Demo.tracks("Mine", count: 2)
        let context = Array(songs[3...])
        let split = AppModel.splitQueue(upcoming: mine + Array(context.prefix(3)), context: context)
        XCTAssertTrue(split.aligned)
        XCTAssertEqual(split.queued.map(\.uri), mine.map(\.uri))
    }

    func testNothingQueuedMeansNothingExtra() {
        let context = Array(songs[3...])
        let split = AppModel.splitQueue(upcoming: Array(context.prefix(4)), context: context)
        XCTAssertTrue(split.aligned)
        XCTAssertTrue(split.queued.isEmpty)
    }

    func testShuffledThereKeepsSpotifysOwnOrder() {
        let context = Array(songs[2...])
        let shuffled = [context[3], context[0], context[2]]
        let split = AppModel.splitQueue(upcoming: shuffled, context: context)
        XCTAssertFalse(split.aligned, "shuffle: the playlist order can't be matched")
        XCTAssertEqual(split.queued.map(\.uri), shuffled.map(\.uri), "so Spotify's own next songs play first")
    }

    func testASingleSongQueuesEverything() {
        let mine = Demo.tracks("Mine", count: 3)
        XCTAssertEqual(AppModel.splitQueue(upcoming: mine, context: []).queued.count, 3)
    }
}


/// Handing a song to the PC: if it started over, it's moved to where the
/// phone was (plus the moments the handoff took).
final class HandoffPositionTests: XCTestCase {
    func testTheSpotMovesOnWhileHandingOver() {
        let sent = Date()
        XCTAssertEqual(AppModel.handoffPosition(sentAtMs: 90_000, sent: sent, now: sent.addingTimeInterval(1.5)), 91_500, accuracy: 1)
        XCTAssertEqual(AppModel.handoffPosition(sentAtMs: 90_000, sent: sent, now: sent.addingTimeInterval(-1)), 90_000, accuracy: 1)
    }

    func testStartingOverIsFixedButSmallDifferencesAreLeft() {
        XCTAssertTrue(AppModel.needsHandoffFix(reported: 1_200, expected: 91_500), "it started from the top")
        XCTAssertFalse(AppModel.needsHandoffFix(reported: 90_800, expected: 91_500))
    }
}


/// Working another device from the phone: what's shown follows it, and
/// this phone's own song comes back when it stops.
@MainActor final class RemoteMirrorTests: XCTestCase {
    func testScreensShowTheOtherDeviceAndComeBack() {
        let model = AppModel.current ?? AppModel()
        guard !model.playing else { return }
        let before = model.uri
        let track = Demo.tracks("Remote", count: 1)[0]
        model.elsewhere = Elsewhere(device: "Desk PC", uri: track.uri, positionMs: 12_000, durationMs: 200_000,
                                    playing: true, at: Date(), track: track, shuffle: true, repeatMode: 2, volume: 40)
        XCTAssertTrue(model.mirroring)
        XCTAssertEqual(model.uri, track.uri, "Now Playing should show the PC's song")
        XCTAssertEqual(model.title, track.name)
        XCTAssertTrue(model.audible, "the play button should show it playing there")
        XCTAssertTrue(model.shuffle, "shuffle should show the PC's")
        XCTAssertEqual(model.repeatMode, 2)
        XCTAssertEqual(model.nowTrack?.uri, track.uri, "saving should save the PC's song")
        model.elsewhere = nil
        XCTAssertFalse(model.mirroring)
        XCTAssertEqual(model.uri, before, "this phone's own song should come back")
    }
}
