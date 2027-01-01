import XCTest

/// The other half of the swipe rule: a drag that starts on a button (a row, a
/// chip, a cover) must still scroll whatever the button sits in. Only the
/// button's own action is skipped, never the scroll. On every screen that
/// scrolls, this drags from a button in the middle of the page and checks the
/// page moved; and drags sideways from a button in each sideways row.
final class ScrollFromButtonTests: XCTestCase {
    private var app: XCUIApplication!
    private let miniTitle = "Queue song 1 with a fairly long title"

    override func setUp() {
        executionTimeAllowance = 300
        continueAfterFailure = true
        app = XCUIApplication()
        app.launchArguments = ["-demo"]
    }

    private func launch() {
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["tab-Home"].waitForExistence(timeout: 10))
    }

    // MARK: Screens

    func testHome() { launch(); check("Home") }

    func testLibrary() {
        launch()
        app.buttons["tab-Library"].tap()
        sleep(1)
        check("Library")
    }

    func testPlaylist() {
        launch()
        app.buttons["tab-Library"].tap()
        let row = app.text("Playlist 1")
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tapHere(in: app)
        sleep(1)
        check("Playlist")
    }

    func testSearch() {
        launch()
        app.buttons["tab-Search"].tap()
        let field = app.searchFields.firstMatch
        if field.waitForExistence(timeout: 3) { field.tap(); field.typeText("demo\n"); sleep(2) }
        check("Search")
    }

    /// The page from the bug report: an artist, every row a button.
    func testArtist() {
        launch()
        app.buttons["tab-Search"].tap()
        let field = app.searchFields.firstMatch
        if field.waitForExistence(timeout: 3) { field.tap(); field.typeText("demo\n"); sleep(2) }
        let artist = app.text("Artist 1").firstMatch
        XCTAssertTrue(artist.waitForExistence(timeout: 5), "no artist in the search results")
        artist.tapHere(in: app)
        sleep(2)
        check("Artist")
    }

    func testAlbum() {
        launch()
        app.buttons["tab-Library"].tap()
        let chip = app.buttons["Albums"].firstMatch
        if chip.waitForExistence(timeout: 3) { chip.tap(); sleep(1) }
        let album = app.text("Album 1").firstMatch
        XCTAssertTrue(album.waitForExistence(timeout: 5))
        album.tapHere(in: app)
        sleep(1)
        check("Album")
    }

    func testQueue() {
        openNowPlaying()
        app.buttons["queueButton"].tap()
        sleep(1)
        check("Queue")
    }

    func testSettings() {
        launch()
        app.buttons["settingsButton"].tap()
        sleep(1)
        check("Settings")
        for page in ["nowPlaying", "sound"] {
            app.terminate(); launch()
            app.openSettings(page); sleep(1)
            check("Settings, \(page)")
        }
    }

    func testThemes() {
        launch()
        app.buttons["settingsButton"].tap()
        app.buttons["themesRow"].tap()
        sleep(1)
        check("Themes")
    }

    func testThemeEditor() {
        launch()
        app.buttons["settingsButton"].tap()
        app.buttons["themesRow"].tap()
        app.buttons["newTheme"].tap()
        sleep(1)
        check("Theme editor")
    }

    private func openNowPlaying() {
        launch()
        app.text(miniTitle).firstMatch.tapMini(in: app)
        XCTAssertTrue(app.buttons["closeNowPlaying"].waitForExistence(timeout: 5))
        sleep(1)
    }

    // MARK: The check

    private func snapshotAll() -> [XCUIElementSnapshot] {
        var root: XCUIElementSnapshot?
        for _ in 0..<3 {
            root = try? app.snapshot()
            if root != nil { break }
            usleep(500_000)
        }
        guard let root else { return [] }
        var out: [XCUIElementSnapshot] = []
        var stack = [root]
        while let next = stack.popLast() { out.append(next); stack.append(contentsOf: next.children) }
        return out
    }

    private func key(_ e: XCUIElementSnapshot) -> String { e.identifier.isEmpty ? e.label : e.identifier }

    /// Where a named button is now, if it's on the page.
    private func frame(of name: String) -> CGRect? {
        snapshotAll().first { $0.elementType == .button && key($0) == name }?.frame
    }

    private func drag(from p: CGPoint, by d: CGVector) {
        let start = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: p.x, dy: p.y))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(d), withVelocity: 600, thenHoldForDuration: 0.2)
        usleep(500_000)
    }

    private func picture(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func check(_ screen: String) {
        let all = snapshotAll()
        let screenFrame = app.frame
        let mini = all.first { $0.identifier == "miniPlayer" }?.frame ?? .null
        let grabber = all.first { $0.elementType == .button && $0.label == "Sheet Grabber" }?.frame
        let top = max(screenFrame.minY + 120, (grabber?.maxY ?? 0) + 80)
        let bottom = (mini.isNull ? screenFrame.maxY - 100 : mini.minY - 20)
        // Only names used once: a drag is followed by finding the button again.
        let counts = Dictionary(all.filter { $0.elementType == .button }.map { (key($0), 1) }, uniquingKeysWith: +)
        // Bars stay where they are, wherever on the page they sit (the queue's
        // is above its song controls).
        let bars = all.filter { [.toolbar, .navigationBar, .tabBar].contains($0.elementType) }.map(\.frame)
        let buttons = all.filter { button in counts[key(button), default: 0] == 1 && !bars.contains { $0.contains(CGPoint(x: button.frame.midX, y: button.frame.midY)) } }.filter {
            $0.elementType == .button && !key($0).isEmpty && $0.label != "Sheet Grabber"
                && !$0.identifier.hasPrefix("tab-") && !["miniPlayer", "saveQueue", "clearUpcoming"].contains($0.identifier) && !$0.frame.isEmpty
                && !$0.frame.intersects(mini)
        }
        // The queue's two buttons float over its rows: the finger goes on a row
        // that stands clear of them.
        let floating = all.filter { ["saveQueue", "clearUpcoming"].contains($0.identifier) && !$0.frame.isEmpty }.map { $0.frame.insetBy(dx: -400, dy: -12) }
        func inMiddle(_ f: CGRect) -> Bool { !floating.contains { $0.contains(CGPoint(x: f.midX, y: f.midY)) } && f.midY > top && f.midY < bottom && f.midX > 40 && f.midX < screenFrame.maxX - 40 }

        // Up and down: drag up from a button in the middle of the page.
        // A page that fits its screen or sheet (common on iPad) has nothing to
        // scroll; only what's in the button's own scroll view counts, not the
        // page behind a sheet.
        func holderOf(_ b: XCUIElementSnapshot) -> XCUIElementSnapshot? {
            let c = CGPoint(x: b.frame.midX, y: b.frame.midY)
            return all.filter { [.scrollView, .table, .collectionView].contains($0.elementType) && $0.frame.height >= 320 && ($0.frame.contains(c) || $0.frame.intersects(b.frame)) }
                .min { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
        }
        // Well inside its own scroll view too: an iPad sheet ends mid-screen.
        func wellInside(_ b: XCUIElementSnapshot) -> Bool {
            guard let h = holderOf(b) else { return true }
            let visible = h.frame.intersection(screenFrame).insetBy(dx: 0, dy: 50)
            return visible.contains(CGPoint(x: b.frame.midX, y: b.frame.midY))
        }
        func runsPast(_ b: XCUIElementSnapshot) -> Bool {
            // Not in a page that scrolls at all (the theme editor's tools).
            guard let holder = holderOf(b) else { return false }
            var pool: [XCUIElementSnapshot] = []
            var st = holder.children
            while let n = st.popLast() { pool.append(n); st.append(contentsOf: n.children) }
            let edge = min(holder.frame.maxY, screenFrame.maxY)
            return pool.contains { !$0.frame.isEmpty && $0.frame.minY > edge - 5 && $0.frame.minY < screenFrame.maxY * 4
                && !$0.frame.intersects(mini) && !$0.identifier.hasPrefix("tab-") }
        }
        if let b = buttons.first(where: { inMiddle($0.frame) && $0.frame.height < 200 && wellInside($0) }), !runsPast(b) {
            print("Scroll from a button \(screen): the page fits the screen, nothing to scroll")
        } else if let b = buttons.first(where: { inMiddle($0.frame) && $0.frame.height < 200 && wellInside($0) }) {
            let name = key(b), before = b.frame
            drag(from: CGPoint(x: before.midX, y: before.midY), by: CGVector(dx: 0, dy: -220))
            // Long lists draw only the rows on screen, so the same name can
            // come back on a later row: stuck means one is still where it was.
            let nowAt = snapshotAll().filter { $0.elementType == .button && key($0) == name }.map(\.frame)
            let after = nowAt.min { abs($0.midY - before.midY) < abs($1.midY - before.midY) }
            let moved = after.map { abs(before.midY - $0.midY) } ?? .infinity
            if moved < 60 {
                picture("scroll-stuck-\(screen)-\(name)")
                XCTFail("\(screen): dragging up from \"\(name)\" didn't scroll the page (moved \(Int(moved)) pt; was at \(before), then \(after.map { "\($0)" } ?? "gone"); mini \(mini); screen \(screenFrame); type \(b.elementType.rawValue) id '\(b.identifier)' label '\(b.label)'; same name: \(all.filter { key($0) == name }.map { "\($0.elementType.rawValue)@\(Int($0.frame.minY))" }))")
            } else {
                print("Scroll from a button \(screen): dragging from \"\(name)\" scrolled \(moved == .infinity ? "it off screen" : "\(Int(moved)) pt")")
            }
            // Back to where it was, for the sideways check.
            drag(from: CGPoint(x: screenFrame.midX, y: before.midY - 220 < top ? top : before.midY - 220), by: CGVector(dx: 0, dy: 220))
        } else {
            print("Scroll from a button \(screen): no button in the middle of the page to drag from")
        }

        // Sideways rows (chips, covers): a button wider rows push past the edge.
        let rows = snapshotAll().filter { $0.elementType == .scrollView && $0.frame.height < 320
            && $0.frame.width > screenFrame.width * 0.8 && inMiddle($0.frame) }
        for row in rows {
            let inside = buttons.filter { row.frame.contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY)) }
            // A sideways row holds its buttons on one line; anything else isn't one.
            guard let lowest = inside.map({ $0.frame.minY }).min(), let highest = inside.map({ $0.frame.minY }).max(),
                  highest - lowest < 60 else { continue }
            // Only rows that run past the edge can scroll.
            guard let last = inside.map({ $0.frame.maxX }).max(), last > screenFrame.maxX + 10,
                  let b = inside.first(where: { $0.frame.midX > 40 && $0.frame.midX < screenFrame.maxX - 60 }) else { continue }
            let name = key(b), before = b.frame
            drag(from: CGPoint(x: before.midX, y: before.midY), by: CGVector(dx: -160, dy: 0))
            let after = frame(of: name)
            let moved = after.map { before.midX - $0.midX } ?? .infinity
            // A row with little left to show can't move further than that.
            if moved < min(50, last - screenFrame.maxX) {
                picture("scroll-stuck-\(screen)-row-\(name)")
                XCTFail("\(screen): dragging left from \"\(name)\" didn't scroll its row (moved \(Int(moved)) pt)")
            } else {
                print("Scroll from a button \(screen): sideways from \"\(name)\" scrolled its row")
            }
        }
    }
}
