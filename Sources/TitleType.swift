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
}

extension Theme {
    var barType: BarType { BarType(design: fontDesign, face: titleFace) }

    /// The type of a title that would be `plain` in a theme with nothing
    /// chosen. `grows` is false where there's no room for a bigger one.
    func title(_ plain: Font, _ style: UIFont.TextStyle, _ weight: Font.Weight = .bold, grows: Bool = true) -> Font {
        let scale = grows ? titleSize.scale : 1
        guard titleFace != .same || scale != 1 else { return plain.weight(weight) }
        // Follows the text size set on the phone.
        let size = UIFont.preferredFont(forTextStyle: style).pointSize * scale
        return titleFace.uiFont(size).map { Font($0) } ?? .system(size: size, weight: weight)
    }

    /// For `.textCase`: VoiceOver still reads the words, not letters.
    var titleCase: Text.Case? { titleCaps ? .uppercase : nil }

    /// The app sets its type for everything inside it, which would swap a
    /// title's own letters for the plain ones; nil keeps them.
    var titleDesign: Font.Design? { titleFace == .same ? fontDesign : nil }
}

extension View {
    /// With `theme.title(…)`: the title's own letters and capitals.
    func titled(_ theme: Theme, upper: Bool = false) -> some View {
        textCase(upper ? .uppercase : theme.titleCase).fontDesign(theme.titleDesign)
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

    var body: some View {
        Image(uiImage: Self.picture).resizable(resizingMode: .tile)
            .ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
    }
}
