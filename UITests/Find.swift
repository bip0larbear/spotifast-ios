import XCTest

extension XCUIApplication {
    /// Elements showing this text: a text on its own, or a button that starts
    /// with it (a button reads all its text as one label, "Playlist 1, 20 songs").
    func texts(_ text: String) -> XCUIElementQuery {
        descendants(matching: .any).matching(NSPredicate(
            format: "(elementType == %d OR elementType == %d) AND (label == %@ OR label BEGINSWITH %@ OR identifier == %@)",
            XCUIElement.ElementType.staticText.rawValue, XCUIElement.ElementType.button.rawValue,
            text, text + ", ", text))
    }

    /// The first element showing this text (see `texts`).
    func text(_ text: String) -> XCUIElement { texts(text).firstMatch }

    /// Every text and button label on screen.
    var labelled: XCUIElementQuery {
        descendants(matching: .any).matching(NSPredicate(
            format: "elementType == %d OR elementType == %d",
            XCUIElement.ElementType.staticText.rawValue, XCUIElement.ElementType.button.rawValue))
    }
}

extension XCUIApplication {
    /// One page on or back, and at rest: a tap while it still glides lands
    /// on whatever has moved under it.
    func scrollOn() { swipeUp(); usleep(500_000) }
    /// A page of switches, from Settings' first page.
    func openSettings(_ page: String) {
        buttons["settingsButton"].firstMatch.tap()
        let row = buttons["settings-\(page)"]
        XCTAssertTrue(row.waitForExistence(timeout: 8) || buttons["accountRow"].exists, "Settings didn't open")
        scrollOn(to: row, pages: 4)
        row.tapHere(in: self)
    }

    func scrollBack() { swipeDown(); usleep(500_000) }

    /// On until this can be pressed, and clear of the bottom edge: a row that
    /// only peeks in there counts as hittable, but the tap lands on iOS's home bar.
    func scrollOn(to element: XCUIElement, pages: Int) {
        // A slow phone can tell where it is only after the next swipe: gone past, it's up there.
        func passed() -> Bool { element.exists && !element.frame.isEmpty && element.frame.midY < frame.midY }
        var overshot = false
        for _ in 0..<pages where !(element.exists && element.isHittable) {
            if passed() { overshot = true; break }
            scrollOn()
        }
        // A long page forgets rows well above the screen: not there can be gone past, too.
        if !element.exists { overshot = true }
        // A flick can fly past it again on the way back: from here in short,
        // slow drags, back first and then on over the same stretch and more.
        if overshot {
            for step in 0..<30 where !(element.exists && element.isHittable) {
                let back = element.exists && !element.frame.isEmpty ? passed() : step < 13
                let from = coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: back ? 0.4 : 0.7))
                let to = coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: back ? 0.7 : 0.4))
                from.press(forDuration: 0.05, thenDragTo: to, withVelocity: 400, thenHoldForDuration: 0.2)
                usleep(300_000)
            }
        }
        guard element.exists, element.isHittable, element.frame.midY > frame.maxY - 60 else { return }
        let from = coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
        let to = coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
        from.press(forDuration: 0.05, thenDragTo: to)
        usleep(500_000)
    }

    /// Where this is, to press by place. Now and then iOS can't say for a moment
    /// (a handle of a list that was just shown is at infinity): ask again.
    func place(of element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) -> XCUICoordinate {
        var spot = element.frame
        for _ in 0..<20 where spot.isEmpty || spot.isInfinite || !spot.midX.isFinite || !spot.midY.isFinite {
            usleep(500_000)
            spot = element.frame
        }
        let known = !spot.isEmpty && spot.midX.isFinite && spot.midY.isFinite
        XCTAssertTrue(known, "never got a place on the screen", file: file, line: line)
        return coordinate(withNormalizedOffset: .zero)
            .withOffset(known ? CGVector(dx: spot.midX, dy: spot.midY) : CGVector(dx: 1, dy: 1))
    }

    /// Rolls the editor's tray, either way, until it's in the open: rolled up
    /// behind the row of tools, or down by the home bar, a finger can't reach it.
    func bring(_ e: XCUIElement, below row: XCUIElement, by room: CGFloat = 4, above foot: XCUIElement? = nil, file: StaticString = #filePath, line: UInt = #line) {
        let top = row.frame.maxY + room, bottom = foot.map { $0.frame.minY - 12 } ?? frame.maxY - 40
        // On the tray itself, not on buttons that stand under it.
        let low = foot == nil ? 0.9 : (bottom - 20) / frame.height
        for _ in 0..<30 {
            let spot = e.exists ? e.frame : .zero
            if !spot.isEmpty, spot.minY > top, spot.maxY < bottom { return }
            let up = !spot.isEmpty && spot.minY <= top
            let from = coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: up ? 0.75 : low))
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: up ? 60 : -70)), withVelocity: 300, thenHoldForDuration: 0.2)
        }
        XCTFail("couldn't be rolled into reach: \(e.exists ? "\(e.frame)" : "not there")", file: file, line: line)
    }

    /// Where every button with such an identifier is, read in one go: asking
    /// one by one can time out on a page full of small previews.
    func buttonFrames(startingWith prefix: String) -> [CGRect] {
        for _ in 0..<3 {
            guard let page = try? snapshot() else { sleep(1); continue }
            var found: [CGRect] = []
            var rest: [XCUIElementSnapshot] = [page]
            while !rest.isEmpty {
                let one = rest.removeFirst()
                if one.elementType == .button, one.identifier.hasPrefix(prefix) { found.append(one.frame) }
                rest.append(contentsOf: one.children)
            }
            if !found.isEmpty { return found }
        }
        return []
    }
}

extension XCUIApplication {
    /// The page with everything about the speed, by way of its bubble.
    func openSpeed() {
        let number = buttons["speedButton"].firstMatch, more = buttons["speedMore"].firstMatch
        XCTAssertTrue(number.waitForExistence(timeout: 5), "no speed button")
        number.tap()
        XCTAssertTrue(more.waitForExistence(timeout: 5), "the speed bubble didn't open")
        usleep(500_000)
        more.tap()
        XCTAssertTrue(navigationBars["Playback speed"].waitForExistence(timeout: 5), "More didn't open the speed page")
    }
}

extension XCUIElement {
    /// Selected, or soon after: a slower phone draws it a moment later.
    func turnsSelected(within seconds: TimeInterval = 6) -> Bool { turns("isSelected == true", seconds) }

    /// Shows this value, now or soon after.
    func turnsTo(_ value: String, within seconds: TimeInterval = 6) -> Bool { turns("value == '\(value)'", seconds) }

    private func turns(_ what: String, _ seconds: TimeInterval) -> Bool {
        let wait = XCTNSPredicateExpectation(predicate: NSPredicate(format: what), object: self)
        return XCTWaiter().wait(for: [wait], timeout: seconds) == .completed
    }

    /// Moves a slider there. One drag can stop short on a slow phone, so it
    /// tries up to three times; a slider that springs back still fails.
    func slide(to spot: CGFloat) {
        for _ in 0..<3 {
            adjust(toNormalizedSliderPosition: spot)
            usleep(700_000)
            if abs(normalizedSliderPosition - spot) < 0.08 { return }
        }
        // iOS 26 can miss XCTest's own quick flick of the knob: drag it as a thumb does.
        let now = coordinate(withNormalizedOffset: CGVector(dx: normalizedSliderPosition, dy: 0.5))
        now.press(forDuration: 0.2, thenDragTo: coordinate(withNormalizedOffset: CGVector(dx: spot, dy: 0.5)), withVelocity: .slow, thenHoldForDuration: 0.3)
        print("SLIDE by hand to \(spot): now \(normalizedSliderPosition)")
        usleep(500_000)
    }

    /// Tap where it is, as a thumb would, when it's on screen (iOS's own
    /// "scroll it into view first" step fails on some views); otherwise let
    /// iOS scroll to it.
    func tapHere(in app: XCUIApplication) {
        let f = frame
        if !f.isEmpty, app.frame.contains(CGPoint(x: f.midX, y: f.midY)) {
            coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        } else {
            tap()
        }
    }

    /// Opens Now Playing from the mini player's title. A long title scrolls
    /// under the buttons beside it, so its middle can be on one of those: tap
    /// just left of the first.
    func tapMini(in app: XCUIApplication) {
        // Which ones there are, and in what order, differs by theme and speed.
        let buttons = ["miniDevices", "miniSave", "miniSpeed", "miniPlay"].map { app.buttons[$0].firstMatch }.filter { $0.exists }
        // On the pill play stands before the title: only those after it count.
        let first = buttons.map { $0.frame.minX }.filter { $0 > app.frame.width * 0.35 }.min()
        // Always there, not only when its middle is on a button now: a long
        // title moves between the look and the tap.
        guard let first else { tap(); return }
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: first - 40, dy: frame.midY)).tap()
    }
}
