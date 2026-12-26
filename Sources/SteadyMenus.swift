import UIKit

/// iOS 26 builds an open menu once more, a second or two after it opens. When
/// that lands while a finger is tapping one of its items, the tap is lost and
/// the menu just stays there. So a menu isn't rebuilt under a tap: this covers
/// every press-and-hold menu and every menu on a button.
@MainActor enum SteadyMenus {
    private static var started = false

    static func start() {
        guard #available(iOS 26, *), !started else { return }
        started = true
        guard let own = class_getInstanceMethod(UIContextMenuInteraction.self, #selector(UIContextMenuInteraction.updateVisibleMenu(_:))),
              let steady = class_getInstanceMethod(UIContextMenuInteraction.self, #selector(UIContextMenuInteraction.steadyUpdateVisibleMenu(_:)))
        else { return }
        method_exchangeImplementations(own, steady)
    }

    /// A tap is under way: the finger is still down and came down just now. A
    /// finger resting there since it opened the menu doesn't hold anything up.
    nonisolated static func tapping(fingerDown: Bool, for seconds: TimeInterval) -> Bool {
        fingerDown && seconds >= 0 && seconds < 0.5
    }
}

private extension UIContextMenuInteraction {
    /// Trades places with iOS's own, so the call inside is iOS's.
    @objc dynamic func steadyUpdateVisibleMenu(_ block: (UIMenu) -> UIMenu) {
        if TouchWatch.shared.tapping { return }
        steadyUpdateVisibleMenu(block)
    }
}
