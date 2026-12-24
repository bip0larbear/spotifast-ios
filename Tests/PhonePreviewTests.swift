import XCTest
@testable import Spotifast

/// The theme editor's preview is the real screen, and every option it lights
/// can be seen there.
@MainActor final class PhonePreviewTests: XCTestCase {
    private func spec(_ change: (inout ThemeSpec) -> Void = { _ in }) -> ThemeSpec {
        var s = ThemeSpec(from: .midnight, id: "custom-test", name: "Test")
        change(&s)
        return s
    }

    private func pick(_ from: ThemeSpec, _ change: (inout ThemeSpec) -> Void) -> ThemeSpec {
        var next = from
        change(&next)
        next.settle(from: from)
        return next
    }

    func testTheLyricLaneBringsTheSlidingWaveform() {
        let lane = pick(spec { $0.seekBar = "wave" }) { $0.waveBubbles = true }
        XCTAssertEqual(lane.seekBar, "mirror")
        XCTAssertEqual(lane.waveScroll, true)
        XCTAssertEqual(lane.waveBubbles, true)
        // Another seek bar, or no sliding: the lane can't show, so it isn't lit.
        let line = pick(lane) { $0.seekBar = "line" }
        XCTAssertEqual(line.waveBubbles, false)
        XCTAssertEqual(line.waveScroll, false)
        XCTAssertEqual(pick(lane) { $0.waveScroll = false }.waveBubbles, false)
    }

    func testOtherOptionsBringWhatTheyNeed() {
        let arc = pick(spec()) { $0.seekBar = "arc" }
        XCTAssertEqual(arc.layout, "disc")
        XCTAssertEqual(pick(arc) { $0.layout = "classic" }.seekBar, "line")
        let drift = pick(spec()) { $0.artDrift = true }
        XCTAssertEqual(drift.layout, "fullArt")
        let blur = pick(drift) { $0.artBlur = true }
        XCTAssertEqual(blur.layout, "classic")
        XCTAssertEqual(blur.artDrift, false)
    }

    func testBuiltInThemesAreLeftAsTheyAre() {
        for look in Theme.builtIn {
            let before = ThemeSpec(from: look, id: "custom-test", name: look.name)
            var after = before
            after.dropHidden()
            XCTAssertEqual(before, after, "\(look.name) has an option on that can't show")
        }
    }

    func testPartsUnderTheBarsCannotBeTouched() {
        let size = CGSize(width: 200, height: 400)
        let parts = [
            PreviewPart(tool: .title, id: "screen-text", frame: CGRect(x: 10, y: 50, width: 60, height: 10)),
            PreviewPart(tool: .title, id: "screen-text", frame: CGRect(x: 10, y: 350, width: 60, height: 10)),
            PreviewPart(tool: .title, id: "screen-text", frame: CGRect(x: 10, y: 500, width: 60, height: 10)),
            PreviewPart(tool: .background, id: PreviewPart.miniId, frame: CGRect(x: 5, y: 330, width: 190, height: 30)),
        ]
        let found = PreviewPart.reachable(parts, in: size)
        XCTAssertEqual(found.map(\.id), [PreviewPart.miniId, "screen-text"], "biggest first, hidden rows left out")
    }

    func testTheSampleSongHasEverythingAndIsNeverTheRealPlayer() {
        let real = AppModel.current
        let sample = AppModel.sample
        XCTAssertTrue(AppModel.current === real, "the sample took the player's place")
        XCTAssertNil(sample.engine)
        XCTAssertFalse(sample.title.isEmpty)
        XCTAssertNotNil(sample.coverUrl)
        XCTAssertNotNil(sample.waveform)
        XCTAssertEqual(sample.nowLiked, true, "its heart must not ask Spotify")
        XCTAssertFalse(Sample.lyrics(for: sample.uri)?.isEmpty ?? true)
        XCTAssertNil(Sample.lyrics(for: "spotify:track:other"))
    }

    /// A name in the small picture is only a few points high: a touch just
    /// beside it still means it, and an empty spot the backdrop.
    func testATouchBesideASmallPartStillPicksIt() {
        let name = PreviewPart(tool: .title, id: "name", frame: CGRect(x: 40, y: 100, width: 40, height: 7))
        let cover = PreviewPart(tool: .cover, id: "cover", frame: CGRect(x: 0, y: 90, width: 30, height: 30))
        let inside = PreviewPart(tool: .colours, id: "inside", frame: CGRect(x: 10, y: 100, width: 10, height: 10))
        let parts = [cover, inside, name]
        func at(_ x: CGFloat, _ y: CGFloat) -> String? { PreviewPart.at(CGPoint(x: x, y: y), in: parts)?.id }
        XCTAssertEqual(at(60, 103), "name")
        XCTAssertEqual(at(60, 112), "name", "just under it")
        XCTAssertEqual(at(15, 105), "inside", "the smaller one lies on top")
        XCTAssertEqual(at(33, 95), "cover", "the nearest")
        XCTAssertNil(at(60, 140))
    }
}
