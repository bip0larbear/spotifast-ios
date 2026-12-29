import SwiftUI
import UIKit

/// The end of every page, list, menu and sheet. iOS lets a page be pulled past
/// its last row, and each new swipe adds to that before it springs back, so
/// swiping on and on pushed a whole screen up under the clock with nothing
/// below. Here the end gives a little, as you'd expect, and stops. One place
/// for all of them, in every theme: a scroll view is met at its first touch.
@MainActor enum ScrollEnds {
    /// How far past its end a page may be pulled, in points.
    nonisolated static let give: CGFloat = 28

    /// Where a page stops: its last row at the bottom (or its top, when all of
    /// it fits) and the little give.
    nonisolated static func stop(content: CGFloat, page: CGFloat, top: CGFloat, bottom: CGFloat) -> CGFloat {
        end(content: content, page: page, top: top, bottom: bottom) + give
    }

    nonisolated static func end(content: CGFloat, page: CGFloat, top: CGFloat, bottom: CGFloat) -> CGFloat {
        max(-top, content + bottom - page)
    }

    static func end(of view: UIScrollView) -> CGFloat {
        let inset = view.adjustedContentInset
        return end(content: view.contentSize.height, page: view.bounds.height, top: inset.top, bottom: inset.bottom)
    }

    private static let watchers = NSMapTable<UIScrollView, NSKeyValueObservation>.weakToStrongObjects()

    /// Every page this touch could move.
    static func touched(_ touch: UITouch) {
        var next = touch.view
        while let view = next {
            if let page = view as? UIScrollView { watch(page) }
            next = view.superview
        }
    }

    static func watch(_ page: UIScrollView) {
        // Text being typed, iOS's wheels and web pages keep their own ways.
        guard watchers.object(forKey: page) == nil, !(page is UITextView),
              !["Picker", "WK"].contains(where: { String(describing: type(of: page)).contains($0) }) else { return }
        ScrollMeter.met(page)
        watchers.setObject(page.observe(\.contentOffset) { page, _ in
            MainActor.assumeIsolated { hold(page) }
        }, forKey: page)
    }

    private static func hold(_ page: UIScrollView) {
        // Not its own move: where a page ends can shift as it moves (a search
        // field folding away), and answering that again and again closed the app.
        guard !holding else { return }
        holding = true
        defer { holding = false }
        // Only a finger or its flick: the app's own moves know where they go.
        if page.isTracking || page.isDecelerating {
            // A few times at most: holding it can fold the page's big title, which
            // moves the end again (Search went 65 points past for a moment).
            for _ in 0..<4 {
                let stop = end(of: page) + give
                guard page.contentOffset.y > stop + 0.5 else { break }
                page.contentOffset.y = stop
                settle(page)
            }
        }
        ScrollMeter.moved(page)
        BarFold.shared.moved(page)
    }

    /// Held at the stop, iOS brings the page back itself; should a flick end
    /// there instead, it's brought back here.
    private static func settle(_ page: UIScrollView) {
        guard !settling.contains(ObjectIdentifier(page)) else { return }
        let id = ObjectIdentifier(page)
        settling.insert(id)
        Task { @MainActor [weak page] in
            defer { settling.remove(id) }
            repeat { try? await Task.sleep(for: .seconds(0.3)) } while page?.isTracking == true || page?.isDecelerating == true
            guard let page, page.contentOffset.y > end(of: page) + 0.5 else { return }
            page.setContentOffset(CGPoint(x: page.contentOffset.x, y: end(of: page)), animated: true)
        }
    }
    private static var settling: Set<ObjectIdentifier> = []
    private static var holding = false
}

/// For the tests only (the demo with `-meter`): how far past its end the page
/// last touched is now, and the furthest it has been. In a window of its own,
/// so it can be read over any sheet or full screen.
@MainActor enum ScrollMeter {
    private static var window: UIWindow?
    private static let label = UILabel()
    private static weak var page: UIScrollView?
    private static var furthest: CGFloat = 0

    static func met(_ page: UIScrollView) {
        guard ResourceUse.shown, window == nil, let scene = page.window?.windowScene else { return }
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        window.isUserInteractionEnabled = false
        let holder = UIViewController()
        holder.view.backgroundColor = .clear
        label.frame = CGRect(x: 0, y: 60, width: 60, height: 8)
        label.font = .systemFont(ofSize: 6)
        label.alpha = 0.02
        label.accessibilityIdentifier = "scrollMeter"
        holder.view.addSubview(label)
        window.rootViewController = holder
        window.isHidden = false
        self.window = window
    }

    static func moved(_ page: UIScrollView) {
        guard ResourceUse.shown, page.isTracking || page.isDecelerating || page === self.page else { return }
        if page !== self.page { self.page = page; furthest = 0 }
        let over = max(0, page.contentOffset.y - ScrollEnds.end(of: page))
        if over > furthest {
            furthest = over
            let inset = page.adjustedContentInset
            label.accessibilityValue = "offset \(Int(page.contentOffset.y)), content \(Int(page.contentSize.height)), page \(Int(page.bounds.height)), top \(Int(inset.top)), bottom \(Int(inset.bottom)), \(page.isTracking ? "held" : page.isDecelerating ? "rolling" : "by itself")"
        }
        label.text = "over \(Int(over.rounded())) furthest \(Int(furthest.rounded()))"
    }
}

/// Everything below the clock, once Now Playing is rolled up; all of it before.
struct BelowClock: Shape {
    let on: Bool
    func path(in rect: CGRect) -> Path {
        Path(CGRect(x: rect.minX, y: on ? rect.minY : rect.minY - 1000, width: rect.width, height: rect.height + (on ? 1000 : 2000)))
    }
}
