import XCTest
@testable import Spotifast

final class FreshStartTests: XCTestCase {
    private var library: URL!
    private var settings: UserDefaults!
    private var secrets: [String: String] = [:]
    private let domain = "fresh-start-tests"
    private var support: URL { library.appendingPathComponent("Application Support") }
    private var caches: URL { library.appendingPathComponent("Caches") }

    override func setUpWithError() throws {
        library = FileManager.default.temporaryDirectory.appendingPathComponent("fresh-" + UUID().uuidString)
        for folder in [support, caches] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        settings = UserDefaults(suiteName: domain)
        settings.setPersistentDomain(["theme": "disc", "presets": [0.9, 1.1]], forName: domain)
        secrets = ["spotify": "play", "web-tokens": "browse"]
        try "queue".write(to: support.appendingPathComponent("session.json"), atomically: true, encoding: .utf8)
        try "words".write(to: caches.appendingPathComponent("lyrics.json"), atomically: true, encoding: .utf8)
    }

    override func tearDown() { settings.removePersistentDomain(forName: domain); try? FileManager.default.removeItem(at: library) }

    private var fresh: FreshStart {
        FreshStart(library: library, folders: [support, caches], settings: settings, domain: domain,
                   vault: .init(load: { self.secrets[$0] }, save: { self.secrets[$1] = $0 }, delete: { self.secrets[$0] = nil }))
    }
    private func text(_ folder: URL, _ name: String) -> String? { try? String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8) }
    private func allMine(_ line: UInt = #line) {
        XCTAssertEqual(settings.string(forKey: "theme"), "disc", line: line)
        XCTAssertEqual(settings.array(forKey: "presets") as? [Double], [0.9, 1.1], line: line)
        XCTAssertEqual(secrets, ["spotify": "play", "web-tokens": "browse"], line: line)
        XCTAssertEqual(text(support, "session.json"), "queue", line: line)
        XCTAssertEqual(text(caches, "lyrics.json"), "words", line: line)
        XCTAssertFalse(fresh.isAway, line: line)
    }

    func testNothingHappensUnasked() { fresh.run(); allMine() }

    func testANewUserAndBack() throws {
        XCTAssertTrue(fresh.ask(.aside))
        allMine()
        fresh.run()
        XCTAssertTrue(fresh.isAway)
        XCTAssertNil(settings.string(forKey: "theme"))
        XCTAssertNil(secrets["spotify"]); XCTAssertNil(secrets["web-tokens"])
        XCTAssertNil(text(support, "session.json")); XCTAssertNil(text(caches, "lyrics.json"))
        // What the new user makes, over the same names and new ones.
        settings.set("glass", forKey: "theme"); settings.set(true, forKey: "setupDone")
        secrets["spotify"] = "other"
        try "new".write(to: support.appendingPathComponent("session.json"), atomically: true, encoding: .utf8)
        try "new".write(to: support.appendingPathComponent("extra.json"), atomically: true, encoding: .utf8)
        fresh.run()
        XCTAssertEqual(settings.string(forKey: "theme"), "glass", "a plain start brought things back")
        XCTAssertTrue(fresh.ask(.back)); fresh.run()
        allMine()
        XCTAssertNil(text(support, "extra.json")); XCTAssertFalse(settings.bool(forKey: "setupDone"))
    }

    /// Closed in the middle: the next start goes on, and nothing is lost.
    func testClosedHalfway() throws {
        XCTAssertTrue(fresh.ask(.aside)); fresh.run()
        let step = library.appendingPathComponent("Set aside/step.txt")
        // As if it closed before the last word of putting aside.
        try "putting".write(to: step, atomically: true, encoding: .utf8)
        fresh.run()
        XCTAssertTrue(fresh.isAway)
        // And in the middle of coming back, one file already home.
        try "returning".write(to: step, atomically: true, encoding: .utf8)
        try FileManager.default.moveItem(at: library.appendingPathComponent("Set aside/Caches/lyrics.json"), to: caches.appendingPathComponent("lyrics.json"))
        fresh.run()
        allMine()
    }

    /// A sign-in that can't be kept elsewhere stays where it is.
    func testASignInIsNeverLost() {
        XCTAssertTrue(fresh.ask(.aside))
        FreshStart(library: library, folders: [support, caches], settings: settings, domain: domain,
                   vault: .init(load: { self.secrets[$0] }, save: { _, _ in }, delete: { self.secrets[$0] = nil })).run()
        XCTAssertEqual(secrets["spotify"], "play"); XCTAssertEqual(secrets["web-tokens"], "browse")
    }

    func testEraseLeavesNothingButNeverWhatIsAside() {
        XCTAssertTrue(fresh.ask(.aside)); fresh.run()
        XCTAssertTrue(fresh.ask(.erase)); fresh.run()
        XCTAssertTrue(fresh.isAway, "erased what was put aside")
        XCTAssertTrue(fresh.ask(.back)); fresh.run()
        allMine()
        XCTAssertTrue(fresh.ask(.erase)); fresh.run()
        XCTAssertTrue(secrets.isEmpty)
        XCTAssertNil(settings.string(forKey: "theme"))
        XCTAssertNil(text(support, "session.json")); XCTAssertNil(text(caches, "lyrics.json"))
    }

    func testOnlySomeoneNewSeesTheSetup() {
        XCTAssertTrue(Setup.isNew(done: false, theme: nil, signedIn: false))
        XCTAssertFalse(Setup.isNew(done: true, theme: nil, signedIn: false))
        XCTAssertFalse(Setup.isNew(done: false, theme: "disc", signedIn: false))
        XCTAssertFalse(Setup.isNew(done: false, theme: nil, signedIn: true))
    }

    @MainActor func testOursIsTheFirstLookAndAllAreThere() {
        XCTAssertEqual(Setup.looks.map(\.theme.id), ["cover", "midnight", "moving-glass", "ember-night"])
        XCTAssertNotNil(Sample.cover)
    }

    func testAClientIDIsFoundInWhatWasCopied() {
        let id = "0123456789abcdef0123456789ABCDEF"
        XCTAssertEqual(KeyPage.key(in: " Client ID: \(id)\n"), id)
        XCTAssertNil(KeyPage.key(in: String(id.dropLast())))
        XCTAssertNil(KeyPage.key(in: "spotifast://auth"))
    }
}
