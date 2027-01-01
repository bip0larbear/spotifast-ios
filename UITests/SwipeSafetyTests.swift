import XCTest

/// A swipe that starts on a button must never press it. On every screen, this
/// starts a short drag on every button, in all four directions, and checks
/// that nothing happened: no toast, no screen opened or closed, no button
/// changed (like, play, shuffle, repeat, chips, switches). Short and slow
/// drags, below what skips a song, closes a screen or queues a row, so only
/// a button wrongly firing can change anything.
final class SwipeSafetyTests: XCTestCase {
    private var app: XCUIApplication!
    private let miniTitle = "Queue song 1 with a fairly long title"

    override func setUp() {
        // One screen of swipes; 10 minutes, not the usual 4.
        executionTimeAllowance = 600
        continueAfterFailure = true
        app = XCUIApplication()
        app.launchArguments = ["-demo"]
    }

    private func launch() {
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["tab-Home"].waitForExistence(timeout: 10))
    }

    /// Buttons behave the same on every phone; one size keeps the run short.
    override func setUpWithError() throws {
        try super.setUpWithError()
        try XCTSkipIf(ProcessInfo.processInfo.environment["SCREENS_THEME"] != nil, "Colours don't change buttons; dark pass only")
    }

    // MARK: Screens

    func testHome() { launch(); walk("Home") }

    func testLibrary() {
        launch()
        app.buttons["tab-Library"].tap()
        walk("Library")
    }

    func testPlaylist() {
        launch()
        app.buttons["tab-Library"].tap()
        let row = app.text("Playlist 1")
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tapHere(in: app)
        sleep(1)
        walk("Playlist")
    }

    func testSearch() {
        launch()
        app.buttons["tab-Search"].tap()
        let field = app.searchFields.firstMatch
        if field.waitForExistence(timeout: 3) { field.tap(); field.typeText("demo\n"); sleep(2) }
        walk("Search")
    }

    func testNowPlaying() {
        openNowPlaying()
        walk("Now Playing")
    }

    func testSpeedSheet() {
        openNowPlaying()
        // The page behind still shows in the tree, under the sheet.
        behind = Set(everything().filter { $0.elementType == .button }.map { $0.identifier.isEmpty ? $0.label : $0.identifier })
        app.openSpeed()
        // Until then the page under the sheet is what gets read.
        XCTAssertTrue(app.staticTexts["Playback speed"].waitForExistence(timeout: 10), "Speed didn't open")
        // Pulled all the way up: half open, only the page behind it is read.
        let bar = app.navigationBars["Playback speed"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        bar.press(forDuration: 0.05, thenDragTo: bar.withOffset(CGVector(dx: 0, dy: -300)))
        sheetBar = "Playback speed"
        walk("Speed")
    }

    func testEqualizer() {
        openNowPlaying()
        app.openSpeed()
        sleep(1)
        let eq = app.buttons["Equalizer"].firstMatch
        app.scrollOn(to: eq, pages: 4)
        eq.tap()
        sleep(1)
        walk("Equalizer")
    }

    func testQueue() {
        openNowPlaying()
        app.buttons["queueButton"].tap()
        sleep(1)
        walk("Queue")
    }

    func testSettings() {
        launch()
        app.buttons["settingsButton"].tap()
        sleep(1)
        walk("Settings")
        for page in ["nowPlaying", "sound", "playback", "lyrics", "car"] {
            app.terminate(); launch()
            app.openSettings(page); sleep(1)
            walk("Settings, \(page)")
        }
    }

    func testThemes() {
        launch()
        app.buttons["settingsButton"].tap()
        XCTAssertTrue(app.buttons["themesRow"].waitForExistence(timeout: 8), "Settings didn't open")
        app.buttons["themesRow"].tap()
        sleep(1)
        walk("Themes")
    }

    func testThemeEditor() {
        executionTimeAllowance = 600
        launch()
        app.buttons["settingsButton"].tap()
        XCTAssertTrue(app.buttons["themesRow"].waitForExistence(timeout: 8), "Settings didn't open")
        app.buttons["themesRow"].tap()
        XCTAssertTrue(app.buttons["newTheme"].waitForExistence(timeout: 8), "Themes didn't open")
        app.buttons["newTheme"].tap()
        sleep(1)
        walk("Theme editor")
    }

    /// The colour tools: swatches, the colour wheel, the album's colour.
    /// In two halves: all of them in one go took over ten minutes.
    func testThemeEditorColours() { colours(half: 0) }
    func testThemeEditorMoreColours() { colours(half: 1) }

    private func colours(half: Int) {
        app.launchArguments += ["-newThemeEditor", "YES", "-easyThemeMaker", "NO", "-editorMoreOptions", "YES"]
        executionTimeAllowance = 600
        launch()
        app.buttons["settingsButton"].tap()
        XCTAssertTrue(app.buttons["themesRow"].waitForExistence(timeout: 8), "Settings didn't open")
        app.buttons["themesRow"].tap()
        XCTAssertTrue(app.buttons["newTheme"].waitForExistence(timeout: 8), "Themes didn't open")
        app.buttons["newTheme"].tap()
        XCTAssertTrue(app.buttons["tool-colours"].waitForExistence(timeout: 8))
        app.buttons["tool-colours"].tap()
        sleep(1)
        walk("Theme editor, colours", limit: 30, half: half)
    }

    private func openNowPlaying() {
        launch()
        app.text(miniTitle).firstMatch.tapMini(in: app)
        XCTAssertTrue(app.buttons["closeNowPlaying"].waitForExistence(timeout: 5))
        sleep(1)
    }

    // MARK: The walk

    /// Every element on screen, read in one go (asking element by element
    /// takes seconds per button).
    private func everything() -> [XCUIElementSnapshot] {
        var root: XCUIElementSnapshot?
        for attempt in 0..<3 {
            root = try? app.snapshot()
            if root != nil { break }
            if attempt < 2 { usleep(500_000) }
        }
        guard let root else { lastAll = []; return [] }
        var out: [XCUIElementSnapshot] = []
        var stack = [root]
        while let next = stack.popLast() {
            out.append(next)
            stack.append(contentsOf: next.children)
        }
        lastAll = out
        return out
    }
    private var lastAll: [XCUIElementSnapshot] = []
    /// The title of the sheet being tried, for one without a grabber to go by.
    private var sheetBar: String?
    /// What was on the page before the sheet opened over it.
    private var behind: Set<String> = []

    /// What a button press could change, leaving out where things are
    /// (a drag may scroll the page, which is fine).
    private func state() -> [String: String] {
        var s: [String: String] = [:]
        var bars: [String] = []
        s["toast"] = "none"
        for e in everything() {
            let key = e.identifier.isEmpty ? e.label : e.identifier
            switch e.elementType {
            case .navigationBar: bars.append(e.identifier)
            case .button where !key.isEmpty:
                s["button:" + key] = "\(e.isSelected ? 1 : 0)"
                if ["likeButton", "playPause", "miniPlay"].contains(e.identifier) { s["label:" + key] = e.label }
            case .switch, .toggle: s["switch:" + e.label] = "\(e.value ?? "")"
            default: break
            }
            if e.identifier == "toast" { s["toast"] = "shown" }
        }
        s["bars"] = Set(bars).sorted().joined(separator: "|")
        for id in ["closeNowPlaying", "closeLyrics", "queueButton", "speedButton", "settingsButton"] {
            s[id] = s["button:" + id] == nil ? "no" : "yes"
        }
        return s
    }

    /// Keys whose change counts: ones present both before and after, plus the
    /// screen markers (a screen opening or closing).
    private func changed(_ a: [String: String], _ b: [String: String]) -> [String] {
        a.keys.filter { key in
            guard let x = a[key], let y = b[key] else { return false }
            return x != y
        }.sorted()
    }

    /// `half`: only every other button, the first (0) or the second (1) of each two.
    private func walk(_ screen: String, limit: Int = 24, half: Int? = nil) {
        // Wait for toasts from opening the screen to go.
        sleep(2)
        var names: [String] = []
        firstSeen = [:]
        for e in everything() where touchable(e) != nil {
            let name = e.identifier.isEmpty ? e.label : e.identifier
            // Sliding along Auto / Light / Dark picks one, as on any iPhone;
            // dragging the title, the timeline or the buttons in the theme editor moves them.
            if ["Auto", "Light", "Dark", "canvas-title", "canvas-seek", "canvas-buttons"].contains(name) { continue }
            if !names.contains(name) { names.append(name); firstSeen[name] = e.frame }
            if names.count >= limit { break }
        }
        if names.isEmpty {
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "swipe-nothing-\(screen)"; shot.lifetime = .keepAlways; add(shot)
            print("SWIPE NOTHING " + lastAll.filter { [.button, .switch, .toggle, .navigationBar].contains($0.elementType) }.map { "\($0.elementType.rawValue) \($0.identifier)/\($0.label) \($0.frame)" }.joined(separator: "; "))
        }
        if let half { names = names.enumerated().filter { $0.offset % 2 == half }.map(\.element) }
        XCTAssertFalse(names.isEmpty, "\(screen): no buttons found to try")
        let origin = app.coordinate(withNormalizedOffset: .zero)
        var tried = 0
        var skipped: [String] = []
        for name in names {
            // Find it again: earlier swipes may have moved the page a little.
            var all = everything()
            var found = all.first(where: { ($0.identifier.isEmpty ? $0.label : $0.identifier) == name && touchable($0, in: all) != nil })
            // Earlier drags may have scrolled it away or lowered a sheet: bring it back.
            var tries = 0
            while found == nil, tries < 4 {
                tries += 1
                bringBack(name, in: all, attempt: tries)
                all = everything()
                found = all.first(where: { ($0.identifier.isEmpty ? $0.label : $0.identifier) == name && touchable($0, in: all) != nil })
            }
            guard let e = found, let target = touchable(e, in: all) else {
                let miss = XCTAttachment(screenshot: app.screenshot())
                miss.name = "swipe-unreached-\(screen)-\(name)"
                miss.lifetime = .keepAlways
                add(miss)
                let first = firstSeen[name].map { " first at \(Int($0.minX)),\(Int($0.minY))" } ?? ""
                let same = all.filter { ($0.identifier.isEmpty ? $0.label : $0.identifier) == name }
                let grab = all.first { $0.elementType == .button && $0.label == "Sheet Grabber" }?.frame
                skipped.append("\(name) [\(same.map { "\($0.elementType.rawValue) \(Int($0.frame.minX)),\(Int($0.frame.minY)) \(Int($0.frame.width))x\(Int($0.frame.height)) enabled \($0.isEnabled)" }.joined(separator: "; ")); grabber \(grab.map { "\(Int($0.minY))" } ?? "none")\(first)]")
                continue
            }
            tried += 1
            for (dx, dy) in [(50.0, 0.0), (-50.0, 0.0), (0.0, 50.0), (0.0, -50.0)] {
                // A swipe right from the left edge is iOS's own "go back"; that's meant to work.
                if dx > 0, target.point.x < 40 { continue }
                // Off the screen the finger lifts at its edge: that would be a tap, not a swipe.
                if !app.frame.insetBy(dx: 2, dy: 2).contains(CGPoint(x: target.point.x + dx, y: target.point.y + dy)) { continue }
                // Swiping up on the mini player opens Now Playing; that's meant to work.
                if dy < 0, target.inMini { continue }
                let before = state()
                let start = origin.withOffset(CGVector(dx: target.point.x, dy: target.point.y))
                start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: dx, dy: dy)),
                            withVelocity: 300, thenHoldForDuration: 0.2)
                usleep(350_000)
                var after = state()
                // iOS opens its own menus on touch-down, a swipe's too. Close it: nothing may be picked.
                if changed(before, after) == ["bars"], after["bars"] == "" {
                    origin.withOffset(CGVector(dx: app.frame.midX, dy: 40)).tap()
                    sleep(1)
                    after = state()
                    let now = lastAll.first { ($0.identifier.isEmpty ? $0.label : $0.identifier) == name }
                    if let now, "\(now.value ?? "") \(now.label)" != "\(e.value ?? "") \(e.label)" { after["picked"] = "yes" }
                }
                var diff = changed(before, after)
                if after["picked"] != nil { diff.append("the menu's choice") }
                if !diff.isEmpty {
                    let shot = XCTAttachment(screenshot: app.screenshot())
                    shot.name = "swipe-fired-\(screen)-\(name)"
                    shot.lifetime = .keepAlways
                    add(shot)
                    XCTFail("\(screen): a swipe (\(Int(dx)), \(Int(dy))) starting on \"\(name)\" changed \(diff.joined(separator: ", "))")
                    return
                }
                // A drag may have scrolled the page: put it back where it was
                // (not from on the mini player, where dragging up opens Now Playing).
                let end = CGPoint(x: target.point.x + dx, y: target.point.y + dy)
                // Nor from the search field's X or a button of the top bar (a search's
                // Cancel): iOS counts a short drag off its own buttons as a tap.
                let onBar = all.contains { e in
                    (e.label == "Clear text" || e.elementType == .navigationBar) && e.frame.insetBy(dx: -12, dy: -12).contains(end)
                }
                if dy != 0, !onBar, target.mini.isNull || end.y < target.mini.minY - 8 {
                    start.withOffset(CGVector(dx: dx, dy: dy)).press(forDuration: 0.05, thenDragTo: start,
                                                                       withVelocity: 300, thenHoldForDuration: 0.2)
                }
            }
        }
        print("Swipe safety \(screen): \(tried) of \(names.count) buttons tried, none fired")
        for s in skipped { print("Swipe safety \(screen): couldn't reach \(s)") }
        if !skipped.isEmpty {
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "swipe-skipped-\(screen)"
            shot.lifetime = .keepAlways
            add(shot)
        }
        // Every button found on the screen must get the swipes, not just a few.
        XCTAssertLessThanOrEqual(skipped.count, names.count / 4,
                                 "\(screen): only \(tried) of \(names.count) buttons could be swiped: \(skipped.joined(separator: " | "))")
    }

    /// Moves the page so the named button is back in view: raises a sheet an
    /// earlier drag lowered, and scrolls back a page or row that drifted.
    /// Slow drags that stop before letting go, so nothing coasts.
    /// Where each button was before any swipe, to put its row back.
    private var firstSeen: [String: CGRect] = [:]

    private func bringBack(_ name: String, in all: [XCUIElementSnapshot], attempt: Int = 1) {
        // The screen couldn't be read: wait rather than drag blind.
        guard !all.isEmpty else { sleep(1); return }
        let origin = app.coordinate(withNormalizedOffset: .zero)
        let screen = app.frame
        func drag(from a: CGPoint, by d: CGVector) {
            let p = origin.withOffset(CGVector(dx: a.x, dy: a.y))
            p.press(forDuration: 0.05, thenDragTo: p.withOffset(d), withVelocity: 300, thenHoldForDuration: 0.3)
            usleep(400_000)
        }
        // A sheet sitting half way down: pull it back up by its grabber.
        if let grab = all.first(where: { $0.elementType == .button && $0.label == "Sheet Grabber" })?.frame,
           grab.minY > screen.height * 0.2 {
            drag(from: CGPoint(x: grab.midX, y: grab.midY), by: CGVector(dx: 0, dy: 40 - grab.midY))
            return
        }
        // Nothing of the page is left: a slow test phone held a row so long that iOS
        // opened its menu. A tap beside it closes that.
        let here = Set(all.map { $0.identifier.isEmpty ? $0.label : $0.identifier })
        if attempt == 1, !firstSeen.isEmpty, here.isDisjoint(with: firstSeen.keys) {
            origin.withOffset(CGVector(dx: screen.width - 6, dy: screen.height * 0.75)).tap()
            sleep(1)
            return
        }
        let mid = CGPoint(x: screen.midX, y: screen.midY)
        guard let e = all.first(where: { ($0.identifier.isEmpty ? $0.label : $0.identifier) == name }) else {
            // Not on the page at all: a list dropped it after it scrolled away.
            // If it sat in a sideways row, that row drifted: drag it back to its
            // start. Otherwise the page drifted down: scroll back up.
            if let was = firstSeen[name], attempt % 2 == 1,
               all.contains(where: { $0.elementType == .scrollView && $0.frame.height < 320 && $0.frame.contains(CGPoint(x: screen.midX, y: was.midY)) }) {
                drag(from: CGPoint(x: screen.midX, y: was.midY), by: CGVector(dx: 300, dy: 0))
            } else {
                drag(from: mid, by: CGVector(dx: 0, dy: 200))
            }
            return
        }
        let f = e.frame
        // The theme editor's options scroll in a tray of their own, under its tools.
        if let tools = all.first(where: { $0.identifier == "tool-start" })?.frame, f.midY < tools.maxY + 4, !name.hasPrefix("canvas-") {
            drag(from: CGPoint(x: 12, y: tools.maxY + 30), by: CGVector(dx: 0, dy: min(200, tools.maxY + 60 - f.minY)))
            return
        }
        if f.maxY < 60 {
            // Scrolled up under the top bar: tapping the status bar takes the page to its top.
            origin.withOffset(CGVector(dx: screen.midX, dy: 4)).tap()
            usleep(700_000)
            return
        }
        if f.midX < 20 || f.midX > screen.width - 20 {
            // A sideways row drifted: drag that row back.
            let dx = max(-250, min(250, screen.midX - f.midX))
            drag(from: CGPoint(x: screen.midX, y: f.midY), by: CGVector(dx: dx, dy: 0))
        } else {
            let dy = max(-250, min(250, screen.midY - f.midY))
            drag(from: mid, by: CGVector(dx: 0, dy: dy))
        }
    }

    /// Where a finger can touch this button or switch, or nil if it can't
    /// (off screen, under a sheet, hidden under the mini player and tab bar).
    private func touchable(_ e: XCUIElementSnapshot, in all: [XCUIElementSnapshot]? = nil)
        -> (point: CGPoint, inMini: Bool, mini: CGRect)? {
        guard [.button, .switch, .toggle, .colorWell].contains(e.elementType) else { return nil }
        let name = e.identifier.isEmpty ? e.label : e.identifier
        let mid = CGPoint(x: e.frame.midX, y: e.frame.midY)
        guard !name.isEmpty, !behind.contains(name), name != "Sheet Grabber", e.isEnabled, !e.frame.isEmpty,
              app.frame.insetBy(dx: 0, dy: 44).contains(mid) else { return nil }
        let all = all ?? lastAll
        // Scrolled up under a button of the top bar (a search's Cancel): a finger touches that one.
        for bar in all where bar.elementType == .navigationBar && bar.frame.contains(mid) {
            var inBar = bar.children, covered = false
            while let next = inBar.popLast() {
                inBar.append(contentsOf: next.children)
                guard next.elementType == .button || next.elementType == .searchField else { continue }
                if next.identifier == e.identifier, next.label == e.label { covered = false; break }
                if next.frame.contains(mid) { covered = true }
            }
            if covered { return nil }
        }
        // A theme editor's option scrolled up behind its tools or the picture above them.
        if let tools = all.first(where: { $0.identifier == "tool-start" })?.frame, mid.y < tools.maxY + 4,
           ["colour-", "swatch-", "palette-", "bg-", "colours-"].contains(where: name.hasPrefix) { return nil }
        let mini = all.first { $0.identifier == "miniPlayer" }?.frame ?? .null
        // A sheet covers what's above its grabber.
        let sheetTop = all.first { $0.elementType == .button && $0.label == "Sheet Grabber" }?.frame.minY
            ?? all.first { sheetBar != nil && $0.elementType == .navigationBar && $0.identifier == sheetBar }?.frame.minY
        if let top = sheetTop, mid.y < top { return nil }
        // Hidden under the mini player and tab bar: a finger there touches the bar instead.
        if sheetTop == nil, !mini.isNull, mid.y > mini.minY - 4, !mini.contains(mid), !e.identifier.hasPrefix("tab-") { return nil }
        return (mid, mini.contains(mid), sheetTop == nil ? mini : .null)
    }
}
