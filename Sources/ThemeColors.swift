import SwiftUI

/// A set of five colours that go together. Picking one in the editor changes
/// a theme's colours and leaves its shapes and layout alone.
struct Palette: Identifiable {
    let name: String
    let background, tile, text, dim, accent: String
    var dark = true
    var id: String { name.lowercased().replacingOccurrences(of: " ", with: "-") }

    /// What it looks like, for the ones named after a code editor's colours.
    var plain: String {
        ["Mocha": "Lilac night", "Dracula": "Purple dusk", "Nord": "Ice blue", "Gruvbox": "Mustard", "Tokyo Night": "Blue night",
         "Rose Pine": "Dusty rose", "Latte": "Milk"][name] ?? name
    }

    /// Sets only the new theme editor offers, until it passes its judges.
    static let unproven: Set = ["Lamplight", "Soul", "Bold print"]

    func paint(_ spec: inout ThemeSpec) {
        // A light set goes on the light look of a theme that has both.
        if spec.other != nil, (spec.dark ?? true) != dark { spec.turn() }
        spec.background = background; spec.tile = tile; spec.text = text; spec.dim = dim; spec.accent = accent
        spec.dark = dark
        spec.fadeTo = nil
        // The cover's colour would hide the palette on Now Playing.
        spec.coverTint = false
    }

    /// Pure black first (OLED screens turn those pixels off), then the open
    /// colour schemes people know from other apps.
    /// The ones named for what they look like first; colour sets known from code editors last.
    static let friendly: [Palette] = {
        let known: Set<String> = ["Mocha", "Dracula", "Nord", "Gruvbox", "Tokyo Night", "Rose Pine", "Latte"]
        return all.filter { !known.contains($0.name) } + all.filter { known.contains($0.name) }
    }()

    static let all: [Palette] = [
        Palette(name: "Pure black", background: "#000000", tile: "#141414", text: "#FFFFFF", dim: "#A0A0A0", accent: "#1ED760"),
        Palette(name: "Lamplight", background: "#1C120C", tile: "#35231A", text: "#FFEBD2", dim: "#C9A888", accent: "#FFA94D"),
        Palette(name: "Soul", background: "#2B1710", tile: "#4A2A1A", text: "#F6E3BC", dim: "#CDAA7C", accent: "#E0A526"),
        Palette(name: "Bold print", background: "#F1EEE6", tile: "#DEDACF", text: "#0A0A0A", dim: "#4F4D48", accent: "#D7261E", dark: false),
        Palette(name: "Mocha", background: "#1E1E2E", tile: "#313244", text: "#CDD6F4", dim: "#A6ADC8", accent: "#CBA6F7"),
        Palette(name: "Dracula", background: "#282A36", tile: "#44475A", text: "#F8F8F2", dim: "#B4B8CC", accent: "#BD93F9"),
        Palette(name: "Nord", background: "#2E3440", tile: "#3B4252", text: "#ECEFF4", dim: "#B3BCCB", accent: "#88C0D0"),
        Palette(name: "Gruvbox", background: "#282828", tile: "#3C3836", text: "#EBDBB2", dim: "#BDAE93", accent: "#FABD2F"),
        Palette(name: "Tokyo Night", background: "#1A1B26", tile: "#292E42", text: "#C0CAF5", dim: "#9AA5CE", accent: "#7AA2F7"),
        Palette(name: "Rose Pine", background: "#191724", tile: "#26233A", text: "#E0DEF4", dim: "#908CAA", accent: "#EBBCBA"),
        Palette(name: "Forest", background: "#2D353B", tile: "#3D484D", text: "#D3C6AA", dim: "#A6AFA0", accent: "#A7C080"),
        Palette(name: "Neon", background: "#12041F", tile: "#2A0E45", text: "#F6E7FF", dim: "#B79BCB", accent: "#FF3CAC"),
        Palette(name: "Coffee", background: "#1F1712", tile: "#33271F", text: "#F3E9DD", dim: "#B8A48F", accent: "#D9A066"),
        Palette(name: "Latte", background: "#EFF1F5", tile: "#DCE0E8", text: "#4C4F69", dim: "#5C5F77", accent: "#8839EF", dark: false),
        Palette(name: "Paper", background: "#FDF6E3", tile: "#EEE8D5", text: "#33464D", dim: "#5F6F75", accent: "#1F78B4", dark: false),
    ]
}

/// One of a theme's five colours, with what it paints in plain words.
enum ColourPart: String, CaseIterable, Identifiable {
    case background, accent, text, dim, tile

    var id: String { rawValue }
    var name: String {
        switch self {
        case .background: "Background"
        case .accent: "Main"
        case .text: "Words"
        case .dim: "Faded"
        case .tile: "Boxes"
        }
    }
    var paints: String {
        switch self {
        case .background: "Behind every page"
        case .accent: "What's playing, lit buttons, the timeline"
        case .text: "Titles and names"
        case .dim: "Artists, small text and quiet icons"
        case .tile: "Cards, chips and the search box"
        }
    }
    var key: WritableKeyPath<ThemeSpec, String> {
        switch self {
        case .background: \.background
        case .accent: \.accent
        case .text: \.text
        case .dim: \.dim
        case .tile: \.tile
        }
    }
    /// The colour a touched part of the preview is painted with.
    init(part: String) {
        self = part.contains("dim") || part.contains("Info") ? .dim : .accent
    }
}

/// Reads the `color.ini` colour schemes made for the desktop Spotify app:
/// `[Scheme]` headings with `name = RRGGBB` lines. Text only; nothing but
/// the five colours is taken from it.
enum ColorIni {
    static let maxBytes = 64 * 1024
    static let maxSchemes = 40

    static func read(_ text: String, id: String) -> [ThemeSpec] {
        guard text.utf8.count <= maxBytes else { return [] }
        var schemes: [(name: String, colours: [String: String])] = []
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix(";") || line.hasPrefix("//") || line.hasPrefix("#") { continue }
            if line.hasPrefix("["), let close = line.firstIndex(of: "]") {
                guard schemes.count < maxSchemes else { break }
                schemes.append((ThemeFile.clean(String(line[line.index(after: line.startIndex)..<close]), max: 30), [:]))
                continue
            }
            let parts = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2, !schemes.isEmpty else { continue }
            // A note may follow the colour.
            let value = parts[1].split(whereSeparator: { $0 == " " || $0 == ";" || $0 == "\t" }).first.map(String.init) ?? ""
            if let hex = ThemeFile.hex(value), hex.hasPrefix("#") { schemes[schemes.count - 1].colours[parts[0].lowercased()] = hex }
        }
        var out: [ThemeSpec] = []
        for (name, c) in schemes {
            func first(_ keys: String...) -> String? { keys.lazy.compactMap { c[$0] }.first }
            guard let background = first("main", "main_bg"), let text = first("text", "main_fg"),
                  let accent = first("button", "button-active", "accent") else { continue }
            var spec = ThemeSpec(id: out.isEmpty ? id : "own-" + UUID().uuidString.prefix(8).lowercased(),
                                 name: name.isEmpty ? "Shared colours" : name, detail: nil,
                                 background: background, tile: first("card", "player", "sidebar", "highlight-elevated") ?? background,
                                 text: text, dim: first("subtext", "secondary_fg") ?? text, accent: accent,
                                 dark: isDark(background))
            // A tile the same as the page would vanish into it.
            if spec.tile == background, let other = first("sidebar", "highlight-elevated", "selected-row", "shadow"), other != background { spec.tile = other }
            out.append(spec)
        }
        return out
    }

    static func isDark(_ hex: String) -> Bool {
        guard let v = UInt32(hex.dropFirst(), radix: 16) else { return true }
        let r = Double(v >> 16 & 255), g = Double(v >> 8 & 255), b = Double(v & 255)
        return (0.299 * r + 0.587 * g + 0.114 * b) < 140
    }
}

extension Color {
    /// Too dark to be seen on a dark chip.
    var isDim: Bool {
        var w: CGFloat = 0
        UIColor(self).getWhite(&w, alpha: nil)
        return w < 0.2
    }

    /// More than a tint: not white, grey or black.
    var colourful: Bool {
        var s: CGFloat = 0, b: CGFloat = 0
        UIColor(self).getHue(nil, saturation: &s, brightness: &b, alpha: nil)
        return s * b > 0.18
    }
}
