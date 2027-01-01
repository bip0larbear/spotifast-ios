import SwiftUI

/// What "in Liked Songs" looks like. A theme without a choice of its own has
/// the heart, or Spotify's plus and tick with the big menus.
enum LikeMark: String, CaseIterable, Identifiable {
    case heart, star, plus, thumb, bookmark, flame

    var id: String { rawValue }
    var name: String {
        switch self {
        case .heart: "Heart"
        case .star: "Star"
        case .plus: "Plus and tick"
        case .thumb: "Thumbs up"
        case .bookmark: "Bookmark"
        case .flame: "Flame"
        }
    }

    func symbol(_ on: Bool) -> String {
        switch self {
        case .heart: on ? "heart.fill" : "heart"
        case .star: on ? "star.fill" : "star"
        case .plus: on ? "checkmark.circle.fill" : "plus.circle"
        case .thumb: on ? "hand.thumbsup.fill" : "hand.thumbsup"
        case .bookmark: on ? "bookmark.fill" : "bookmark"
        case .flame: on ? "flame.fill" : "flame"
        }
    }
    /// White on the Liked Songs square: always a picture, never a tick.
    var badge: String { self == .plus ? "heart.fill" : symbol(true) }
    var off: String {
        switch self {
        case .heart: "heart.slash"
        case .plus, .flame: "minus.circle"
        case .star: "star.slash"
        case .thumb: "hand.thumbsdown"
        case .bookmark: "bookmark.slash"
        }
    }
}

extension Theme {
    var mark: LikeMark { likeMark ?? (ticks ? .plus : .heart) }
}

/// The calm player's colours: the cover's average, quieter and darker, from
/// top to bottom, and words in a pale shade of it.
enum CalmColours {
    /// Hue, how strong, how bright.
    static func parts(_ colour: UIColor) -> (hue: CGFloat, strong: CGFloat, bright: CGFloat) {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        colour.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return (h, s, b)
    }
    /// Never so bright that white words on it are hard to read.
    static func ground(_ colour: UIColor, rich: Bool = false) -> (top: UIColor, foot: UIColor) {
        var c = parts(colour)
        if rich {
            // Darkening a cream or a powder blue leaves a grey: its hue is
            // brought out instead. What has next to none stays grey, and
            // deeper, so the page doesn't look washed out beside the cover.
            let hued = min(1, max(0, (c.strong - 0.05) / 0.07))
            c.strong = max(c.strong, 0.46 * hued)
            c.bright *= 0.3 + 0.7 * hued
        }
        return (dark(c.hue, min(rich ? 0.66 : 0.5, c.strong * 1.1), 0.3 + 0.24 * c.bright),
                dark(c.hue, min(rich ? 0.72 : 0.55, c.strong * 1.25), 0.18 + 0.16 * c.bright))
    }
    /// Yellow and green look brighter than blue at the same setting: those go darker.
    private static func dark(_ hue: CGFloat, _ strong: CGFloat, _ bright: CGFloat, most: CGFloat = 0.16) -> UIColor {
        var bright = bright
        var colour = UIColor(hue: hue, saturation: strong, brightness: bright, alpha: 1)
        while lightness(colour) > most, bright > 0.1 {
            bright -= 0.02
            colour = UIColor(hue: hue, saturation: strong, brightness: bright, alpha: 1)
        }
        return colour
    }
    /// One plain colour for a whole page or a band: deep enough for small words in `lit`.
    static func plain(_ colour: UIColor) -> UIColor {
        let c = parts(ground(colour, rich: true).top)
        return dark(c.hue, c.strong, c.bright, most: 0.07)
    }
    /// A hue as deep as it takes to be `clear` (4.5 for small words) on a pale page.
    static func deep(_ hue: CGFloat, _ strong: CGFloat, on page: UIColor, clear: CGFloat) -> UIColor {
        let light = lightness(page) + 0.05
        var bright: CGFloat = 0.9
        var colour = UIColor(hue: hue, saturation: strong, brightness: bright, alpha: 1)
        while light / (lightness(colour) + 0.05) < clear, bright > 0.05 {
            bright -= 0.02
            colour = UIColor(hue: hue, saturation: strong, brightness: bright, alpha: 1)
        }
        return colour
    }
    /// Small words in the cover's own colour on a pale page.
    static func soft(_ colour: UIColor, on page: UIColor) -> Color {
        let c = parts(colour)
        return Color(uiColor: deep(c.hue, c.strong < 0.06 ? c.strong : max(0.5, c.strong), on: page, clear: 4.8))
    }
    /// Small words and lines in the cover's own colour, on `plain`.
    static func lit(_ colour: UIColor) -> UIColor {
        let c = parts(colour)
        var strong = min(0.55, c.strong)
        var lit = UIColor(hue: c.hue, saturation: strong, brightness: 0.96, alpha: 1)
        while lightness(lit) < 0.54, strong > 0.02 {
            strong -= 0.03
            lit = UIColor(hue: c.hue, saturation: max(0, strong), brightness: 0.96, alpha: 1)
        }
        return lit
    }
    /// 0 for black to 1 for white, as the eye takes it.
    static func lightness(_ colour: UIColor) -> CGFloat {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        colour.getRed(&r, green: &g, blue: &b, alpha: &a)
        func line(_ v: CGFloat) -> CGFloat { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * line(r) + 0.7152 * line(g) + 0.0722 * line(b)
    }
    static func words(_ colour: UIColor) -> UIColor {
        let c = parts(colour)
        return UIColor(hue: c.hue, saturation: min(0.16, c.strong * 0.5), brightness: 0.95, alpha: 1)
    }
}

struct CalmBackground: View {
    @Environment(\.theme) private var theme
    @ObservedObject private var cover = CoverTint.shared
    var body: some View {
        if theme.litRoom { LitRoom() } else { page }
    }

    private var page: some View {
        let c = CalmColours.ground(theme.ground(of: cover) ?? UIColor(theme.playerBase), rich: theme.playButton == .mark)
        // Under a cover that goes to the edges the page is one plain colour.
        let plain = theme.coverEdges ? theme.edgePage(cover) : nil
        return LinearGradient(colors: [Color(uiColor: plain ?? c.top), Color(uiColor: plain ?? c.foot)], startPoint: .init(x: 0.5, y: 0.25), endPoint: .bottom)
            .animation(.easeInOut(duration: 0.4), value: cover.color)
    }
}
