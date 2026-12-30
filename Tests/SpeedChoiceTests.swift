import XCTest
@testable import Spotifast

@MainActor final class SpeedChoiceTests: XCTestCase {
    func testTheDialFollowsTheFingerAndStopsAtItsEnds() {
        XCTAssertEqual(SpeedChoice.dragged(from: 1, by: -SpeedChoice.gap * 4), 1.2, accuracy: 0.0001)
        XCTAssertEqual(SpeedChoice.dragged(from: 1, by: 2000), 0.25)
        XCTAssertEqual(SpeedChoice.dragged(from: 1, by: -2000), 2)
        XCTAssertEqual(SpeedChoice.nearest(1.234), 1.25, accuracy: 0.0001)
    }

    func testNames() {
        XCTAssertEqual([1, 1.1, 1.25, 2, 0.8].map(SpeedChoice.text), ["1", "1.1", "1.25", "2", "0.8"])
    }

    private func own(_ speed: Double, _ reverb: Bool = false, _ name: String = "Mine") -> SpeedPreset { SpeedPreset(name: name, speed: speed, reverb: reverb) }

    /// Four presets are four numbers: nothing of the app's own beside them.
    func testTheRowIsYourPresetsAndNothingElse() {
        let four = [own(1.25, false, "Fast"), own(0.85, true, "Slow"), own(1, false, "Normal"), own(0.9, false, "Semi")]
        XCTAssertEqual(SpeedChoice.row(four).map(\.id), ["0.85-reverb", "0.9", "1", "1.25"])
        XCTAssertEqual(SpeedChoice.row(four + [own(1.25, false, "Again")]).count, 4, "one sound twice")
        XCTAssertEqual(SpeedChoice.row([]), [])
        XCTAssertEqual(SpeedChoice.row(SpeedChoice.starters).map(\.speed), SpeedChoice.usual)
        XCTAssertEqual(SpeedChoice.row((0..<12).map { own(0.3 + Double($0) * 0.05, false, "\($0)") }).count, SpeedChoice.room)
    }

    func testTheOneThatPlaysIsLit() {
        let row = SpeedChoice.row([own(1.25, true), own(0.7, true), own(1.1)])
        XCTAssertEqual(SpeedChoice.picked(row, speed: 1.25, reverb: true)?.id, "1.25-reverb")
        XCTAssertEqual(SpeedChoice.picked(row, speed: 1.1, reverb: true)?.id, "1.1", "the speed is the same")
        XCTAssertNil(SpeedChoice.picked(row, speed: 0.7, reverb: false), "it has no echo now")
    }

    /// Whoever has presets gets no others; a number they had put in the old row stays.
    func testComingFromAnOlderBuild() throws {
        let store = try XCTUnwrap(UserDefaults(suiteName: "speedSpotsTest"))
        defer { store.removePersistentDomain(forName: "speedSpotsTest") }
        let mine = [own(0.7), own(1, false, "Normal")]
        XCTAssertEqual(SpeedChoice.moved(from: store, into: mine), mine)
        XCTAssertEqual(SpeedChoice.moved(from: store, into: []), SpeedChoice.starters)
        store.set([0.7, 0.9, 1, 1.1, 1.35, 9], forKey: "speedSpots")
        XCTAssertEqual(SpeedChoice.moved(from: store, into: mine).map(\.speed), [0.7, 1, 1.35])
    }

    func testAPresetTakenOutComesBackAsItWas() {
        let model = AppModel.current ?? AppModel(), before = model.presetList
        // Kept on the phone again as well.
        defer { model.presetList = before; model.movePreset(from: IndexSet(), to: 0) }
        model.presetList = [own(1.25, false, "Fast"), own(1, false, "Normal")]
        model.setSpeed(1.25, reverb: false)
        model.deleteCustomPreset(model.presetList[0])
        XCTAssertEqual(model.presetList.map(\.name), ["Normal"])
        model.keepSound(back: own(1.25, false, "Fast"))
        XCTAssertEqual(model.presetList.map(\.name), ["Normal", "Fast"])
        model.setSpeed(1.4, reverb: true)
        model.keepSound(back: own(1.25, false, "Fast"), over: model.presetList[0])
        XCTAssertEqual(model.presetList.map(\.name), ["1.4× + reverb", "Fast"])
        model.setSpeed(1, reverb: false)
    }

    func testTheStarters() {
        XCTAssertTrue(SpeedChoice.usual.contains(1)); XCTAssertEqual(SpeedChoice.usual, SpeedChoice.usual.sorted())
        XCTAssertLessThan(SpeedChoice.usual.count, SpeedChoice.room, "no place for one of your own")
    }
}
