import CoreImage
import SwiftUI
import UIKit

/// Where a cover made smaller than its space lies in it: 0 is the left or
/// top, 1 the right or bottom.
struct CoverPlace: Equatable {
    var scale, x, y: Double
    /// Past 1 it runs off the sides.
    static let scales = 0.25...1.35
    /// "Small cover": bottom left, over the title, for a picture behind it.
    static let small = CoverPlace(scale: 0.36, x: 0, y: 1)

    init(scale: Double?, x: Double?, y: Double?) {
        func kept(_ v: Double?, _ range: ClosedRange<Double>, _ usual: Double) -> Double {
            guard let v, v.isFinite else { return usual }
            return min(max(v, range.lowerBound), range.upperBound)
        }
        self.scale = kept(scale, Self.scales, 1); self.x = kept(x, 0...1, 0.5); self.y = kept(y, 0...1, 0.5)
    }

    func frame(in room: CGSize) -> CGRect {
        let whole = scale > 1 ? min(room.width, 560) : min(room.width, room.height, 560)
        let side = max(0, whole) * scale
        // Too tall for its space: down behind the title, never up over the top bar.
        return CGRect(x: (room.width - side) * x, y: max(0, room.height - side) * y, width: side, height: side)
    }

    /// Dragged by a finger; it stops at the edges of its space.
    func moved(by drag: CGSize, in room: CGSize) -> CoverPlace {
        let now = frame(in: room)
        let spareX = room.width - now.width, spareY = room.height - now.height
        return CoverPlace(scale: scale, x: abs(spareX) > 1 ? x + drag.width / spareX : x, y: spareY > 1 ? y + drag.height / spareY : y)
    }
}

/// How the song's cover is printed on Now Playing.
enum CoverInk: String, CaseIterable, Identifiable {
    case natural, mono, main, words
    var id: String { rawValue }
    var name: String { switch self { case .natural: "As it is"; case .mono: "Black and white"; case .main: "Main colour"; case .words: "Words' colour" } }
}

/// How far something is turned: kept from 0 to 1, straight in the middle.
enum Tilt {
    static let cover = 12.0, title = 8.0
    /// Close to the middle it stands straight.
    static func degrees(_ kept: Double?, most: Double) -> Double {
        let way = (kept ?? 0.5) - 0.5
        return abs(way) < 0.03 ? 0 : way * 2 * most
    }
}

/// The cover's print and tilt. A theme that has neither gets the plain view.
struct CoverDress: ViewModifier {
    let theme: Theme
    @ViewBuilder func body(content: Content) -> some View {
        if theme.coverInk == .natural, theme.coverTurn == 0 { content } else {
            printed(content).rotationEffect(.degrees(theme.coverTurn))
        }
    }
    @ViewBuilder private func printed(_ cover: Content) -> some View {
        switch theme.coverInk {
        case .natural: cover
        case .mono: cover.grayscale(1).contrast(1.1)
        case .main: cover.grayscale(1).contrast(1.15).colorMultiply(theme.switchOn)
        case .words: cover.grayscale(1).contrast(1.15).colorMultiply(theme.text)
        }
    }
}

/// A cover taller than its space fades into the page behind the title, and is
/// gone before the seek bar. Before the tilt, so the fade turns with it.
struct FadesBelow: ViewModifier {
    let space: CGFloat
    let cover: CGRect
    @ViewBuilder func body(content: Content) -> some View {
        if cover.maxY <= space + 1 || cover.height <= 0 { content } else {
            let from = max(0, (space - cover.minY) / cover.height - 0.25)
            let to = min(1, (space - cover.minY + 70) / cover.height)
            content.mask(LinearGradient(stops: [.init(color: .black, location: from), .init(color: .clear, location: max(from, to))],
                                        startPoint: .top, endPoint: .bottom))
        }
    }
}

/// The title at a slant, with room for its corners.
struct TitleSlant: ViewModifier {
    let theme: Theme
    @ViewBuilder func body(content: Content) -> some View {
        if theme.titleTurn == 0 { content } else {
            content.rotationEffect(.degrees(theme.titleTurn)).padding(.vertical, abs(theme.titleTurn) * 2)
        }
    }
}

/// Which side the song's title stands on.
enum TitleSide: String, CaseIterable, Identifiable {
    case left, middle, right
    var id: String { rawValue }
    var name: String { switch self { case .left: "Left"; case .middle: "Middle"; case .right: "Right" } }
    var symbol: String { switch self { case .left: "text.alignleft"; case .middle: "text.aligncenter"; case .right: "text.alignright" } }
    var stack: HorizontalAlignment { switch self { case .left: .leading; case .middle: .center; case .right: .trailing } }
    var frame: Alignment { switch self { case .left: .leading; case .middle: .center; case .right: .trailing } }
    var text: TextAlignment { switch self { case .left: .leading; case .middle: .center; case .right: .trailing } }
}

/// How your picture is printed: the photo itself stays as it was.
enum PictureLook: String, CaseIterable, Identifiable {
    case natural, cosy, soft, mono, print, twoColours
    var id: String { rawValue }
    var name: String {
        switch self {
        case .natural: "As it is"
        case .cosy: "Warm light"
        case .soft: "Blurred"
        case .mono: "Black and white"
        case .print: "Old print"
        case .twoColours: "Two colours"
        }
    }

    /// `dark` and `light` are the theme's own, for Two colours.
    func treat(_ image: CGImage, dark: UIColor, light: UIColor) -> CGImage {
        let start = CIImage(cgImage: image), size = Double(max(image.width, image.height))
        func colour(_ i: CIImage, _ s: Double, _ b: Double, _ c: Double) -> CIImage {
            i.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: s, kCIInputBrightnessKey: b, kCIInputContrastKey: c])
        }
        let done: CIImage
        switch self {
        case .natural: return image
        case .cosy:
            done = colour(start, 0.95, 0.02, 1.02).applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: 1.04, y: 0.04, z: 0), "inputGVector": CIVector(x: 0.05, y: 0.8, z: 0), "inputBVector": CIVector(x: 0.02, y: 0.06, z: 0.5)])
                .applyingFilter("CIVignette", parameters: [kCIInputIntensityKey: 1.6, kCIInputRadiusKey: 2])
        case .soft: done = start.clampedToExtent().applyingGaussianBlur(sigma: size / 70)
        case .mono: done = start.applyingFilter("CIPhotoEffectNoir")
        case .print: done = colour(start.applyingFilter("CISepiaTone", parameters: [kCIInputIntensityKey: 0.85]), 0.9, 0.02, 0.88)
        case .twoColours:
            done = colour(start, 0, 0, 1.15).applyingFilter("CIFalseColor", parameters: ["inputColor0": CIColor(color: dark), "inputColor1": CIColor(color: light)])
        }
        return Self.context.createCGImage(done.cropped(to: start.extent), from: start.extent) ?? image
    }
    private static let context = CIContext(options: [.cacheIntermediates: false])
}

/// A finished theme out of your own photo, in one tap. Every one sets the
/// same things, so changing your mind leaves nothing behind.
struct PhotoMood: Identifiable {
    let id, name: String
    let look: PictureLook
    var fade = OwnPicture.fades.lowerBound
    /// Ready colours by name; nil takes the photo's own.
    var palette: String?
    var bright = false
    var font = "default"
    var face = TitleFace.same
    var size = TitleSize.regular
    var caps = false, wraps = false, grain = false, noCover = false
    var play = PlayButtonStyle.white

    static let all = [
        PhotoMood(id: "plain", name: "As it is", look: .natural, fade: 0.6),
        PhotoMood(id: "night", name: "Cosy night", look: .cosy, fade: 0.75, palette: "Lamplight", font: "rounded", play: .bigRound),
        PhotoMood(id: "day", name: "Bright day", look: .natural, fade: 0.75, bright: true, font: "rounded"),
        PhotoMood(id: "soft", name: "Soft", look: .soft, fade: 0.55, font: "rounded"),
        PhotoMood(id: "print", name: "Old print", look: .print, fade: 0.65, palette: "Soul", face: .soul, size: .large, wraps: true, grain: true, play: .bigRound),
        PhotoMood(id: "poster", name: "Gig poster", look: .twoColours, fade: 0.55, face: .poster, size: .huge, caps: true, wraps: true, noCover: true),
    ]

    func paint(_ spec: inout ThemeSpec, photo: Palette?, day: Palette?) {
        let colours = palette.flatMap { name in Palette.all.first { $0.name == name } } ?? (bright ? day : photo)
        colours?.paint(&spec)
        spec.lightPlayer = colours?.dark == false
        spec.pictureLook = look.rawValue
        spec.pictureFade = fade; spec.pictureLit = true
        spec.font = font
        spec.titleFace = face.rawValue; spec.titleSize = size.rawValue
        spec.titleCaps = caps; spec.titleWraps = wraps; spec.grain = grain; spec.wear = nil
        spec.playButton = play.rawValue
        spec.titleTicker = false; spec.titleTags = false; spec.display = false
        // Out of the photo's way.
        spec.layout = PlayerLayout.classic.rawValue
        spec.noCover = noCover; spec.smallCover = !noCover
        spec.coverScale = nil; spec.coverX = nil; spec.coverY = nil
        spec.coverTurn = nil; spec.titleTurn = nil; spec.coverInk = nil
        spec.reflection = false; spec.artBlur = false; spec.artDrift = false; spec.tapToPlay = false
        spec.chrome = PlayerChrome.standard.rawValue
        spec.titleSpot = TitleSpot.belowCover.rawValue; spec.titleSide = TitleSide.left.rawValue
        if spec.seekBar == SeekBarStyle.arc.rawValue { spec.seekBar = SeekBarStyle.line.rawValue }
    }
}

extension Theme {
    /// Your picture, printed as the theme says.
    var ownPicture: UIImage? { picture.flatMap { OwnPicture.image($0, look: pictureLook, dark: background, light: switchOn) } }
}

/// What keeps words readable over your picture on Now Playing: an even veil,
/// or one that leaves the top of the photo as bright as it was taken.
struct PictureVeil: View {
    let look: Theme
    let base: Color
    var body: some View {
        let f = look.pictureFade
        if look.pictureLit {
            LinearGradient(stops: [.init(color: base.opacity(f * 0.5), location: 0), .init(color: base.opacity(f * 0.12), location: 0.13),
                                   .init(color: base.opacity(f * 0.15), location: 0.36), .init(color: base.opacity(f), location: 0.56),
                                   .init(color: base.opacity(min(1, f + 0.12)), location: 1)], startPoint: .top, endPoint: .bottom)
        } else { base.opacity(f) }
    }
}

/// A theme made of your photo, drawn small.
struct MoodPicture: View {
    let look: Theme
    @State private var image: UIImage?

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            look.background
            if let image { PictureFill(image: image, spot: look.pictureSpot).overlay(PictureVeil(look: look, base: look.background)) }
            VStack(alignment: .leading, spacing: 5) {
                if !look.noCover { RoundedRectangle(cornerRadius: 3).fill(look.tile).frame(width: 20, height: 20) }
                Text(look.titleCaps ? "SONG" : "Song").foregroundStyle(look.text).lineLimit(1).minimumScaleFactor(0.5).fontDesign(nil)
                    .font(look.titleFace.uiFont(12 * look.titleSize.scale).map { Font($0) } ?? .system(size: 12, weight: .bold, design: look.fontDesign))
                Capsule().fill(look.switchOn).frame(width: 34, height: 3)
                Circle().fill(look.playButton == .bigRound ? look.switchOn : look.text).frame(width: 14, height: 14).frame(maxWidth: .infinity)
            }
            .padding(8)
        }
        .task(id: "\(look.picture ?? "") \(look.pictureLook.rawValue) \(look.background.hex) \(look.switchOn.hex)") {
            guard let id = look.picture else { return }
            let style = look.pictureLook, dark = look.background, light = look.switchOn
            image = await Task.detached(priority: .userInitiated) { OwnPicture.small(id, look: style, dark: dark, light: light) }.value
        }
    }
}

/// Chips of equal width, as many to a row as fit: nothing hides past an edge.
struct WrapRow: Layout {
    var least: CGFloat = 62
    var gap: CGFloat = 6
    var line: CGFloat = 10

    private func columns(_ width: CGFloat) -> Int { max(1, Int((width + gap) / (least + gap))) }

    private func rows(_ width: CGFloat, _ views: Subviews) -> (cell: CGFloat, heights: [CGFloat]) {
        let count = columns(width), cell = (width - gap * CGFloat(count - 1)) / CGFloat(count)
        let heights = stride(from: 0, to: views.count, by: count).map { first in
            views[first..<min(first + count, views.count)].map { $0.sizeThatFits(ProposedViewSize(width: cell, height: nil)).height }.max() ?? 0
        }
        return (cell, heights)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? 343
        let heights = rows(width, subviews).heights
        return CGSize(width: width, height: heights.reduce(0, +) + line * CGFloat(max(0, heights.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let count = columns(bounds.width), (cell, heights) = rows(bounds.width, subviews)
        var y = bounds.minY
        for (row, height) in heights.enumerated() {
            for i in (row * count)..<min((row + 1) * count, subviews.count) {
                subviews[i].place(at: CGPoint(x: bounds.minX + CGFloat(i - row * count) * (cell + gap) + cell / 2, y: y), anchor: .top, proposal: ProposedViewSize(width: cell, height: nil))
            }
            y += height + line
        }
    }
}
