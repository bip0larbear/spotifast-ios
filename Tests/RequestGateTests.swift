import XCTest
@testable import Spotifast

/// The budget every Web API request goes through (22 Dec: Spotify shut the
/// app out of Liked Songs for five and a half hours).
final class RequestGateTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_000_000)

    func testAUsedUpQuotaStopsThatGroupUntilItsOver() {
        var gate = RequestGate()
        gate.refused(area: "me/tracks", quota: true, seconds: 20_000, now: now)
        let until = now.addingTimeInterval(20_000)
        XCTAssertEqual(gate.ask(area: "me/tracks", background: false, now: now.addingTimeInterval(19_999)), .no(until: until))
        XCTAssertEqual(gate.ask(area: "playlists", background: false, now: now), .go, "only the group that ran out waits")
        XCTAssertEqual(gate.ask(area: "me/tracks", background: false, now: until.addingTimeInterval(1)), .go)
    }

    func testARateLimitStopsEverything() {
        var gate = RequestGate()
        gate.refused(area: "search", quota: false, seconds: 60, now: now)
        XCTAssertEqual(gate.ask(area: "playlists", background: false, now: now), .no(until: now.addingTimeInterval(60)))
    }

    func testTheWaitOutlivesTheApp() throws {
        var gate = RequestGate()
        gate.refused(area: "me/tracks", quota: true, seconds: 20_000, now: now)
        let again = try JSONDecoder().decode(RequestGate.self, from: JSONEncoder().encode(gate))
        XCTAssertEqual(again, gate)
    }

    /// Whatever loops, however fast: never more than the budget.
    func testNoLoopCanGoOverTheBudget() {
        var tapped = RequestGate(), quiet = RequestGate()
        var sent = 0, sentQuietly = 0
        for tenth in 0..<36_000 {
            let at = now.addingTimeInterval(Double(tenth) / 10)
            if tapped.ask(area: "me/tracks", background: false, now: at) == .go { sent += 1 }
            if quiet.ask(area: "me/player", background: true, now: at) == .go { sentQuietly += 1 }
        }
        XCTAssertEqual(sent, RequestGate.hour)
        XCTAssertEqual(sentQuietly, RequestGate.quietHour)
    }

    func testABurstIsSpreadOut() {
        var gate = RequestGate()
        for _ in 0..<RequestGate.burst { XCTAssertEqual(gate.ask(area: "playlists", background: false, now: now), .go) }
        XCTAssertEqual(gate.ask(area: "playlists", background: false, now: now), .wait(30))
    }

    func testGroups() {
        XCTAssertEqual(RequestGate.area("/me/tracks?limit=50&offset=0"), "me/tracks")
        XCTAssertEqual(RequestGate.area("/me/tracks/contains?ids=a"), "me/tracks")
        XCTAssertEqual(RequestGate.area("/playlists/abc/items?limit=100"), "playlists")
        XCTAssertEqual(RequestGate.area("/me"), "me")
    }

    func testTheOtherDeviceIsLookedAtRarely() {
        XCTAssertEqual(AppModel.watchWait(playing: true, leftMs: 600_000), 120)
        XCTAssertEqual(AppModel.watchWait(playing: true, leftMs: 0), 20)
        XCTAssertEqual(AppModel.watchWait(playing: false, leftMs: 0), 300)
    }
}
