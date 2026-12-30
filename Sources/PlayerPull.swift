import SwiftUI
import UIKit

/// When a pull down closes a page: far enough, or a flick, and not when the
/// finger was on its way back up.
enum PullDown {
    nonisolated static func closes(pulled: CGFloat, thrown: CGFloat) -> Bool {
        thrown > pulled * 0.5 && (pulled > 140 || pulled > 40 && thrown > 400)
    }
}

/// Now Playing as iOS presents it. A player that grows is closed by iOS, which
/// follows a slow, long pull and leaves a quick flick alone (iOS 18 to 27): the
/// page only stretched and sprang back. This tells whether iOS took it, so the
/// app can close the page itself.
@MainActor final class PlayerPage {
    fileprivate weak var view: UIView?
    private var start: CGPoint?
    private var top = false
    private var left = Date.distantPast

    /// Whether this touch began with nothing above to scroll to. Asked at its
    /// first movement, and remembered: a page scrolled back up by a long pull
    /// has reached its top, not asked to be closed.
    func beganAtTop(_ touch: CGPoint, now: Bool) -> Bool {
        if start != touch { start = touch; top = now }
        return top
    }

    private var controller: UIViewController? {
        var next: UIResponder? = view
        while let one = next, !(one is UIViewController) { next = one.next }
        var found = next as? UIViewController
        while let parent = found?.parent { found = parent }
        return found
    }

    /// Closes the page with `act`, once. While iOS is closing it already, only if
    /// iOS changes its mind.
    func close(_ act: @escaping () -> Void) {
        // One pull can end two ways at once.
        guard Date().timeIntervalSince(left) > 0.4 else { return }
        left = Date()
        guard let controller, controller.isBeingDismissed, let way = controller.transitionCoordinator else { return act() }
        way.animate(alongsideTransition: nil) { if $0.isCancelled { act() } }
    }

    /// iOS is moving the page: closing it, or bringing it back.
    var moving: Bool { controller.map { $0.isBeingDismissed || $0.transitionCoordinator != nil } ?? false }
}

struct PlayerPageMark: UIViewRepresentable {
    let page: PlayerPage
    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        page.view = view
        return view
    }
    func updateUIView(_ view: UIView, context: Context) { page.view = view }
}
