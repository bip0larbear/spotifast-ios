import SwiftUI
import UIKit

/// The colours of any cover, not only the one playing: found once, off the main thread.
@MainActor enum CoverColours {
    struct Pair: Equatable { let bright: UIColor, main: UIColor }
    private static var found: [String: Pair] = [:]
    /// Liked Songs has a drawn cover.
    static let liked = Pair(bright: UIColor(red: 0.72, green: 0.75, blue: 0.98, alpha: 1), main: UIColor(red: 0.36, green: 0.27, blue: 0.85, alpha: 1))

    static func known(_ item: MusicItem) -> Pair? { item.kind == .liked ? liked : item.cover.flatMap { found[$0] } }

    static func of(_ item: MusicItem) async -> Pair? {
        if let hit = known(item) { return hit }
        guard let url = item.cover, let image = await CoverCache.image(url, pixels: 192) else { return nil }
        let pair = await Task.detached(priority: .utility) {
            image.coverColours.map { Pair(bright: $0.bright, main: $0.main ?? image.averageColor ?? .darkGray) }
        }.value
        if found.count > 300 { found.removeAll() }
        found[url] = pair
        return pair
    }
}

/// What you played lately, each on a card in its own cover's colours
/// (`HomeStyle.cards`), with a play button of its own.
struct CoverCards: View {
    let items: [MusicItem]
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 14) { ForEach(items) { CoverCard(item: $0) } }.scrollTargetLayout()
        }
        .contentMargins(.horizontal, 16, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .frame(height: CoverCard.high)
    }
}

struct CoverCard: View {
    static let side: CGFloat = 188, wide: CGFloat = 236, high: CGFloat = 274
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var api: SpotifyAPI
    let item: MusicItem
    @State private var colours: CoverColours.Pair?
    @State private var starting = false

    private var here: Bool { model.hasTrack && model.playingSource?.id == item.id }

    var body: some View {
        let own = colours ?? CoverColours.known(item)
        ZStack(alignment: .bottomTrailing) {
            NavigationLink(value: item) { face(own) }.buttonStyle(CleanTapStyle()).itemMenu(item)
            Button { play() } label: {
                MarkFace(colour: own.map { Color(uiColor: $0.bright) } ?? theme.switchOn, pause: here && model.audible, waits: starting)
                    .frame(width: 50, height: 50).shadow(color: .black.opacity(0.22), radius: 6, y: 3).contentShape(Circle())
            }
            .buttonStyle(CleanTapStyle(pressedOpacity: 1))
            .accessibilityLabel(here && model.audible ? "Pause" : "Play \(item.name)").accessibilityIdentifier("cardPlay")
            .padding(14)
        }
        .frame(width: Self.wide, height: Self.high)
        .task(id: item.cover) {
            let new = await CoverColours.of(item)
            guard new != colours else { return }
            withAnimation(.easeInOut(duration: 0.3)) { colours = new }
        }
    }

    private func face(_ own: CoverColours.Pair?) -> some View {
        let ground = CalmColours.ground(own?.main ?? UIColor(theme.tile), rich: true)
        return VStack(alignment: .leading, spacing: 0) {
            ItemCover(item: item, radius: min(theme.coverRadius, 14)).frame(width: Self.side, height: Self.side)
                .shadow(color: .black.opacity(0.2), radius: 8, y: 4)
            Spacer(minLength: 0)
            Text(item.name).font(.headline).foregroundStyle(.white).lineLimit(1).padding(.trailing, 58)
            Text(item.subtitle.replacingOccurrences(of: "Album · ", with: "").replacingOccurrences(of: "Playlist · ", with: ""))
                .font(.subheadline).foregroundStyle(.white.opacity(0.78)).lineLimit(1).padding(.trailing, 58)
        }
        .frame(width: Self.wide - 28, alignment: .leading)
        .padding(14)
        .frame(width: Self.wide, height: Self.high)
        .background(LinearGradient(colors: [Color(uiColor: ground.top), Color(uiColor: ground.foot)], startPoint: .top, endPoint: .bottom))
        .clipShape(RoundedRectangle(cornerRadius: theme.tileRadius + 6, style: .continuous))
        .contentShape(Rectangle())
    }

    private func play() {
        if here { model.togglePause(); return }
        guard !starting else { return }
        Haptics.tick()
        starting = true
        Task { await ItemPlayer.play(item, shuffled: false, api: api, model: model); starting = false }
    }
}
