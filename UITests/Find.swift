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
