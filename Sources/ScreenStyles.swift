import SwiftUI
import UIKit

// How the pages outside Now Playing are laid out. Each choice is one of the
// app's own drawings, picked by name, so a theme file can still only choose
// among things the app already draws. The first case of each is the app's
// standard look.

/// A choice shown as picture chips in the editor's Pages tray.
protocol ScreenChoice: CaseIterable, RawRepresentable, Hashable where RawValue == String, AllCases == [Self] {
    var name: String { get }
    var symbol: String { get }
}

/// Home.
enum HomeStyle: String, ScreenChoice {
    /// A greeting, small tiles in two columns, then shelves.
    case tiles
    /// Big covers side by side under a large title.
    case covers
    /// Songs in swipeable stacks of three, then shelves.
    case feed
    /// Everything in plain rows, like a desktop library.
    case list
    /// What you played lately on big bands, each in its cover's colours.
    case bands
    /// The song on now with its big cover, then shelves and your playlists in rows.
    case now

    var name: String {
        switch self { case .tiles: "Tiles"; case .covers: "Big covers"; case .feed: "Feed"; case .list: "List"; case .bands: "Color bands"; case .now: "Playing now" }
    }
    var symbol: String {
        switch self { case .tiles: "square.grid.2x2"; case .covers: "rectangle.portrait"; case .feed: "rectangle.grid.1x2"; case .list: "list.bullet"; case .bands: "rectangle.split.1x2"; case .now: "play.square" }
    }
}

/// Your Library.
enum LibraryStyle: String, ScreenChoice {
    /// Playlists, Albums and Artists as tabs over one list.
    case tabs
    /// Rows with icons that open a page each, then covers.
    case menu
    /// The same without icons, in bigger type, then a list.
    case plain

    var name: String {
        switch self { case .tabs: "Tabs"; case .menu: "Icon menu"; case .plain: "Plain menu" }
    }
    var symbol: String {
        switch self { case .tabs: "rectangle.topthird.inset.filled"; case .menu: "list.star"; case .plain: "text.justify" }
    }
}

/// Song and playlist rows: cover, type and spacing together.
enum RowStyle: String, ScreenChoice {
    case regular, roomy, compact

    var name: String {
        switch self { case .regular: "Regular"; case .roomy: "Roomy"; case .compact: "Compact" }
    }
    var symbol: String {
        switch self { case .regular: "line.3.horizontal"; case .roomy: "equal"; case .compact: "line.3.horizontal.decrease" }
    }

    /// A song's cover, a playlist's cover, and the space over and under a row.
    var song: CGFloat { switch self { case .regular: 48; case .roomy: 60; case .compact: 36 } }
    var item: CGFloat { switch self { case .regular: 64; case .roomy: 76; case .compact: 40 } }
    var gap: CGFloat { switch self { case .regular: 6; case .roomy: 9; case .compact: 1 } }
    var title: Font { self == .compact ? .subheadline : .body }
    var detail: Font { self == .compact ? .caption : .subheadline }
}

/// The tabs over a list (Library, Search, What you play most).
enum TabsStyle: String, ScreenChoice {
    /// Rounded chips, the chosen one filled.
    case chips
    /// Words, the chosen one underlined.
    case line
    /// Square-cornered buttons, the chosen one in the accent.
    case buttons

    var name: String {
        switch self { case .chips: "Chips"; case .line: "Underline"; case .buttons: "Buttons" }
    }
    var symbol: String {
        switch self { case .chips: "capsule.fill"; case .line: "underline"; case .buttons: "rectangle.split.3x1" }
    }
}

/// The top of a playlist or album page.
enum HeaderStyle: String, ScreenChoice {
    /// Big cover on a wash of its colour, words at the left, a round Play.
    case wash
    /// All centred, with wide Play and Shuffle buttons.
    case centered
    /// A small cover on its own picture, blurred, the words beside it.
    case banner
    /// A small cover and the words side by side on a plain panel.
    case split

    var name: String {
        switch self { case .wash: "Color wash"; case .centered: "Centered"; case .banner: "Banner"; case .split: "Side by side" }
    }
    var symbol: String {
        switch self { case .wash: "photo"; case .centered: "text.aligncenter"; case .banner: "photo.on.rectangle"; case .split: "rectangle.lefthalf.inset.filled" }
    }
}

/// Home, Search and Library at the foot.
enum BarStyle: String, ScreenChoice {
    /// Icons with names, edge to edge.
    case labels
    /// A floating capsule.
    case floating
    /// Brushed metal, the chosen tab pressed in.
    case metal
    /// Words only, the chosen one on a block.
    case words

    var name: String {
        switch self { case .labels: "Icons"; case .floating: "Floating"; case .metal: "Chrome"; case .words: "Words" }
    }
    var symbol: String {
        switch self { case .labels: "dock.rectangle"; case .floating: "capsule"; case .metal: "rectangle.bottomthird.inset.filled"; case .words: "textformat.abc" }
    }
}

/// The titles over sections.
enum HeadingStyle: String, ScreenChoice {
    case bold
    /// Small and dim, like a desktop side list.
    case small
    /// Over a thick line, like print.
    case rule

    var name: String {
        switch self { case .bold: "Bold"; case .small: "Small"; case .rule: "Ruled" }
    }
    var symbol: String {
        switch self { case .bold: "bold"; case .small: "textformat.size.smaller"; case .rule: "line.horizontal.3.decrease" }
    }
}

// MARK: Pieces drawn by them

/// A section's title.
struct Heading: View {
    @Environment(\.theme) private var theme
    let text: String
    var big = true
    init(_ text: String, big: Bool = true) { self.text = text; self.big = big }

    var body: some View {
        Group {
            switch theme.headings {
            case .bold:
                Text(text).font(big ? theme.title(.title2, .title2) : theme.title(.headline, .headline, .semibold)).titled(theme).foregroundStyle(theme.text)
            case .small:
                Text(text).font(.footnote.weight(.bold)).foregroundStyle(theme.dim)
            case .rule:
                VStack(alignment: .leading, spacing: 5) {
                    Text(text).font(theme.title(.headline, .headline, .heavy)).titled(theme).foregroundStyle(theme.text)
                    theme.text.frame(height: 3).accessibilityHidden(true)
                }
            }
        }
        .accessibilityAddTraits(.isHeader)
    }
}

/// What a list row lies on: stripes, a line under it, both or neither.
struct Striped: ViewModifier {
    @Environment(\.theme) private var theme
    let row: Int
    /// Where the line starts: under the words, past the cover.
    var inset: CGFloat?

    func body(content: Content) -> some View {
        if theme.stripes, row % 2 == 1 {
            let ground = theme.background.under(theme.tile, 0.55)
            content.background(ground).environment(\.rowGround, ground).overlay(alignment: .bottom) { line }
        } else {
            content.overlay(alignment: .bottom) { line }
        }
    }

    @ViewBuilder private var line: some View {
        if theme.rowLines {
            theme.dim.opacity(0.3).frame(height: 0.5).padding(.leading, inset ?? theme.rows.song + 28)
                .allowsHitTesting(false).accessibilityHidden(true)
        }
    }
}

/// A playlist, album or artist as a row, the same on every page.
struct ItemRow: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var pins = Pins.shared
    let item: MusicItem
    var row = 0
    /// Smaller covers, in search results and on Home.
    var small = false
    /// The menu of press and hold as a "…" too, as on songs.
    var more = false
    /// Under a heading or a filter that says what they are already.
    var known = false

    var body: some View {
        let detail = known ? item.by : item.subtitle
        let isPlaying = model.playingSource?.id == item.id && model.hasTrack
        let side = small && theme.rows == .regular ? 56 : theme.rows.item
        HStack(spacing: 14) {
            ItemCover(item: item, radius: 4).frame(width: side, height: side).editorPart(.cover, "screen-tile")
            VStack(alignment: .leading, spacing: theme.rows == .compact ? 0 : 2) {
                Text(item.name).font(theme.rows.title.weight(.semibold)).lineLimit(1)
                    .foregroundStyle(isPlaying ? theme.switchOn : theme.text)
                    .editorPart(.title, "screen-text")
                HStack(spacing: 5) {
                    if pins.has(item) { PinMark() }
                    if !detail.isEmpty { Text(detail).font(theme.rows.detail).foregroundStyle(theme.dim).lineLimit(1).editorPart(.colours, "screen-dim") }
                }
            }
            Spacer(minLength: 0)
            if isPlaying { PlayingBars().editorPart(.colours, "screen-accent") }
            if more {
                Menu { ItemMenu(item: item) } label: {
                    Image(systemName: "ellipsis").font(.body.weight(.semibold)).foregroundStyle(theme.dim)
                        .frame(width: 36, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(CleanTapStyle(pressedOpacity: 1))
                .accessibilityLabel("More for \(item.name)")
            }
        }
        .padding(.horizontal, 16).padding(.vertical, theme.rows.gap + 1)
        .frame(minHeight: 44)
        .modifier(Striped(row: row, inset: side + 30))
        .contentShape(Rectangle())
    }
}

/// The pin beside what is kept at the top.
struct PinMark: View {
    @Environment(\.theme) private var theme
    var body: some View {
        Image(systemName: "pin.fill").font(.caption2).rotationEffect(.degrees(45))
            .foregroundStyle(theme.switchOn).accessibilityLabel("Pinned")
    }
}

/// Titles in the top bar are UIKit's and don't follow the theme's type by
/// themselves ("Your Library" in plain letters over a typewriter page).
@MainActor enum BarTitles {
    /// Bars already on screen, and every one made from now on.
    static func use(_ type: BarType) {
        TextSizer.use(type.size)
        set(type, on: UINavigationBar.appearance())
        func visit(_ view: UIView) {
            if let bar = view as? UINavigationBar { set(type, on: bar) } else { view.subviews.forEach(visit) }
        }
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).forEach(visit)
    }

    static func set(_ type: BarType, on bar: UINavigationBar) {
        let large = font(.largeTitle, .bold, type), small = font(.headline, .semibold, type)
        if bar.largeTitleTextAttributes?[.font] as? UIFont != large { bar.largeTitleTextAttributes = large.map { [.font: $0] } }
        if bar.titleTextAttributes?[.font] as? UIFont != small { bar.titleTextAttributes = small.map { [.font: $0] } }
    }

    /// Nil for the phone's own type, which the bar uses anyway.
    static func font(_ style: UIFont.TextStyle, _ weight: UIFont.Weight, _ type: BarType) -> UIFont? {
        var shape: UIFontDescriptor.SystemDesign?
        switch type.design {
        case .rounded: shape = .rounded
        case .serif: shape = .serif
        case .monospaced: shape = .monospaced
        default: break
        }
        guard shape != nil || type.face != .same || type.width != nil else { return nil }
        // Not past the size where the bar itself stops growing.
        let chosen = type.size.category(on: UIApplication.shared.preferredContentSizeCategory)
        let limit = UITraitCollection(preferredContentSizeCategory: chosen.isAccessibilityCategory ? .extraExtraExtraLarge : chosen)
        let size = UIFontDescriptor.preferredFontDescriptor(withTextStyle: style, compatibleWith: limit).pointSize
        if let own = type.face.uiFont(size) { return own }
        if let width = type.width { return UIFont.systemFont(ofSize: size, weight: weight, width: width == .condensed ? .condensed : .expanded) }
        return shape.flatMap { UIFont.systemFont(ofSize: size, weight: weight).fontDescriptor.withDesign($0) }.map { UIFont(descriptor: $0, size: size) }
    }
}
