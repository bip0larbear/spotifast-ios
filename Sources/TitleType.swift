import SwiftUI
import UIKit

/// The letters of a theme's titles: the song's name, page names, headings.
/// Everything else keeps the theme's plain type, which stays easy to read.
/// All of these are on every iPhone; nothing is downloaded.
enum TitleFace: String, CaseIterable, Identifiable {
    /// The same letters as the rest of the app.
    case same
    case poster, wide, soul, slab, modern, fashion, engraved, typewriter, marker, chalk, hand, script

    var id: String { rawValue }
    var name: String {
        switch self {
        case .same: "Same as text"
        case .poster: "Poster"
        case .wide: "Wide"
        case .soul: "Seventies"
        case .slab: "Slab"
        case .modern: "Modern"
        case .fashion: "Fashion"
        case .engraved: "Engraved"
        case .typewriter: "Typewriter"
        case .marker: "Marker"
        case .chalk: "Chalk"
        case .hand: "Handwritten"
        case .script: "Script"
        }
    }

    /// The phone's name for it; nil for the phone's own type.
    var file: String? {
        switch self {
        case .same, .poster, .wide: nil
        case .soul: "Superclarendon-Black"
        case .slab: "Rockwell-Bold"
        case .modern: "Futura-Bold"
        case .fashion: "Didot-Bold"
        case .engraved: "Copperplate-Bold"
        case .typewriter: "AmericanTypewriter-Bold"
        case .marker: "MarkerFelt-Wide"
        case .chalk: "Chalkduster"
        case .hand: "BradleyHandITCTT-Bold"
        case .script: "SnellRoundhand-Black"
        }
    }

    /// Nil for `same`: whoever asks uses the theme's own type.
    func uiFont(_ size: CGFloat) -> UIFont? {
        switch self {
        case .same: nil
        case .poster: UIFont.systemFont(ofSize: size * 1.15, weight: .black, width: .compressed)
        case .wide: UIFont.systemFont(ofSize: size * 0.9, weight: .heavy, width: .expanded)
        default: file.flatMap { UIFont(name: $0, size: size) } ?? UIFont.systemFont(ofSize: size, weight: .bold)
        }
    }
}

enum TitleSize: String, CaseIterable, Identifiable {
    case regular, large, huge
    var id: String { rawValue }
    var name: String {
        switch self { case .regular: "Normal"; case .large: "Large"; case .huge: "Huge" }
    }
    var scale: CGFloat {
        switch self { case .regular: 1; case .large: 1.3; case .huge: 1.7 }
    }
}

/// What the top bar's titles need to know, which are UIKit's.
struct BarType: Equatable {
    var design = Font.Design.default
    var face = TitleFace.same
    var width: Font.Width?
    var size = TextSize.regular
}

extension Theme {
    var barType: BarType { BarType(design: fontDesign, face: titleFace, width: fontWidth, size: textSize) }

    /// The type of a title that would be `plain` in a theme with nothing
    /// chosen. `grows` is false where there's no room for a bigger one.
    func title(_ plain: Font, _ style: UIFont.TextStyle, _ weight: Font.Weight = .bold, grows: Bool = true) -> Font {
        let scale = grows ? titleSize.scale : 1
        guard titleFace != .same || scale != 1 else { return plain.weight(weight) }
        // Follows the text size set on the phone, and the theme's own.
        let wanted = textSize == .regular ? nil : UITraitCollection(preferredContentSizeCategory: textSize.category())
        let size = UIFont.preferredFont(forTextStyle: style, compatibleWith: wanted).pointSize * scale
        return titleFace.uiFont(size).map { Font($0) } ?? .system(size: size, weight: weight)
    }

    /// For `.textCase`: VoiceOver still reads the words, not letters.
    var titleCase: Text.Case? { titleCaps ? .uppercase : nil }

    /// The app sets its type for everything inside it, which would swap a
    /// title's own letters for the plain ones; nil keeps them.
    var titleDesign: Font.Design? { titleFace == .same ? fontDesign : nil }
    var titleWidth: Font.Width? { titleFace == .same ? fontWidth : nil }

    /// The artist's name under the title on Now Playing, in letters of its own.
    func artist(_ plain: Font, _ style: UIFont.TextStyle) -> Font {
        guard artistFace != .same else { return plain }
        let wanted = textSize == .regular ? nil : UITraitCollection(preferredContentSizeCategory: textSize.category())
        return artistFace.uiFont(UIFont.preferredFont(forTextStyle: style, compatibleWith: wanted).pointSize).map { Font($0) } ?? plain
    }

    /// For the small pictures of a theme.
    func artist(small size: CGFloat) -> Font {
        artistFace.uiFont(size).map { Font($0) } ?? .system(size: size, design: fontDesign)
    }
}

extension View {
    /// With `theme.title(…)`: the title's own letters and capitals.
    func titled(_ theme: Theme, upper: Bool = false) -> some View {
        textCase(upper ? .uppercase : theme.titleCase).fontDesign(theme.titleDesign).fontWidth(theme.titleWidth)
    }
}

extension View {
    /// With `theme.artist(…)`: the name's own letters.
    func artistNamed(_ theme: Theme) -> some View {
        let own = theme.artistFace != .same
        return fontDesign(own ? nil : theme.fontDesign).fontWidth(own ? nil : theme.fontWidth)
    }
}

/// A worn, printed look: fine specks over the pages and Now Playing. One
/// small still picture, repeated, so it costs next to nothing while scrolling.
struct Grain: View {
    static let picture: UIImage = {
        let side = 180
        var seed: UInt64 = 0x9E37_79B9_7F4A_7C15
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        for i in 0..<(side * side) {
            seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17
            let roll = Int(seed >> 40 & 0xFF)
            // Mostly faint; now and then a speck, as on old paper.
            let alpha = roll < 3 ? 90 : roll / 9
            let ink = seed >> 56 & 1 == 0 ? 0 : alpha
            bytes[i * 4] = UInt8(ink); bytes[i * 4 + 1] = UInt8(ink); bytes[i * 4 + 2] = UInt8(ink); bytes[i * 4 + 3] = UInt8(alpha)
        }
        guard let data = CGDataProvider(data: Data(bytes) as CFData),
              let made = CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4,
                                 space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                 provider: data, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return UIImage() }
        return UIImage(cgImage: made, scale: 2, orientation: .up)
    }()

    nonisolated static let usual = 0.35
    nonisolated static let range = 0.1...1.0
    var wear = usual

    /// Where the marks go, from 0 to 1 across the screen: always the same, and
    /// more of them the more it is worn.
    struct Mark: Equatable { let x, y, length, tilt, ink: Double }
    nonisolated static func scratches(_ wear: Double) -> [Mark] {
        var seed: UInt64 = 0xD1B5_4A32_D192_ED03
        func next() -> Double {
            seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17
            return Double(seed >> 11) / 9_007_199_254_740_992
        }
        let many = Int((max(0, wear - usual) / (1 - usual) * 34).rounded())
        return (0..<many).map { _ in Mark(x: next(), y: next(), length: 0.03 + next() * 0.16, tilt: (next() - 0.5) * 1.2, ink: 0.08 + next() * 0.2) }
    }
    /// How strongly the folds and the rubbed edges show.
    nonisolated static func folds(_ wear: Double) -> Double { max(0, wear - 0.6) / 0.4 }

    var body: some View {
        ZStack {
            Image(uiImage: Self.picture).resizable(resizingMode: .tile).opacity(min(1, wear / Self.usual))
            if wear > Self.usual { marks }
        }
        .ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
    }

    /// Drawn as shapes, not on a `Canvas`: that came out cut off in the editor's small phone.
    private var marks: some View {
        let lines = Self.scratches(wear), folds = Self.folds(wear)
        return ZStack {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, m in
                Scratch(mark: m).stroke(.white.opacity(m.ink), lineWidth: 0.7)
                Scratch(mark: m).stroke(.black.opacity(m.ink), lineWidth: 0.7).offset(x: 0.8, y: 0.4)
            }
            if folds > 0 {
                // Folded once each way, and rubbed at the edges, like an old sleeve.
                ForEach([true, false], id: \.self) { upright in
                    Fold(upright: upright).stroke(.white.opacity(0.2 * folds), lineWidth: 1)
                    Fold(upright: upright).stroke(.black.opacity(0.28 * folds), lineWidth: 1.4).offset(x: 1.2, y: 1.2)
                }
                Rectangle().stroke(.black.opacity(0.05 * folds), lineWidth: 26)
                Rectangle().stroke(.black.opacity(0.07 * folds), lineWidth: 14)
                Rectangle().stroke(.black.opacity(0.1 * folds), lineWidth: 6)
            }
        }
    }

    private struct Scratch: Shape {
        let mark: Mark
        func path(in rect: CGRect) -> Path {
            let from = CGPoint(x: CGFloat(mark.x) * rect.width, y: CGFloat(mark.y) * rect.height), long = CGFloat(mark.length) * rect.height
            var line = Path()
            line.move(to: from)
            line.addLine(to: CGPoint(x: from.x + CGFloat(sin(mark.tilt)) * long, y: from.y + CGFloat(cos(mark.tilt)) * long))
            return line
        }
    }

    private struct Fold: Shape {
        let upright: Bool
        func path(in rect: CGRect) -> Path {
            var fold = Path()
            fold.move(to: upright ? CGPoint(x: rect.width * 0.52, y: 0) : CGPoint(x: 0, y: rect.height * 0.47))
            fold.addLine(to: upright ? CGPoint(x: rect.width * 0.5, y: rect.height) : CGPoint(x: rect.width, y: rect.height * 0.48))
            return fold
        }
    }
}
