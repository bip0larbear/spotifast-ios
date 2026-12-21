import SwiftUI

/// One look for the whole app. Every screen reads its colors and shapes from
/// the theme in the environment, so a new look is one new `Theme` value.
struct Theme: Identifiable, Equatable {
    let id: String
    let name: String
    let detail: String
    /// Screen background.
    let background: Color
    /// Tiles, chips, search field.
    let tile: Color
    /// Grouped rows in sheets.
    let group: Color
    let text: Color
    let dim: Color
    let tabBar: Color
    /// Links and checkmarks in sheets (iOS blue).
    let link: Color
    let switchOn: Color
    /// Whether Now Playing and the mini player take their color from the cover.
    let tintsFromCover: Bool
    let tileRadius: CGFloat
    let coverRadius: CGFloat
    let scheme: ColorScheme

    /// The default: dark, big art, tiles.
    static let midnight = Theme(
        id: "midnight",
        name: "Midnight",
        detail: "Dark, big art, tiles",
        background: Color(red: 0.07, green: 0.07, blue: 0.07),
        tile: Color(red: 0.165, green: 0.165, blue: 0.165),
        group: Color(red: 0.173, green: 0.173, blue: 0.18),
        text: .white,
        dim: Color(red: 0.655, green: 0.655, blue: 0.655),
        tabBar: Color(red: 0.07, green: 0.07, blue: 0.07).opacity(0.94),
        link: Color(red: 0.251, green: 0.612, blue: 1.0),
        switchOn: Color(red: 0.188, green: 0.82, blue: 0.345),
        tintsFromCover: true,
        tileRadius: 6,
        coverRadius: 8,
        scheme: .dark
    )

    /// The player surfaces keep white text, so on a light theme they stay dark.
    var playerBase: Color { scheme == .dark ? tile : Color(white: 0.16) }

    private static func rgb(_ hex: UInt32) -> Color {
        Color(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }

    private static func make(_ id: String, _ name: String, _ detail: String, bg: UInt32, tile: UInt32, text: UInt32, dim: UInt32,
                             accent: UInt32, cover: Bool, radius: CGFloat, dark: Bool) -> Theme {
        Theme(id: id, name: name, detail: detail, background: rgb(bg), tile: rgb(tile), group: rgb(tile), text: rgb(text), dim: rgb(dim),
              tabBar: rgb(bg).opacity(0.94), link: rgb(accent), switchOn: rgb(accent), tintsFromCover: cover,
              tileRadius: radius, coverRadius: radius, scheme: dark ? .dark : .light)
    }

    static let spotifast = make("spotifast", "Spotifast", "Like the PC app, green on charcoal", bg: 0x0E0F12, tile: 0x1A1C21, text: 0xF2F3F5,
                                dim: 0x9AA0A6, accent: 0x1ED760, cover: true, radius: 8, dark: true)
    static let emberNight = make("ember-night", "Ember · Night", "Orange on black", bg: 0x111111, tile: 0x222222, text: 0xFFFFFF,
                                      dim: 0xA0A0A0, accent: 0xFF5500, cover: false, radius: 4, dark: true)
    static let emberDay = make("ember-day", "Ember · Day", "Orange on white", bg: 0xFFFFFF, tile: 0xF2F2F2, text: 0x222222,
                                    dim: 0x888888, accent: 0xFF5500, cover: false, radius: 4, dark: false)
    static let studioNight = make("studio-night", "Studio · Night", "Graphite and blue", bg: 0x1C1C1E, tile: 0x2C2C2E, text: 0xFFFFFF,
                                  dim: 0x98989F, accent: 0x0A84FF, cover: false, radius: 6, dark: true)
    static let studioDay = make("studio-day", "Studio · Day", "Light grey and blue", bg: 0xF5F5F7, tile: 0xE5E5EA, text: 0x1C1C1E,
                                dim: 0x6E6E73, accent: 0x007AFF, cover: false, radius: 6, dark: false)
    static let photocopy = make("photocopy", "Photocopy", "White on black, no colour", bg: 0x000000, tile: 0x141414, text: 0xFFFFFF,
                                dim: 0xAAAAAA, accent: 0xFFFFFF, cover: false, radius: 0, dark: true)
    static let redBlack = make("redblack", "Red and black", "Black with red", bg: 0x0A0505, tile: 0x1F0A0C, text: 0xF5E9E9,
                               dim: 0xA88A8C, accent: 0xE11D2E, cover: false, radius: 2, dark: true)

    static let all: [Theme] = [midnight, spotifast, emberNight, emberDay, studioNight, studioDay, photocopy, redBlack]

    /// Ids the themes had before they were renamed, so a saved choice keeps working.
    static let renamed = ["spotify": "midnight", "soundcloud-night": "ember-night", "soundcloud-day": "ember-day",
                          "itunes-night": "studio-night", "itunes-day": "studio-day"]

    static func named(_ id: String) -> Theme {
        let current = renamed[id] ?? id
        return all.first { $0.id == current } ?? midnight
    }
}

private struct ThemeKey: EnvironmentKey {
    static let defaultValue = Theme.midnight
}

extension EnvironmentValues {
    var theme: Theme {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
}
