import SwiftUI

/// Sideways over the song's name: the names follow the finger and the next
/// song's come in beside them, as in Apple's player; the song changes when
/// they have landed. Of its own, so a finger moving redraws only the names.
@MainActor final class TitleSlide: ObservableObject {
    @Published private(set) var x: CGFloat = 0
    /// Beside them: the next song's (true), the one's before, or nothing.
    @Published private(set) var showsNext: Bool?
    fileprivate(set) var width: CGFloat = 0
    /// Going to the next song: another swipe waits.
    private(set) var busy = false
    private var from: CGFloat?
    private var round = 0
    nonisolated static let gap: CGFloat = 26

    enum Way { case next, back, stay }

    nonisolated static func way(across: CGFloat, thrown: CGFloat) -> Way {
        if across < -70 || across < 0 && thrown < -220 { return .next }
        if across > 70 || across > 0 && thrown > 220 { return .back }
        return .stay
    }

    func move(_ across: CGFloat, model: AppModel) {
        guard !busy else { return }
        // The finger was on its way before this counted as a swipe: no jump.
        if from == nil { from = across; round += 1 }
        let gone = across - (from ?? 0)
        if gone != 0, showsNext != (gone < 0) { showsNext = gone < 0 }
        // Nothing on that side: it gives a little and goes back.
        x = model.beside(next: gone < 0) == nil ? gone * 0.25 : gone
    }

    func end(_ across: CGFloat, thrown: CGFloat, model: AppModel) {
        guard !busy, from != nil else { return }
        let way = Self.way(across: across, thrown: thrown)
        guard way != .stay, way == .back || model.canNext else { return letGo() }
        let next = way == .next
        guard model.beside(next: next) != nil else {
            // Another device's queue, or no song before: nothing to bring in.
            letGo()
            model.swiped(next: next)
            return
        }
        from = nil
        busy = true
        round += 1
        showsNext = next
        let away = max(width, 120) + Self.gap
        withAnimation(.easeOut(duration: 0.2)) { x = next ? -away : away }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [self] in
            model.swiped(next: next)
            var still = Transaction(); still.disablesAnimations = true
            withTransaction(still) { x = 0; showsNext = nil }
            busy = false
        }
    }

    /// Let go too early, or iOS took the touch over: back where they were.
    func letGo() {
        guard !busy, from != nil || x != 0 else { return }
        from = nil
        withAnimation(.spring(duration: 0.3)) { x = 0 }
        let now = round
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [self] in if round == now, !busy { showsNext = nil } }
    }
}

/// The names that slide, with soft edges while they do.
struct SlidingNames<Beside: View>: ViewModifier {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var slide: TitleSlide
    var side: Alignment = .leading
    @ViewBuilder let beside: (Track) -> Beside

    func body(content: Content) -> some View {
        content
            .offset(x: slide.x)
            .overlay(alignment: side) {
                if let next = slide.showsNext, let track = model.beside(next: next) {
                    beside(track)
                        .frame(width: max(1, slide.width), alignment: side)
                        .offset(x: slide.x + (next ? 1 : -1) * (max(slide.width, 120) + TitleSlide.gap))
                        .allowsHitTesting(false)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("besideNames")
                }
            }
            .background {
                GeometryReader { box in
                    Color.clear.onAppear { slide.width = box.size.width }
                        .onChange(of: box.size.width) { slide.width = box.size.width }
                }
            }
            .mask {
                // Nothing is cut off while they stand still.
                if slide.showsNext == nil { Rectangle().padding(-400) } else {
                    HStack(spacing: 0) {
                        LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing).frame(width: 14)
                        Color.black
                        LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 14)
                    }
                    .padding(.leading, -14).padding(.vertical, -20)
                }
            }
    }
}
