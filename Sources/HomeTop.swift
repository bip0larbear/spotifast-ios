import SwiftUI

/// The theme's own picture on top of Home, clear and whole: the photo in the
/// shape it has on Now Playing, or the stickers as on a sleeve. The lists
/// begin under it, so nothing lies over a face.
struct HomeTop: View {
    @Environment(\.theme) private var theme
    let title: String
    /// How much of the top bar's room it goes up under.
    let up: CGFloat
    /// The names of its scroll view, to stretch as it's pulled down.
    nonisolated static let space = "homePage"
    /// The part of a phone's screen it shows.
    private static let share: CGFloat = 0.46

    nonisolated static func on(_ look: Theme) -> Bool { look.homeArt && (look.ownPicture != nil || look.layers.contains(where: suits)) }
    /// Not the song's name, which only Now Playing has, nor a border round the whole screen.
    nonisolated private static func suits(_ layer: ThemeLayer) -> Bool { !ThemeLayer.sung.contains(layer.kind) && layer.kind != .frame }

    /// Room for the photo; stickers alone need less.
    nonisolated static func height(photo: Bool, in screen: CGSize) -> CGFloat {
        photo ? min(screen.width * 0.78, screen.height * 0.36, 420) : min(screen.width * 0.52, screen.height * 0.26, 280)
    }

    /// With no photo the greeting stands on the left, and the shapes at the right of it.
    nonisolated static func beside(_ layer: ThemeLayer) -> ThemeLayer {
        var one = layer
        let far = max(layer.x, 1 - layer.x)
        one.x = far < 0.65 ? 0.8 : far
        return one
    }

    var body: some View {
        let image = theme.ownPicture, high = Self.height(photo: image != nil, in: PhoneShape.size), up = up, space = Self.space
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(height: high)
                .overlay(alignment: .top) { art(image).frame(height: high / Self.share) }
                .clipped()
                .overlay(alignment: .bottom) {
                    LinearGradient(colors: [theme.background.opacity(0), theme.background], startPoint: .top, endPoint: .bottom).frame(height: high * 0.28)
                }
                .overlay(alignment: .bottomLeading) { if image == nil { greeting } }
                // Pulled down, it grows instead of leaving a gap above it.
                .visualEffect { content, place in
                    let pulled = max(0, place.frame(in: .named(space)).minY + up)
                    return content.scaleEffect(1 + pulled / max(1, place.size.height), anchor: .bottom)
                }
                .accessibilityIdentifier("homeTop")
            if image != nil { greeting }
        }
        .padding(.top, -up)
        .background(GeometryReader { place in
            Color.clear.preference(key: HomeTopFoot.self, value: place.frame(in: .named(Self.space)).maxY)
        })
    }

    private var greeting: some View {
        Text(title).font(theme.title(.largeTitle, .largeTitle)).titled(theme).foregroundStyle(theme.text)
            .lineLimit(1).minimumScaleFactor(0.6)
            .editorPart(.title, "screen-heading").accessibilityAddTraits(.isHeader)
            .padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 10)
    }

    private func art(_ image: UIImage?) -> some View {
        ZStack {
            if let image { PhotoBehind(look: theme, image: image, base: theme.background, phone: PhoneShape.size) }
            GeometryReader { room in
                ForEach(Array(theme.layers.enumerated()), id: \.offset) { _, layer in
                    if Self.suits(layer) {
                        LayerView(layer: image == nil ? Self.beside(layer) : layer, look: theme, screen: room.size, onPages: true, whole: true)
                    }
                }
            }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// Where the picture and greeting end: past the top, the bar gets its colour.
struct HomeTopFoot: PreferenceKey {
    static let defaultValue: CGFloat = .infinity
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = min(value, nextValue()) }
}
