import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// A song in the queue, known by itself and not by its place: a list that knows
/// its rows by place can't tell a moved song from one that changed its name, and
/// fades the two into each other as a drag ends.
struct QueueSpot: Identifiable, Equatable {
    /// The song and which time it's there, as the same song can wait twice.
    let id: String
    let track: Track
    let at: Int

    static func all(_ queue: [Track]) -> [QueueSpot] {
        var seen: [String: Int] = [:]
        seen.reserveCapacity(queue.count)
        return queue.enumerated().map { at, track in
            let time = seen[track.uri, default: 0]
            seen[track.uri] = time + 1
            return QueueSpot(id: time == 0 ? track.uri : "\(track.uri)#\(time)", track: track, at: at)
        }
    }
}

/// Takes the finger on a row's three lines and moves the row at once, with the
/// list's own movement: the others make room, and it rolls at its edges. iOS
/// draws such a handle only in Edit mode; elsewhere a row had to be held first,
/// and came up as a black slab.
struct RowMover: UIViewRepresentable {
    func makeUIView(context: Context) -> Grip { Grip() }
    func updateUIView(_ grip: Grip, context: Context) {}

    final class Grip: UIView {
        fileprivate weak var list: UICollectionView?

        init() {
            super.init(frame: .zero)
            addGestureRecognizer(Pull())
        }
        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { return }
            var up = superview
            while let view = up, !(view is UICollectionView) { up = view.superview }
            list = up as? UICollectionView
        }
    }

    /// Works from the touches themselves, not from an action: the page's own
    /// gestures can make a recognizer wait for them, and then its action hears
    /// of the whole drag only once the finger is gone.
    final class Pull: UIGestureRecognizer {
        private weak var list: UICollectionView?
        private weak var finger: UITouch?
        /// From the finger to the middle of the row, which moves up and down only.
        private var middle = CGPoint.zero
        static var said = "", steps = 0

        init() {
            super.init(target: nil, action: nil)
            cancelsTouchesInView = true
        }

        // The list, the page and the player's own pull wait: this finger is the row's.
        override func canPrevent(_ other: UIGestureRecognizer) -> Bool { other.name != "touchWatch" }
        override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }
        override func shouldRequireFailure(of other: UIGestureRecognizer) -> Bool { false }
        override func shouldBeRequiredToFail(by other: UIGestureRecognizer) -> Bool { other.name != "touchWatch" }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            guard finger == nil, let touch = touches.first, let grip = view as? Grip, let list = grip.list else {
                touches.forEach { ignore($0, for: event) }
                return
            }
            let row = grip.convert(CGPoint(x: grip.bounds.midX, y: grip.bounds.midY), to: list)
            guard let path = list.indexPathForItem(at: row), let cell = list.cellForItem(at: path) else { state = .failed; return }
            let moving = list.beginInteractiveMovementForItem(at: path)
            Self.said = "PROBE began=\(moving) path=\(path) "; Self.steps = 0
            guard moving else {
                DayLog.note("Queue", "the list wouldn't move a row by its handle")
                state = .failed
                return
            }
            self.list = list
            finger = touch
            middle = CGPoint(x: cell.center.x, y: cell.center.y - touch.location(in: list).y)
            list.panGestureRecognizer.isEnabled = false
            // The player's own pull and swipes leave this finger alone. Not
            // `active`: that draws the whole player anew as the drag starts.
            ControlDrag.asking = true
            Haptics.thump()
            follow()
            state = .began
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
            guard let finger, touches.contains(finger) else { return }
            Self.steps += 1
            ControlDrag.asking = true
            follow()
            state = .changed
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
            guard let finger, touches.contains(finger) else { return }
            follow()
            list?.endInteractiveMovement()
            Self.said += "ended after \(Self.steps)"
            letGo()
            state = .ended
        }

        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
            guard let finger, touches.contains(finger) else { return }
            giveUp()
            state = .cancelled
        }

        /// Also when iOS ends it without a touch saying so.
        override func reset() {
            super.reset()
            giveUp()
        }

        private func follow() {
            guard let finger, let list else { return }
            list.updateInteractiveMovementTargetPosition(CGPoint(x: middle.x, y: finger.location(in: list).y + middle.y))
        }

        private func giveUp() {
            guard finger != nil else { return }
            Self.said += "GIVEN UP after \(Self.steps)"
            list?.cancelInteractiveMovement()
            letGo()
        }

        private func letGo() {
            finger = nil
            list?.panGestureRecognizer.isEnabled = true
            ControlDrag.asking = false
            for wait in 0...3 { DispatchQueue.main.asyncAfter(deadline: .now() + Double(wait)) { AppModel.current?.say(Self.said) } }
        }
    }
}
