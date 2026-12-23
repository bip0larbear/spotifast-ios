import XCTest
@testable import Spotifast

final class LastRunTests: XCTestCase {
    private func note(playing: Bool, build: String = "5", why: String? = nil) -> LastRun.Note {
        LastRun.Note(at: Date(), playing: playing, background: true, memoryMB: 212, canvas: true, warnings: 2, build: build, why: why)
    }

    func testOnlyACloseByItselfIsNoted() {
        XCTAssertNil(LastRun.text(note(playing: false), build: "5", panic: nil), "iOS closes paused apps all the time")
        XCTAssertNil(LastRun.text(note(playing: true), build: "6", panic: nil), "an update closes the app")
        let text = LastRun.text(note(playing: true), build: "5", panic: "player.rs:12") ?? ""
        for part in ["in the background", "212 MB", "with Canvas", "low memory 2×", "player.rs:12"] { XCTAssertTrue(text.contains(part), part) }
    }

    func testAnswersThatDontChangeAreKeptForADay() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("answers-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = AnswerStore(folder: folder)
        for path in ["/albums/a", "/me/tracks?limit=50", "/search?q=x"] { store.write(path, Data("x".utf8)) }
        store.settle()
        XCTAssertNotNil(store.read("/albums/a"))
        XCTAssertNil(store.read("/albums/b"))
        XCTAssertNil(store.read("/me/tracks?limit=50"), "your own lists are always asked")
        XCTAssertNil(store.read("/albums/a", now: Date().addingTimeInterval(25 * 3600)))
        XCTAssertNil(store.read("/search?q=x", now: Date().addingTimeInterval(2 * 3600)))
        XCTAssertNotNil(store.read("/search?q=x"))
    }

    /// Every start says how the run before ended, also a paused one.
    func testEveryEndingIsNamed() {
        let paused = LastRun.endingText(note(playing: false), build: "5", panic: nil, now: Date())
        XCTAssertTrue(paused.hasPrefix("paused, in the background, 212 MB"), paused)
        XCTAssertTrue(paused.contains("iOS or a swipe closed it"), paused)
        XCTAssertEqual(LastRun.endingText(note(playing: true), build: "6", panic: nil, now: Date()), "a new build was installed")
        XCTAssertTrue(LastRun.endingText(note(playing: true), build: "5", panic: "player.rs:12", now: Date()).contains("player.rs:12"))
    }
}
