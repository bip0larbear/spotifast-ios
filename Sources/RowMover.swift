import SwiftUI
import UIKit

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

    final class Grip: UIView, UIGestureRecognizerDelegate {
        private weak var list: UICollectionView?
        static var said = ""
        private var moving = false
        /// From the finger to the middle of the row, which moves up and down only.
        private var middle = CGPoint.zero

        init() {
            super.init(frame: .zero)
            let press = UILongPressGestureRecognizer(target: self, action: #selector(pressed))
            press.minimumPressDuration = 0
            press.allowableMovement = .greatestFiniteMagnitude
            press.delegate = self
            addGestureRecognizer(press)
        }
        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { return }
            var up = superview
            while let view = up, !(view is UICollectionView) { up = view.superview }
            list = up as? UICollectionView
        }

        // The page, the list and the player's own pull wait: this finger is the row's.
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool { other.name != "touchWatch" }
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { other.name == "touchWatch" }

        @objc private func pressed(_ press: UILongPressGestureRecognizer) {
            guard let list else { return }
            let finger = press.location(in: list)
            switch press.state {
            case .began:
                let row = convert(CGPoint(x: bounds.midX, y: bounds.midY), to: list)
                guard let path = list.indexPathForItem(at: row), let cell = list.cellForItem(at: path) else { return }
                var said = "PROBE "
                let source = list.dataSource
                said += "src=\(source.map { String(describing: type(of: $0)) } ?? "nil") "
                said += "del=\(list.delegate.map { String(describing: type(of: $0)) } ?? "nil") "
                said += "path=\(path) editing=\(list.isEditing) dragOn=\(list.dragInteractionEnabled) dd=\(list.dragDelegate != nil) "
                said += "can=\(source?.collectionView?(list, canMoveItemAt: path).description ?? "none") hasMove=\(source?.responds(to: #selector(UICollectionViewDataSource.collectionView(_:moveItemAt:to:))) ?? false) "
                said += "hasTarget=\(list.delegate?.responds(to: #selector(UICollectionViewDelegate.collectionView(_:targetIndexPathForMoveOfItemFromOriginalIndexPath:atCurrentIndexPath:toProposedIndexPath:))) ?? false) "
                list.isEditing = true
                said += "canEditing=\(source?.collectionView?(list, canMoveItemAt: path).description ?? "none") "
                list.isEditing = false
                moving = list.beginInteractiveMovementForItem(at: path)
                said += "began=\(moving) cell=\(type(of: cell)) layout=\(type(of: list.collectionViewLayout))"
                Self.said = said
                UserDefaults.standard.set(said, forKey: "probe")
                AppModel.current?.say(said)
                guard moving else { return DayLog.note("Queue", "the list wouldn't move a row by its handle") }
                middle = CGPoint(x: cell.center.x, y: cell.center.y - finger.y)
                ControlDrag.active = true
                Haptics.thump()
                list.updateInteractiveMovementTargetPosition(cell.center)
            case .changed:
                guard moving else { return }
                ControlDrag.active = true
                list.updateInteractiveMovementTargetPosition(CGPoint(x: middle.x, y: finger.y + middle.y))
            case .ended:
                if moving { list.endInteractiveMovement() }
                letGo()
            default:
                if moving { list.cancelInteractiveMovement() }
                letGo()
            }
        }

        private func letGo() {
            moving = false; ControlDrag.active = false
            for wait in 0...12 { DispatchQueue.main.asyncAfter(deadline: .now() + Double(wait)) { AppModel.current?.say(Self.said) } }
        }
    }
}
