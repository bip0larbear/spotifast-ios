import SwiftUI
import UIKit

/// When the mini player and the tabs draw together into one small bar: on
/// the way down a page, and back at its top (or by a tap on the tab): on the
/// way up it stays small, out of the way of what you scrolled back for. A
/// little movement changes nothing, so a resting thumb doesn't.
struct FoldRule {
    static let far: CGFloat = 36
    private var last: CGFloat?, run: CGFloat = 0

    /// True to fold, false to open, nil to leave it.
    mutating func moved(to raw: CGFloat, top: CGFloat, end: CGFloat) -> Bool? {
        // Past either end is the page springing, not reading on.
        let y = min(max(raw, top), end)
        defer { last = y }
        guard let last else { return nil }
        if y <= top + 8 { run = 0; return false }
        let step = y - last
        if step * run < 0 { run = 0 }
        run += step
        return run > Self.far && y > top + 60 ? true : nil
    }
}

/// For themes with `barFolds`; for the others it does nothing at all.
@MainActor final class BarFold: ObservableObject {
    static let shared = BarFold()
    @Published private(set) var folded = false
    var on = false { didSet { if !on { open() } } }
    private var rule = FoldRule()
    private weak var page: UIScrollView?

    func moved(_ page: UIScrollView) {
        guard on, page.isTracking || page.isDecelerating, !UIAccessibility.isVoiceOverRunning,
              // A page of the tabs, long enough to matter; not a sheet over them.
              page.contentSize.height > page.bounds.height, page.window?.rootViewController?.presentedViewController == nil else { return }
        if page !== self.page { self.page = page; rule = FoldRule() }
        guard let fold = rule.moved(to: page.contentOffset.y, top: -page.adjustedContentInset.top, end: ScrollEnds.end(of: page)), fold != folded else { return }
        withAnimation(.snappy(duration: 0.32)) { folded = fold }
    }

    func open() {
        rule = FoldRule()
        if folded { withAnimation(.snappy(duration: 0.32)) { folded = false } }
    }
}

/// Beside the small bar: the tab you're on, whose tap brings the tabs back,
/// and Search, which goes there.
struct FoldedTab: View {
    @Environment(\.theme) private var theme
    let tab: RootTab
    var go: (() -> Void)?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: theme.oneShape ? theme.coverRadius : theme.bar == .words ? 0 : 26, style: .continuous)
        Button { Haptics.tick(); if let go { go() } else { BarFold.shared.open() } } label: {
            Image(systemName: tab.symbol).font(.system(size: 20))
                .foregroundStyle(go != nil || theme.bar == .labels || theme.bar == .words ? theme.text : theme.switchOn)
                .frame(width: 52, height: 52)
                .surface(theme.glass, theme.tile, in: shape)
                .overlay { shape.strokeBorder(theme.text.opacity(0.1), lineWidth: 0.5) }
                .contentShape(Rectangle())
        }
        .buttonStyle(CleanTapStyle(pressedOpacity: 1))
        .accessibilityLabel(go == nil ? "\(tab.rawValue). Show the tabs" : tab.rawValue).accessibilityIdentifier(go == nil ? "foldedTab" : "foldedSearch")
    }
}
