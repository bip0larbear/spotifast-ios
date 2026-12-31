import SwiftUI
import UIKit

/// When a pull down closes a page: far enough, or a flick, and not when the
/// finger was on its way back up.
enum PullDown {
    /// `room`: how much screen there was under the finger where it began. Low
    /// on a small phone a pull can't go far, so half of what there is will do.
    nonisolated static func closes(pulled: CGFloat, thrown: CGFloat, room: CGFloat = .infinity) -> Bool {
        thrown > pulled * 0.5 && (pulled > min(140, max(56, room * 0.5)) || pulled > 40 && thrown > 400)
    }

    @MainActor static func closes(_ value: DragGesture.Value, pulled: CGFloat? = nil) -> Bool {
        closes(pulled: pulled ?? value.translation.height, thrown: value.predictedEndTranslation.height, room: UIScreen.main.bounds.height - value.startLocation.y)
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
