import SwiftUI
import UIKit

/// The colours of any cover, not only the one playing: found once, off the main thread.
@MainActor enum CoverColours {
    struct Pair: Equatable { let bright: UIColor, main: UIColor; var edge: UIColor?; var paper: UIColor? }
    private static var found: [String: Pair] = [:]
    /// Liked Songs has a drawn cover.
    static let liked = Pair(bright: UIColor(red: 0.72, green: 0.75, blue: 0.98, alpha: 1), main: UIColor(red: 0.36, green: 0.27, blue: 0.85, alpha: 1))

    static func known(_ item: MusicItem) -> Pair? { item.kind == .liked ? liked : item.cover.flatMap { found[$0] } }

    static func of(_ item: MusicItem) async -> Pair? {
        if let hit = known(item) { return hit }
        guard let url = item.cover, let image = await CoverCache.image(url, pixels: 192) else { return nil }
        let pair = await Task.detached(priority: .utility) {
            image.coverColours.map { Pair(bright: $0.bright, main: $0.main ?? image.averageColor ?? .darkGray, edge: $0.edge, paper: $0.paper) }
        }.value
        if found.count > 300 { found.removeAll() }
        found[url] = pair
        return pair
    }
}

/// What you played lately, stacked like records seen from the side
/// (`HomeStyle.bands`): each a stripe in its own cover's colour from edge to
/// edge, the first one tall, with a play button of its own.
struct CoverBands: View {
    let items: [MusicItem]
    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { row, item in CoverBand(item: item, tall: row == 0) }
        }
    }
}

struct CoverBand: View {
    @Environment(\.theme) private var theme
    @Environment(\.tabShown) private var shown
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var api: SpotifyAPI
    @ObservedObject private var pins = Pins.shared
    @ScaledMetric(relativeTo: .headline) private var scale: CGFloat = 1
    let item: MusicItem
    let tall: Bool
    /// In a long list only the one playing has its full colour: all of them shouted.
    var quiet = false
    @State private var colours: CoverColours.Pair?
    @State private var starting = false

    static func high(tall: Bool, scale: CGFloat) -> CGFloat { (tall ? 124 : 68) * min(1.5, max(1, scale)) }
    private var here: Bool { model.hasTrack && model.playingSource?.id == item.id }

    var body: some View {
        let own = colours ?? CoverColours.known(item), high = Self.high(tall: tall, scale: scale)
        // A pale cover's stripe is its own paper, as its player is, with dark words.
        let full = !quiet || here, paper = full ? own?.paper : nil
        let words = paper == nil ? Color.white : Color(white: 0.09)
        let soft = paper.map { page in own.map { CalmColours.soft($0.bright, on: page) } ?? words } ?? own.map { Color(uiColor: CalmColours.lit($0.bright)) } ?? theme.dim
        let deep = own?.edge ?? CalmColours.plain(own?.main ?? UIColor(theme.tile))
        let ground = paper ?? (full ? deep : UIColor(Color(uiColor: deep).under(theme.background, 0.6)))
        HStack(spacing: 0) {
            NavigationLink(value: item) {
                HStack(spacing: 16) {
                    ItemCover(item: item, radius: 0).frame(width: high, height: high)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.name).font(tall ? .title2.weight(.bold) : .headline.weight(.bold)).foregroundStyle(words)
                            .lineLimit(tall ? 2 : 1).multilineTextAlignment(.leading)
                        HStack(spacing: 5) {
                            if pins.has(item) { PinMark() }
                            Text(item.by)
                                .font(.subheadline).foregroundStyle(soft).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(CleanTapStyle()).itemMenu(item)
            Button { play() } label: {
                Group {
                    // One round button on the page, the small player's: here only its bars.
                    if starting { ProgressView().tint(soft) } else if here {
                        Image(systemName: model.audible ? "pause.fill" : "play.fill").font(.title3).foregroundStyle(soft).frame(width: 42, height: 42)
                            .background { if here, shown { VisualizerView(style: .ring, strength: 0.95).environment(\.theme, theme.with { $0.switchOn = soft }).frame(width: 34 * VisualizerStyle.ringRoom, height: 34 * VisualizerStyle.ringRoom) } }
                    } else {
                        Image(systemName: "play.fill").font(quiet ? .body : .title3).foregroundStyle(soft.opacity(quiet ? 0.75 : 1))
                    }
                }
                .frame(width: 76, height: high).contentShape(Rectangle())
            }
            .buttonStyle(CleanTapStyle(pressedOpacity: here ? 1 : 0.55))
            .accessibilityLabel(here && model.audible ? "Pause" : "Play \(item.name)").accessibilityIdentifier("bandPlay")
        }
        .frame(height: high)
        .background(Color(uiColor: ground))
        // Two covers of one colour, or two without any, stay two.
        .overlay(alignment: .bottom) {
            // Dark on dark it takes a lighter line to see where one ends.
            let dim = CalmColours.lightness(ground) < 0.012
            (dim ? Color.white.opacity(0.16) : theme.background).frame(height: 1).allowsHitTesting(false)
        }
        .task(id: item.cover) {
            let new = await CoverColours.of(item)
            guard new != colours else { return }
            withAnimation(.easeInOut(duration: 0.3)) { colours = new }
        }
    }

    private func play() {
        if here { model.togglePause(); return }
        guard !starting else { return }
        Haptics.tick()
        starting = true
        Task { await ItemPlayer.play(item, shuffled: false, api: api, model: model); starting = false }
    }
}
