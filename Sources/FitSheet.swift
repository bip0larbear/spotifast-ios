import SwiftUI

/// A sheet only as tall as what's in it. `FitRoom` goes on the scrolling part,
/// `fitSheet` round the page; a page with more than fits keeps its usual heights.
/// Measuring needs iOS 18; before it the usual heights stay.
struct FitRoom: ViewModifier {
    @Binding var high: CGFloat?

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.onScrollGeometryChange(for: CGFloat.self) { room in
                // The title's bar counts; iOS adds the room at the foot itself.
                (room.contentSize.height + room.contentInsets.top).rounded(.up)
            } action: { _, now in
                if now > 1, abs(now - (high ?? 0)) > 1 { high = now }
            }
        } else { content }
    }
}

enum FitSheet {
    /// The heights a sheet may have on a page this tall; `usual` when nothing was measured or it doesn't fit.
    static func heights(_ high: CGFloat?, page: CGFloat, usual: Set<PresentationDetent>) -> Set<PresentationDetent> {
        guard let high, high < page * 0.84 else { return usual }
        return [.height(max(180, high))]
    }
}

extension View {
    func fitRoom(_ high: Binding<CGFloat?>) -> some View { modifier(FitRoom(high: high)) }
    @MainActor func fitSheet(_ high: CGFloat?, usual: Set<PresentationDetent> = [.medium, .large]) -> some View {
        presentationDetents(FitSheet.heights(high, page: PhoneShape.size.height, usual: usual)).presentationDragIndicator(.visible)
    }
}
