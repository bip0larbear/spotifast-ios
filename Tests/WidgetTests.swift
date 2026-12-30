import MediaPlayer
import XCTest
@testable import Spotifast

/// The widgets' links into the app, and what the lyrics activity sends.
final class WidgetTests: XCTestCase {
    func testAWidgetCanOnlyOpenItsOwnPlaces() {
        for link in WidgetLink.allCases { XCTAssertEqual(WidgetLink(link.url), link) }
        for bad in ["spotifast://auth?code=x", "spotifast://widget/", "spotifast://widget/other", "spotifast://widget/liked/more",
                    "https://widget/liked", "spotifast://liked"] {
            XCTAssertNil(WidgetLink(URL(string: bad)!), bad)
        }
    }

    private let lines = ["one", "two", "three"].enumerated().map { LyricLine(id: $0.offset, ms: Double($0.offset) * 1000, text: $0.element) }

    func testTheLineBeingSungAndTheNext() {
        func state(_ at: Int?, _ lines: [LyricLine]) -> [String] {
            let s = LyricsActivity.state(title: "T", artist: "A", lines: lines, at: at, playing: true)
            return [s.line, s.next]
        }
        XCTAssertEqual(state(nil, lines), ["", "one"], "before the first line")
        XCTAssertEqual(state(0, lines), ["one", "two"])
        XCTAssertEqual(state(2, lines), ["three", ""])
        XCTAssertEqual(state(nil, []), ["", ""], "no lyrics")
        let long = LyricsActivity.state(title: String(repeating: "x", count: 9000), artist: "", lines: [], at: nil, playing: true)
        XCTAssertLessThan(try! JSONEncoder().encode(long).count, 4096)
    }

    func testOnlyChangesAreSentAndNotTooOften() {
        let now = Date()
        let a = LyricsActivity.state(title: "T", artist: "A", lines: lines, at: 0, playing: true)
        let b = LyricsActivity.state(title: "T", artist: "A", lines: lines, at: 1, playing: true)
        var paused = a; paused.playing = false
        func sends(_ s: LyricsAttributes.ContentState, _ shown: LyricsAttributes.ContentState?, _ ago: TimeInterval) -> Bool {
            LyricsActivity.sends(s, after: shown, sentAt: now.addingTimeInterval(-ago), now: now)
        }
        XCTAssertTrue(sends(a, nil, 1000))
        XCTAssertFalse(sends(a, a, 10), "nothing changed")
        XCTAssertTrue(sends(b, a, 2))
        XCTAssertFalse(sends(b, a, 0.3), "too soon")
        XCTAssertTrue(sends(a, a, 70), "a long gap in the words: still alive")
        XCTAssertFalse(sends(paused, paused, 70))
        XCTAssertTrue(LyricsActivity.sends(a, after: a, sentAt: now.addingTimeInterval(-4), lost: true, now: now), "iOS left it out")
        XCTAssertFalse(LyricsActivity.sends(a, after: a, sentAt: now.addingTimeInterval(-1), lost: true, now: now), "still on its way")
    }

    /// Drawn half a second after it's sent, so it's sent half a second early.
    func testALineIsSentAheadOfTheSinging() {
        XCTAssertEqual(LyricsActivity.aim(10_000, speed: 1, playing: true), 10_500)
        XCTAssertEqual(LyricsActivity.aim(10_000, speed: 0.5, playing: true), 10_250, "a slowed song")
        XCTAssertEqual(LyricsActivity.aim(10_000, speed: 1, playing: false), 10_000)
    }

    func testWordsAreAskedForAgainWhenNoneCame() {
        let now = Date()
        var lookup = LyricsActivity.Lookup()
        XCTAssertTrue(lookup.asks(for: "a", known: false, now: now))
        XCTAssertFalse(lookup.asks(for: "a", known: false, now: now.addingTimeInterval(5)))
        XCTAssertTrue(lookup.asks(for: "a", known: false, now: now.addingTimeInterval(25)))
        XCTAssertFalse(lookup.asks(for: "a", known: true, now: now.addingTimeInterval(60)))
        XCTAssertTrue(lookup.asks(for: "b", known: false, now: now.addingTimeInterval(61)), "the next song, at once")
        for i in 1...6 { _ = lookup.asks(for: "b", known: false, now: now.addingTimeInterval(61 + Double(i) * 30)) }
        XCTAssertFalse(lookup.asks(for: "b", known: false, now: now.addingTimeInterval(900)), "not for ever")
    }

    /// The test before may still be reloading the same song's words.
    override func tearDown() { UserDefaults.standard.removeObject(forKey: CarText.key) }

    /// A wide display, so the test song's lines come whole.
    @MainActor private func load(_ lyrics: LyricsStore, _ model: AppModel) async {
        UserDefaults.standard.set(CarText.widths.upperBound, forKey: CarText.key)
        await lyrics.load(model: model)
        for _ in 0..<100 where !lyrics.isFor(model.uri) { try? await Task.sleep(for: .milliseconds(50)) }
        XCTAssertTrue(lyrics.isFor(model.uri), "the words never came")
    }

    @MainActor private final class FakeCard: LyricsPanel {
        var alive = true
        var got: [String] = []
        var shows: LyricsActivity.Shown?
        /// iOS never answers.
        var hangs = false
        /// Takes an update and leaves it out, as iOS does with another app open.
        var ignores = false
        init(_ state: LyricsActivity.Shown) { shows = state; got = [state.line] }
        func update(_ state: LyricsActivity.Shown, stale: Date) async {
            if hangs { try? await Task.sleep(for: .seconds(600)); return }
            guard alive, !ignores else { return }
            shows = state; got.append(state.line)
        }
        func end() async { alive = false }
    }

    @MainActor private final class Phone {
        var cards: [FakeCard] = []
        var open = true
        var refuses = false
        var asked = 0
        var at = Date()
        let store = UserDefaults(suiteName: "lyrics-\(UUID().uuidString)")!
        lazy var lyrics = LyricsActivity(request: { [unowned self] state, _ in
            asked += 1
            guard !refuses else { return nil }
            cards.append(FakeCard(state))
            return cards.last
        }, inFront: { [unowned self] in open }, store: store)

        func sing(_ line: String, playing: Bool = true) async {
            at += 2
            lyrics.show(.init(title: "T", artist: "A", line: line, next: "", playing: playing), now: at)
            for _ in 0..<20 { await Task.yield() }
        }
        func leave() { open = false; lyrics.left(now: at) }
        func comeBack() { lyrics.cameBack(); open = true }
    }

    /// Opening the app asked iOS for a new card each time: it froze the screen for
    /// three seconds and was refused.
    @MainActor func testOpeningTheAppKeepsTheCardAndItsLines() async {
        let phone = Phone()
        await phone.sing("1")
        for round in 1...3 {
            phone.leave()
            await phone.sing("away \(round)")
            phone.comeBack()
            await phone.sing("open \(round)")
        }
        XCTAssertEqual(phone.asked, 1)
        XCTAssertEqual(phone.cards.map(\.got), [["1", "away 1", "open 1", "away 2", "open 2", "away 3", "open 3"]])
    }

    /// From build 207's log: "38 sent, iOS shows an old one". The line goes to
    /// Apple's player instead, and back to the card when the app is open.
    @MainActor func testALineIOSLeavesOutGoesToApplesPlayer() async {
        let phone = Phone()
        await phone.sing("1")
        XCTAssertFalse(phone.lyrics.stopped)
        phone.leave()
        await phone.sing("2")
        await phone.sing("3")
        XCTAssertFalse(phone.lyrics.stopped, "the card keeps up: it stays there")
        phone.cards[0].ignores = true
        for n in 4...9 { await phone.sing("\(n)") }
        XCTAssertTrue(phone.lyrics.stopped, "an old line stands still and nothing takes over")
        phone.comeBack()
        XCTAssertFalse(phone.lyrics.stopped, "the app is open: the song's own name again")
        // Known by now: nothing to wait for the next time.
        phone.leave()
        XCTAssertTrue(phone.lyrics.stopped)
        phone.comeBack()
        await phone.sing("9", playing: false)
        phone.at += LyricsActivity.idle + 1
        phone.leave()
        await phone.sing("9", playing: false)
        XCTAssertFalse(phone.lyrics.stopped, "the card is gone, and with it the need")
    }

    /// The next line takes the place of the song and artist, only when asked for.
    @MainActor func testTheNextLineUnderTheOneBeingSung() async {
        let model = AppModel(sample: ()), lyrics = LyricsStore.shared, keys = [PlayerLine.key, PlayerLine.nextKey]
        defer { keys.forEach { UserDefaults.standard.removeObject(forKey: $0) } }
        model.playing = true
        await load(lyrics, model)
        guard let at = lyrics.lines.indices.dropLast().first(where: { (1...CarText.widths.upperBound).contains(PlayerLine.width(lyrics.lines[$0].text)) && (1...CarText.widths.upperBound).contains(PlayerLine.width(lyrics.lines[$0 + 1].text)) }) else { return XCTFail("no two lines") }
        var player = PlayerLine()
        UserDefaults.standard.set(true, forKey: PlayerLine.key)
        XCTAssertTrue(player.follows(model, at: lyrics.lines[at].ms! + 1, inCar: false))
        XCTAssertNil(player.next, "not asked for")
        UserDefaults.standard.set(true, forKey: PlayerLine.nextKey)
        XCTAssertTrue(player.follows(model, at: lyrics.lines[at].ms! + 1, inCar: false), "switched on, it waits for the next line")
        XCTAssertEqual(player.next, lyrics.lines[at + 1].text)
        XCTAssertFalse(player.follows(model, at: lyrics.lines[at].ms! + 1, inCar: false), "told again for nothing")
        func shown(_ next: String?) -> CarText.Fields {
            CarText.fields(.init(name: "T", artist: "A"), line: player.text, next: next, later: nil, below: .song, width: CarText.widths.upperBound)
        }
        XCTAssertEqual([shown(player.next).title, shown(player.next).artist], [lyrics.lines[at].text, lyrics.lines[at + 1].text])
        XCTAssertEqual(shown(nil).artist, "T · A", "the last line: the song again")
        lyrics.reload(model: model)
    }

    /// The album's place, CarPlay's third line: the song's name, another lyric or the album.
    @MainActor func testWhatGoesInTheAlbumsPlace() async {
        let center = MPNowPlayingInfoCenter.default(), before = center.nowPlayingInfo
        let model = AppModel(sample: ()), lyrics = LyricsStore.shared, keys = [PlayerLine.key, PlayerLine.nextKey, PlayerLine.Below.key]
        defer { center.nowPlayingInfo = before; keys.forEach { UserDefaults.standard.removeObject(forKey: $0) } }
        model.playing = true
        await load(lyrics, model)
        func short(_ n: Int) -> Bool { (1...CarText.widths.upperBound).contains(PlayerLine.width(lyrics.lines[n].text)) }
        guard let at = lyrics.lines.indices.dropLast(2).first(where: { short($0) && short($0 + 1) && short($0 + 2) }) else { return XCTFail("no three lines") }
        let words: [String?] = lyrics.lines[at...(at + 2)].map { $0.text }
        func shown() -> [String?] {
            model.followLine(at: lyrics.lines[at].ms! + 1)
            return [MPMediaItemPropertyTitle, MPMediaItemPropertyArtist, MPMediaItemPropertyAlbumTitle].map { center.nowPlayingInfo?[$0] as? String }
        }
        func pick(_ below: PlayerLine.Below?, next: Bool) {
            UserDefaults.standard.set(below?.rawValue, forKey: PlayerLine.Below.key)
            UserDefaults.standard.set(next, forKey: PlayerLine.nextKey)
        }
        model.tellSystemAgain()
        let plain = shown()
        UserDefaults.standard.set(true, forKey: PlayerLine.key)
        // Not chosen: the album stays while the song's name is on the second line.
        pick(nil, next: false)
        XCTAssertEqual(shown(), [words[0], shown()[1], plain[2]])
        XCTAssertFalse(shown()[1]?.isEmpty ?? true)
        pick(nil, next: true)
        XCTAssertEqual(Array(shown().prefix(2)), [words[0], words[1]])
        XCTAssertTrue(shown()[2]?.hasPrefix(model.title) == true, "the song's name is nowhere")
        // Each choice shows at once, on the same line of the song.
        pick(.lyric, next: true)
        XCTAssertEqual(shown(), words)
        pick(.lyric, next: false)
        XCTAssertEqual(shown()[2], words[1])
        pick(.album, next: true)
        XCTAssertEqual(shown()[2], plain[2])
        // Paused, or switched off: the song, the artist and the album again.
        pick(.lyric, next: true)
        model.playing = false
        XCTAssertEqual(shown(), plain)
        lyrics.reload(model: model)
    }

    /// Two lines ahead, but not past a stretch without singing.
    func testTheLinesToCome() {
        func lines(_ texts: [String]) -> [LyricLine] { texts.enumerated().map { LyricLine(id: $0.offset, ms: Double($0.offset) * 5000, text: $0.element) } }
        func coming(_ texts: [String], at: Int = 0) -> [String] {
            let all = lines(texts)
            return PlayerLine.coming(all, pieces: PlayerLine.pieces(all, at: at), now: 0, at: at)
        }
        XCTAssertEqual(coming(["a", "b", "c", "d"]), ["b", "c"])
        XCTAssertEqual(coming(["a", "b", "", "d"]), ["b"])
        XCTAssertEqual(coming(["a", "", "c"]), [])
        XCTAssertEqual(coming(["a", "b"], at: 1), [])
        XCTAssertEqual(coming(["a", "one two three four five six seven eight nine ten"]).joined(separator: " "), "one two three four five six seven eight nine ten")
    }

    /// A line too long for Apple's player comes in pieces, in step with the singing.
    func testALongLineComesInPieces() {
        func lines(_ text: String, lasting ms: Double) -> [LyricLine] {
            [LyricLine(id: 0, ms: 10_000, text: text), LyricLine(id: 1, ms: 10_000 + ms, text: "after")]
        }
        let long = "one two three four five six seven eight nine ten eleven twelve"
        // At any width, and however fast it's sung: a piece that doesn't fit is cut off by the car.
        for room in [12, 16, 24, 30, 40, 60] {
            for ms in [1000.0, 2000, 6000, 60_000] {
                let pieces = PlayerLine.pieces(lines(long, lasting: ms), at: 0, room: room)
                XCTAssertEqual(pieces.map(\.text).joined(separator: " "), long, "a word is lost")
                XCTAssertTrue(pieces.allSatisfy { PlayerLine.width($0.text) <= room }, "\(room): \(pieces)")
                XCTAssertEqual(pieces[0].ms, 10_000)
                XCTAssertEqual(pieces.map(\.ms), pieces.map(\.ms).sorted())
                XCTAssertLessThan(pieces.last!.ms, 10_000 + min(ms, 12_000), "after the singing")
            }
        }
        // The two lines the head-up display cut off.
        for line in ["I been silly, but not about you and me", "'Cause you know that’s how it always goes"] {
            let pieces = PlayerLine.pieces(lines(line, lasting: 4000), at: 0, room: CarText.standard).map(\.text)
            XCTAssertEqual(pieces.count, 2)
            XCTAssertEqual(pieces.joined(separator: " "), line)
            XCTAssertTrue(pieces.allSatisfy { $0.count <= 24 }, "\(pieces)")
        }
        // Written with odd spaces, or nothing but them.
        for room in CarText.widths {
            let odd = "one" + String(repeating: " ", count: 90) + "two three four five six  seven"
            XCTAssertEqual(PlayerLine.split(odd, room: room).joined(separator: " "), "one two three four five six seven")
        }
        XCTAssertTrue(PlayerLine.pieces(lines(String(repeating: " ", count: 80), lasting: 4000), at: 0).isEmpty)
        // One endless word parts too, without breaking up the others.
        let na = PlayerLine.split("oh " + String(repeating: "na-", count: 14) + " yeah", room: 24)
        XCTAssertTrue(na.allSatisfy { PlayerLine.width($0) <= 24 } && na.last!.hasSuffix("yeah"), "\(na)")
        // The last line of a song has nothing after it.
        XCTAssertGreaterThan(PlayerLine.pieces([LyricLine(id: 0, ms: 0, text: long)], at: 0).count, 1)
        // No spaces to part it at.
        let kana = String(repeating: "あいうえお", count: 6), parts = PlayerLine.pieces(lines(kana, lasting: 8000), at: 0)
        XCTAssertEqual(parts.map(\.text).joined(), kana)
        XCTAssertGreaterThan(parts.count, 1)
        XCTAssertEqual(PlayerLine.pieces(lines("short", lasting: 6000), at: 0).map(\.text), ["short"])
        XCTAssertTrue(PlayerLine.pieces(lines("", lasting: 6000), at: 0).isEmpty, "the song's own name between lines")
    }

    /// iOS turns down a video that isn't 3:4.
    @MainActor func testACanvasIsCutToFitTheLockScreen() async throws {
        for size in [CGSize(width: 720, height: 1280), CGSize(width: 1080, height: 1920), CGSize(width: 640, height: 640), CGSize(width: 181, height: 322)] {
            let piece = LockCanvas.piece(of: size)
            XCTAssertEqual(piece.width / piece.height, 0.75, accuracy: 0.0001, "\(size)")
            XCTAssertTrue(CGRect(origin: .zero, size: size).contains(piece), "\(size)")
            XCTAssertEqual(piece.width.truncatingRemainder(dividingBy: 2) + piece.height.truncatingRemainder(dividingBy: 2), 0, "\(size)")
        }
        let made = await Demo.canvas()
        let file = try XCTUnwrap(made), start = Date()
        let cut = try await LockCanvas.cut(file)
        print("Lock Screen video cut in \(Date().timeIntervalSince(start)) s")
        let again = try await LockCanvas.cut(file)
        XCTAssertEqual(cut, again)
        let still = try await LockCanvas.still(cut)
        XCTAssertEqual(still.size.width / still.size.height, 0.75, accuracy: 0.01)
        if #available(iOS 26, *) {
            XCTAssertTrue(LockCanvas.can)
            XCTAssertEqual(LockCanvas.artwork(id: "a", video: cut, still: still).count, 1)
        }
    }

    /// A video that isn't there yet is tried again, but not for ever.
    @MainActor func testALockScreenVideoIsTriedAgain() async throws {
        let waits = (1...6).map { LockCanvas.wait(after: $0) }
        XCTAssertEqual(waits, [5, 10, 20, 40, 80, nil])
        XCTAssertFalse(CanvasStore.hasNone("spotify:track:notAskedYet"))
        XCTAssertTrue(CanvasStore.hasNone("spotify:episode:x"), "only songs have them")
    }

    /// The log says how many lines went out, never which.
    func testTheLogCountsLines() {
        let now = Date()
        var note = PlayerLine.Note()
        XCTAssertNil(note.due(held: true, now: now), "nothing to say")
        note.told = 1
        XCTAssertNil(note.due(held: true, now: now))
        note.told = 14
        XCTAssertNil(note.due(held: true, now: now.addingTimeInterval(59)))
        XCTAssertEqual(note.due(held: true, now: now.addingTimeInterval(60)), "14 lines in a minute, it holds the newest")
        XCTAssertNil(note.due(held: true, now: now.addingTimeInterval(200)), "counted from nothing again")
    }

    /// In a car only for who switched it on, and never from the stand-in.
    @MainActor func testWordsInTheCarAreAsked() async {
        let model = AppModel(sample: ()), lyrics = LyricsStore.shared, keys = [PlayerLine.key, PlayerLine.carKey]
        defer { keys.forEach { UserDefaults.standard.removeObject(forKey: $0) } }
        model.playing = true
        await load(lyrics, model)
        guard let sung = lyrics.lines.first(where: { !$0.text.isEmpty }) else { return XCTFail("no lines") }
        func line(inCar: Bool) -> String? {
            var player = PlayerLine()
            _ = player.follows(model, at: sung.ms! + 1, inCar: inCar)
            return player.text
        }
        UserDefaults.standard.set(true, forKey: PlayerLine.carKey)
        XCTAssertNil(line(inCar: true), "the player's own switch is off")
        UserDefaults.standard.set(true, forKey: PlayerLine.key)
        XCTAssertEqual(line(inCar: true), sung.text)
        UserDefaults.standard.set(false, forKey: PlayerLine.carKey)
        XCTAssertNil(line(inCar: true))
        XCTAssertEqual(line(inCar: false), sung.text)
        lyrics.reload(model: model)
    }

    /// Asked eight times a second, a "no" would come eight times a second.
    @MainActor func testRefusedItIsNotAskedAgainAtOnce() async {
        let phone = Phone()
        phone.refuses = true
        for _ in 0..<5 { await phone.sing("1") }
        XCTAssertEqual(phone.asked, 1)
        phone.refuses = false
        for _ in 0..<5 { await phone.sing("2") }
        XCTAssertEqual(phone.asked, 2)
        XCTAssertEqual(phone.cards.count, 1)
    }

    /// Swiped away: a new one once the app is open, never from the background.
    @MainActor func testACardThatIsGoneComesBackWhenTheAppIsOpen() async {
        let phone = Phone()
        await phone.sing("1")
        phone.leave()
        phone.cards[0].alive = false
        await phone.sing("2")
        XCTAssertEqual(phone.asked, 1)
        phone.comeBack()
        await phone.sing("3")
        XCTAssertEqual(phone.cards.last?.got, ["3"])
    }

    /// One update iOS never answered held back every line after it.
    @MainActor func testAnUpdateThatNeverComesBackDoesNotStopTheRest() async {
        let phone = Phone()
        await phone.sing("1")
        phone.leave()
        phone.cards[0].hangs = true
        await phone.sing("2")
        phone.cards[0].hangs = false
        for line in ["3", "4", "5", "6"] { await phone.sing(line) }
        XCTAssertEqual(phone.cards[0].got.last, "6")
    }

    /// Never put up from the background, where iOS refuses it.
    @MainActor func testNoCardIsPutUpWhileTheAppIsAway() async {
        let phone = Phone()
        phone.open = false
        await phone.sing("1")
        XCTAssertTrue(phone.cards.isEmpty)
    }

    /// Apple's player (Lock Screen, Control Center, CarPlay, the watch) gets the
    /// song back when it was lost, by itself and when the app is opened or left.
    @MainActor func testApplesPlayerIsToldAgain() {
        let center = MPNowPlayingInfoCenter.default(), before = center.nowPlayingInfo
        defer { center.nowPlayingInfo = before }
        let model = AppModel(sample: ())
        func title() -> String? { center.nowPlayingInfo?[MPMediaItemPropertyTitle] as? String }
        model.tellSystemAgain()
        let told = title()
        XCTAssertNotNil(told)
        center.nowPlayingInfo = nil
        model.keepSystemPlayerRight(now: Date().addingTimeInterval(5))
        XCTAssertEqual(title(), told, "cleared, and left empty")
        center.nowPlayingInfo = [MPMediaItemPropertyTitle: "another"]
        model.tellSystemAgain()
        XCTAssertEqual(title(), told, "not told again on opening or leaving")
    }

    /// iOS left the card alone while another app was open, and an old line stayed.
    func testALineTheCardIsLeftWithGoesAfterTheNextIsDue() {
        XCTAssertEqual(LyricsActivity.lasts(nextIn: 4), 9)
        XCTAssertEqual(LyricsActivity.lasts(nextIn: 300), LyricsActivity.stale)
        XCTAssertEqual(LyricsActivity.lasts(nextIn: nil), LyricsActivity.stale, "the last line, or paused")
        XCTAssertEqual(LyricsActivity.lasts(nextIn: -3), 5)
    }

    /// Whatever app is open, iOS takes news for its own player.
    @MainActor func testTheLineInApplesPlayer() async {
        let center = MPNowPlayingInfoCenter.default(), before = center.nowPlayingInfo
        let lyrics = LyricsStore.shared
        defer { center.nowPlayingInfo = before; UserDefaults.standard.removeObject(forKey: PlayerLine.key) }
        XCTAssertFalse(PlayerLine.on, "off until someone wants it")
        let model = AppModel(sample: ())
        model.playing = true
        await load(lyrics, model)
        XCTAssertTrue(lyrics.isFor(model.uri) && lyrics.synced)
        let timed = lyrics.lines.filter { !$0.text.isEmpty }
        func shown() -> String? { center.nowPlayingInfo?[MPMediaItemPropertyTitle] as? String }
        for n in 1...3 {
            let start = Date()
            model.tellSystemAgain()
            print("Apple's player, told \(n): \(Date().timeIntervalSince(start) * 1000) ms")
        }
        let song = shown()

        model.followLine(at: timed[1].ms! + 1)
        XCTAssertEqual(shown(), song, "switched off")
        UserDefaults.standard.set(true, forKey: PlayerLine.key)
        for line in timed.prefix(3) {
            model.followLine(at: line.ms! + 1)
            XCTAssertEqual(shown(), line.text)
            XCTAssertTrue((center.nowPlayingInfo?[MPMediaItemPropertyArtist] as? String)?.contains(model.title) == true, "the song's name is gone")
        }
        model.playing = false
        model.followLine(at: timed[1].ms! + 1)
        XCTAssertEqual(shown(), song, "paused: the song's own name")
        model.playing = true
        model.followLine(at: timed[1].ms! + 1)
        UserDefaults.standard.set(false, forKey: PlayerLine.key)
        model.followLine(at: timed[1].ms! + 1)
        XCTAssertEqual(shown(), song, "switched off again, the line stayed")
        lyrics.reload(model: model)
    }

    /// Something else in a long break, never over a lyric.
    /// The one Spotify lists ended when ours did, not an older one.
    func testAPlayIsFoundInSpotifysList() {
        let end = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertTrue(AppModel.lists([end.addingTimeInterval(-3_000), end.addingTimeInterval(-20)], endedAt: end))
        XCTAssertFalse(AppModel.lists([end.addingTimeInterval(-3_000)], endedAt: end))
        XCTAssertFalse(AppModel.lists([], endedAt: end))
        XCTAssertTrue(AppModel.lists([end.addingTimeInterval(-149)], endedAt: end, lasted: 149), "listed by when it began")
        XCTAssertFalse(AppModel.lists([end.addingTimeInterval(-400)], endedAt: end, lasted: 149))
        XCTAssertEqual(AppModel.accepted("a play of 149 s sent, Spotify accepted it (80 ms)"), 149)
        XCTAssertNil(AppModel.accepted("a play of 12 s sent, Spotify accepted it (80 ms)"))
        XCTAssertNil(AppModel.accepted("a play of 149 s sent, but it failed after 80 ms: x"))
    }

    func testWhatStandsInABreak() {
        func line(_ n: Int, _ ms: Double, _ text: String) -> LyricLine { LyricLine(id: n, ms: ms, text: text) }
        let lines = [line(0, 8_000, "one"), line(1, 12_000, ""), line(2, 13_000, " "), line(3, 30_000, "two"), line(4, 33_000, ""), line(5, 35_000, "three"), line(6, 40_000, "")]
        func gap(_ ms: Double) -> Double? { BetweenLines.gap(lines, at: ms) }
        XCTAssertEqual(gap(500), 0, "before the first line")
        XCTAssertNil(gap(8_000)); XCTAssertNil(gap(11_999)); XCTAssertNil(gap(31_000))
        XCTAssertEqual(gap(12_500), 12_000); XCTAssertEqual(gap(20_000), 12_000, "two empty lines are one break")
        XCTAssertNil(gap(34_000), "too short to show anything")
        XCTAssertEqual(gap(50_000), 40_000, "after the last line")
        XCTAssertEqual(BetweenLines.gap([], at: 50_000), 0, "a song without words")
        // Spotify's own words don't mark a break.
        let bare = [line(0, 1_000, "hello there"), line(1, 40_000, "again"), line(2, 44_000, "and again")]
        XCTAssertNil(BetweenLines.gap(bare, at: 6_900)); XCTAssertEqual(BetweenLines.gap(bare, at: 7_000), 7_000)
        XCTAssertNil(BetweenLines.gap(bare, at: 40_000)); XCTAssertNil(BetweenLines.gap(bare, at: 45_000))

        func says(_ kind: BetweenLines, _ ms: Double, playlist: String = "Gym", own: String = "", speed: Double = 1) -> String? {
            kind.says(at: ms, start: 12_000, speed: speed, playlist: playlist, own: own, song: "a:b:c", room: 24)
        }
        XCTAssertNil(says(.song, 13_000))
        XCTAssertEqual(says(.playlist, 13_000), "Gym")
        XCTAssertNil(says(.playlist, 13_000, playlist: ""), "no playlist: the song's name")
        XCTAssertNil(says(.own, 13_000, own: "  "))
        XCTAssertEqual(says(.own, 13_000, own: "hey 👋"), "hey 👋")
        XCTAssertEqual(says(.cheer, 12_100), says(.cheer, 29_000), "one cheer all through a break")
        XCTAssertNotEqual(says(.dance, 12_100), says(.dance, 13_100))
        XCTAssertEqual(says(.dance, 12_100, speed: 2), says(.dance, 13_100, speed: 2), "twice as restless at twice the speed")
        let long = "a long text of my own that never fits in one go"
        XCTAssertEqual(says(.own, 12_000, own: long), PlayerLine.split(long, room: 24)[0])
        XCTAssertEqual(says(.own, 16_500, own: long), PlayerLine.split(long, room: 24)[1])
        for text in BetweenLines.cheers + BetweenLines.steps { XCTAssertLessThanOrEqual(PlayerLine.width(text), 24, text) }
    }

    @MainActor func testABreakInApplesPlayer() async {
        let center = MPNowPlayingInfoCenter.default(), before = center.nowPlayingInfo, lyrics = LyricsStore.shared
        defer { center.nowPlayingInfo = before; for key in [PlayerLine.key, BetweenLines.key] { UserDefaults.standard.removeObject(forKey: key) } }
        XCTAssertEqual(BetweenLines.chosen, .song, "the song's name until someone picks")
        let model = AppModel(sample: ())
        model.playing = true
        await load(lyrics, model)
        func shown() -> String? { center.nowPlayingInfo?[MPMediaItemPropertyTitle] as? String }
        guard let first = lyrics.lines.dropFirst().first(where: { !$0.text.isEmpty }), let ms = first.ms else { return XCTFail("no words") }
        UserDefaults.standard.set(true, forKey: PlayerLine.key)
        UserDefaults.standard.set(BetweenLines.dance.rawValue, forKey: BetweenLines.key)
        model.followLine(at: ms + 1)
        XCTAssertEqual(shown(), PlayerLine.pieces(lyrics.lines, at: first.id).first?.text, "it stands over a lyric")
        // The same song, now with none.
        let words = lyrics.lines
        defer { lyrics.lines = words; lyrics.synced = true }
        lyrics.lines = []; lyrics.synced = false
        do {
            model.followLine(at: 500)
            XCTAssertTrue(BetweenLines.steps.contains(shown() ?? ""), shown() ?? "nothing")
            XCTAssertTrue((center.nowPlayingInfo?[MPMediaItemPropertyArtist] as? String)?.contains(model.title) == true, "the song's name is gone")
            var line = PlayerLine()
            _ = line.follows(model, at: 500, inCar: true)
            XCTAssertNil(line.text, "it dances in the car")
        }
    }

    /// Looked at once a second while music plays: must cost nothing.
    @MainActor func testLookingAtApplesPlayerIsQuick() {
        let center = MPNowPlayingInfoCenter.default()
        _ = center.nowPlayingInfo
        let start = Date()
        for _ in 0..<200 { _ = center.nowPlayingInfo }
        let each = Date().timeIntervalSince(start) / 200 * 1000
        print("Apple's player, one look: \(each) ms")
        XCTAssertLessThan(each, 2)
    }

    /// The Island stays free until someone asks for this.
    @MainActor func testItIsOffUntilSwitchedOn() {
        XCTAssertNil(UserDefaults.standard.object(forKey: LyricsActivity.key))
        XCTAssertFalse(LockCanvas.on)
    }
}

/// Every icon offered is in the app, or iOS refuses it.
final class AppIconTests: XCTestCase {
    func testEveryIconIsOfferedOnce() {
        XCTAssertEqual(AppIcon.groups.flatMap(\.icons).map(\.rawValue).sorted(), AppIcon.allCases.map(\.rawValue).sorted())
    }

    func testEveryBuiltInThemeHasItsIcon() {
        for theme in Theme.builtIn { XCTAssertNotNil(AppIcon.matching(theme), theme.name) }
    }

    func testEveryIconIsInTheApp() {
        let icons = (Bundle.main.object(forInfoDictionaryKey: "CFBundleIcons") as? [String: Any])?["CFBundleAlternateIcons"] as? [String: Any] ?? [:]
        for icon in AppIcon.allCases {
            XCTAssertNotNil(UIImage(named: icon.preview), icon.rawValue)
            if let file = icon.file { XCTAssertNotNil(icons[file], file) }
        }
    }
}
