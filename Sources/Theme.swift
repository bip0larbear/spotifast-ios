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

    /// Spotify's layout in stock iOS parts. The default.
    static let spotify = Theme(
        id: "spotify",
        name: "Spotify-style",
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

    static let all: [Theme] = [spotify]

    static func named(_ id: String) -> Theme {
        all.first { $0.id == id } ?? spotify
    }
}

private struct ThemeKey: EnvironmentKey {
    static let defaultValue = Theme.spotify
}

extension EnvironmentValues {
    var theme: Theme {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
}
