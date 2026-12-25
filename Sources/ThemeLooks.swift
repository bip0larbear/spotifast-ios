import SwiftUI
import UIKit

/// The colours of a theme's other look: the light one of a dark theme, or the
/// dark one of a light theme. Everything else is the same in both.
struct ThemeLook: Codable, Equatable {
    var background: String
    var tile: String
    var text: String
    var dim: String
    var accent: String
    /// "#RRGGBB", never "album", as in ThemeSpec.
    var fadeTo: String?
}

extension ThemeLook {
    /// Colours for the other look, made from these: the same hues, the main
    /// colour moved only as far as it must to be seen. A start, to paint on.
    func opposite(dark: Bool) -> ThemeLook {
        let album = CoverRole.album
        let ground = ThemeSpec.color(background) ?? .gray
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(ground).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        func shade(_ most: CGFloat, _ bright: CGFloat) -> Color {
            Color(uiColor: UIColor(hue: h, saturation: min(s, most), brightness: bright, alpha: 1))
        }
        let base = dark ? shade(0.5, 0.09) : shade(0.08, 0.97)
        var main = ThemeSpec.color(accent) ?? .green
        for _ in 0..<12 where main.contrast(with: base) < 3.1 { main = main.under(dark ? .white : .black, 0.12) }
        return ThemeLook(background: background == album ? album : base.hex,
                         tile: tile == album ? album : (dark ? shade(0.45, 0.19) : shade(0.1, 0.89)).hex,
                         text: text == album ? album : (dark ? shade(0.06, 0.97) : shade(0.4, 0.1)).hex,
                         dim: dim == album ? album : (dark ? shade(0.12, 0.7) : shade(0.25, 0.38)).hex,
                         accent: accent == album ? album : main.hex,
                         fadeTo: fadeTo == nil ? nil : base.under(main, dark ? 0.35 : 0.25).hex)
    }
}

extension Color {
    /// From 1 (the same) to 21 (black on white), as the web's guidelines count it.
    func contrast(with other: Color) -> Double {
        let a = luminance + 0.05, b = other.luminance + 0.05
        return max(a, b) / min(a, b)
    }
}

extension ThemeSpec {
    /// The colours being painted now.
    var look: ThemeLook {
        get { ThemeLook(background: background, tile: tile, text: text, dim: dim, accent: accent, fadeTo: fadeTo) }
        set {
            background = newValue.background; tile = newValue.tile; text = newValue.text
            dim = newValue.dim; accent = newValue.accent; fadeTo = newValue.fadeTo
        }
    }

    /// A light and a dark look in one theme, on and off.
    var twoLooks: Bool? {
        get { other != nil }
        set {
            guard newValue == true else { other = nil; return }
            if other == nil { other = look.opposite(dark: dark == false) }
        }
    }

    /// Turns to the theme's other look, or to light or dark if it has one look.
    mutating func turn() {
        if let next = other { other = look; look = next }
        dark = !(dark ?? true)
    }

    /// Every look of the theme: one, or a dark and a light one that share the
    /// theme's id as their family, so Appearance picks between them.
    func looks(prefix: String = "") -> [Theme] {
        guard let one = theme(prefix: prefix) else { return [] }
        var turned = self
        turned.turn()
        guard other != nil, let two = turned.theme(prefix: prefix) else { return [one] }
        return [one, two].sorted { a, _ in a.scheme == .dark }.map { look in
            look.with { $0.family = one.id }.called(one.id + (look.scheme == .dark ? "~dark" : "~light"),
                                                    one.name + (look.scheme == .dark ? " · Dark" : " · Light"))
        }
    }

    /// The id a look's theme is kept under.
    static func kept(_ id: String) -> String { id.components(separatedBy: "~")[0] }
}

/// The size of all words in a theme, on top of the size set on the phone.
enum TextSize: String, CaseIterable, Identifiable {
    case small, regular, large

    var id: String { rawValue }
    var name: String {
        switch self { case .small: "Small"; case .regular: "Normal"; case .large: "Large" }
    }
    /// How big its sample letter is in the editor.
    var sample: CGFloat {
        switch self { case .small: 15; case .regular: 20; case .large: 26 }
    }

    /// The phone's own size, kept up to date by `TextSizer`.
    static var phone = UIContentSizeCategory.large

    private static let steps: [UIContentSizeCategory] = [.extraSmall, .small, .medium, .large, .extraLarge, .extraExtraLarge, .extraExtraExtraLarge]

    /// Two of iOS's own steps down or up. Somebody who set one of the very big
    /// sizes needs it: a theme never makes that smaller, nor any bigger.
    func category(on phone: UIContentSizeCategory = TextSize.phone) -> UIContentSizeCategory {
        guard self != .regular, let at = Self.steps.firstIndex(of: phone) else { return phone }
        let to = at + (self == .small ? -2 : 2)
        return Self.steps[min(max(to, 0), Self.steps.count - 1)]
    }
}

/// Gives the whole app the theme's text size, as iOS's own setting would:
/// every page, sheet, menu and top bar follows.
@MainActor enum TextSizer {
    private static var size = TextSize.regular
    private static var watching = false

    static func use(_ new: TextSize) {
        size = new
        if !watching {
            watching = true
            let center = NotificationCenter.default
            // The size changed on the phone; a new window (the first one too).
            for name in [UIContentSizeCategory.didChangeNotification, UIWindow.didBecomeVisibleNotification] {
                center.addObserver(forName: name, object: nil, queue: .main) { _ in MainActor.assumeIsolated { apply() } }
            }
        }
        apply()
    }

    private static func apply() {
        TextSize.phone = UIApplication.shared.preferredContentSizeCategory
        for window in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).flatMap(\.windows) {
            if size != .regular {
                window.traitOverrides.preferredContentSizeCategory = size.category()
            } else if window.traitOverrides.contains(UITraitPreferredContentSizeCategory.self) {
                window.traitOverrides.remove(UITraitPreferredContentSizeCategory.self)
            }
        }
    }
}

/// The letters of everything but titles: the phone's own type in its six cuts.
struct TextLetters: Identifiable {
    /// As written in a theme.
    let id: String
    let name: String
    var design = Font.Design.default
    var width: Font.Width?

    static let all = [
        TextLetters(id: "default", name: "Plain"),
        TextLetters(id: "rounded", name: "Rounded", design: .rounded),
        TextLetters(id: "serif", name: "Book", design: .serif),
        TextLetters(id: "monospaced", name: "Code", design: .monospaced),
        TextLetters(id: "narrow", name: "Narrow", width: .condensed),
        TextLetters(id: "wide", name: "Wide", width: .expanded),
    ]
    static func named(_ id: String?) -> TextLetters {
        let wanted = id?.lowercased() == "mono" ? "monospaced" : id?.lowercased()
        return all.first { $0.id == wanted } ?? all[0]
    }
    static func of(_ look: Theme) -> TextLetters {
        all.first { $0.design == look.fontDesign && $0.width == look.fontWidth } ?? all[0]
    }
}

extension View {
    /// The theme's plain type for everything inside.
    func lettered(_ look: Theme) -> some View { fontDesign(look.fontDesign).fontWidth(look.fontWidth) }
}
