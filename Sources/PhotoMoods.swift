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
        // A long title leaves a low space; a cover that was small already keeps its size there.
        let whole = scale > 1 ? min(room.width, 560) : min(room.width, max(room.height, room.width * 0.72), 560)
        let side = scale > 1 ? max(0, whole) * scale : min(max(0, whole) * scale, max(0, room.height))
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
    /// The words' colour for the dark of it and the main one for the light, as from two drums of ink.
    case duo
    /// In the page's own colours, as if printed on it.
    case page
    var id: String { rawValue }
    var name: String { switch self { case .natural: "As it is"; case .mono: "Black and white"; case .main: "Main color"; case .words: "Words' color"; case .duo: "Two inks"; case .page: "Printed on the page" } }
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
        if theme.coverInk == .natural, theme.coverTurn == 0 {
            // A black cover keeps its edge in a dark room.
            content.overlay { if theme.litRoom { RoundedRectangle(cornerRadius: theme.coverRadius, style: .continuous).strokeBorder(.white.opacity(0.12), lineWidth: 0.7).allowsHitTesting(false) } }
        } else {
            printed(content).rotationEffect(.degrees(theme.coverTurn))
        }
    }
    /// The dark parts lifted to one ink, the light ones held down to another.
    private func inks(_ cover: Content, light: Color, dark: Color) -> some View {
        cover.grayscale(1).contrast(1.3).colorMultiply(light)
            .overlay { dark.blendMode(.screen) }
            .compositingGroup()
            .clipShape(RoundedRectangle(cornerRadius: theme.coverRadius, style: .continuous))
    }

    @ViewBuilder private func printed(_ cover: Content) -> some View {
        switch theme.coverInk {
        case .natural: cover
        case .mono: cover.grayscale(1).contrast(1.1)
        case .main: cover.grayscale(1).contrast(1.15).colorMultiply(theme.switchOn)
        case .words: cover.grayscale(1).contrast(1.15).colorMultiply(theme.text)
        case .duo: inks(cover, light: theme.switchOn, dark: theme.text)
        case .page: inks(cover, light: theme.scheme == .dark ? theme.text : theme.background, dark: theme.scheme == .dark ? theme.background : theme.text)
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

/// Words with stickers behind them: a soft edge in the page's own dark or
/// light, so a white title can be read on a yellow sun.
struct ReadableOverStickers: ViewModifier {
    let theme: Theme
    let ink: Color
    /// Where the words stand, in shares of the screen's height.
    let from, to: CGFloat

    /// Only with something really behind them: on bare paper the edge was a smudge.
    static func needed(_ layers: [ThemeLayer], from: CGFloat, to: CGFloat, in screen: CGSize) -> Bool {
        layers.contains { layer in
            guard layer.front != true, layer.kind != .glow, layer.kind != .frame, !ThemeLayer.sung.contains(layer.kind) else { return false }
            let box = layer.frame(in: screen)
            return box.minY < to * screen.height && box.maxY > from * screen.height
        }
    }

    @ViewBuilder func body(content: Content) -> some View {
        if Self.needed(theme.layers, from: from, to: to, in: PhoneShape.size) {
            let edge = ink.ink(preferring: .black)
            content.shadow(color: edge.opacity(0.55), radius: 1.5).shadow(color: edge.opacity(0.55), radius: 5)
        } else { content }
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
        case .twoColours: "Two colors"
        }
    }

    /// The light and the blur are the room's: whoever is in it stays as they are.
    var sparesSubject: Bool { self == .cosy || self == .soft }

    /// `dark` and `light` are the theme's own, for Two colours; `alone` is
    /// whoever is in the picture, without the rest of it.
    func treat(_ image: CGImage, dark: UIColor, light: UIColor, alone: CGImage? = nil) -> CGImage {
        let start = CIImage(cgImage: image), size = Double(max(image.width, image.height))
        func colour(_ i: CIImage, _ s: Double, _ b: Double, _ c: Double) -> CIImage {
            i.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: s, kCIInputBrightnessKey: b, kCIInputContrastKey: c])
        }
        var done: CIImage
        switch self {
        case .natural: return image
        case .cosy:
            // The room with the light off: darker, and blue stays blue. The lamp lights it again.
            // Scaled down, nothing taken off: taking off left brown walls with red only.
            done = colour(start, 0.85, 0, 1).applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: 0.7, y: 0.02, z: 0), "inputGVector": CIVector(x: 0.03, y: 0.64, z: 0), "inputBVector": CIVector(x: 0, y: 0.03, z: 0.66)])
                .applyingFilter("CIVignette", parameters: [kCIInputIntensityKey: 0.7, kCIInputRadiusKey: 2])
            // A lamp, a candle or fairy lights in the photo stay lit. A white wall or a window by day isn't one.
            let bright = colour(start, 0, 0, 1).applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: 5, y: 0, z: 0), "inputGVector": CIVector(x: 0, y: 5, z: 0), "inputBVector": CIVector(x: 0, y: 0, z: 5),
                "inputBiasVector": CIVector(x: -2.9, y: -2.9, z: -2.9, w: 0)]).applyingFilter("CIColorClamp")
            if Self.share(of: bright, in: start.extent) < 0.12 {
                let lit = start.applyingFilter("CIColorMatrix", parameters: [
                    "inputRVector": CIVector(x: 1.05, y: 0, z: 0), "inputGVector": CIVector(x: 0, y: 0.95, z: 0), "inputBVector": CIVector(x: 0, y: 0, z: 0.78)])
                done = lit.applyingFilter("CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: done, kCIInputMaskImageKey: bright])
            }
        case .soft: done = start.clampedToExtent().applyingGaussianBlur(sigma: size / 70)
        case .mono: done = start.applyingFilter("CIPhotoEffectNoir")
        case .print: done = colour(start.applyingFilter("CISepiaTone", parameters: [kCIInputIntensityKey: 0.85]), 0.9, 0.02, 0.88)
        case .twoColours:
            done = colour(start, 0, 0, 1.15).applyingFilter("CIFalseColor", parameters: ["inputColor0": CIColor(color: dark), "inputColor1": CIColor(color: light)])
        }
        if sparesSubject, let alone {
            let whole = CIImage(cgImage: alone), extent = whole.extent
            let there = whole.transformed(by: CGAffineTransform(scaleX: start.extent.width / extent.width, y: start.extent.height / extent.height))
            // A touch of the lamp on them too, or they'd look pasted in.
            let lit = self == .cosy ? there.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: 1.03, y: 0, z: 0), "inputGVector": CIVector(x: 0, y: 0.97, z: 0), "inputBVector": CIVector(x: 0, y: 0, z: 0.88)]) : there
            done = lit.composited(over: done)
        }
        return Self.context.createCGImage(done.cropped(to: start.extent), from: start.extent) ?? image
    }
    private static let context = CIContext(options: [.cacheIntermediates: false])

    /// How much of a black and white picture is white, from 0 to 1.
    private static func share(of mask: CIImage, in area: CGRect) -> Double {
        let mean = mask.applyingFilter("CIAreaAverage", parameters: [kCIInputExtentKey: CIVector(cgRect: area)])
        var pixel = [UInt8](repeating: 255, count: 4)
        context.render(mean, toBitmap: &pixel, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8, colorSpace: nil)
        return Double(pixel[0]) / 255
    }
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
    var caps = false, wraps = true, grain = false, noCover = true
    var play = PlayButtonStyle.white
    var side = TitleSide.left
    var seek = SeekBarStyle.line
    var layers: [ThemeLayer] = []
    var form = PhotoForm.full

    static let all = [
        PhotoMood(id: "plain", name: "As it is", look: .natural, fade: 0.6),
        PhotoMood(id: "night", name: "Cozy night", look: .cosy, fade: 0.75, palette: "Lamplight", font: "rounded", face: .hand, size: .large, play: .bigRound, layers: PhotoExtra.glow.layers),
        PhotoMood(id: "day", name: "Bright day", look: .natural, fade: 0.75, bright: true, font: "rounded"),
        PhotoMood(id: "soft", name: "Soft", look: .soft, fade: 0.55, font: "rounded"),
        PhotoMood(id: "print", name: "Old print", look: .print, fade: 0.65, palette: "Soul", face: .soul, size: .large, wraps: true, grain: true, play: .bigRound),
        PhotoMood(id: "poster", name: "Gig poster", look: .twoColours, fade: 0.55, face: .poster, size: .huge, caps: true, wraps: true),
        PhotoMood(id: "neon", name: "Neon sign", look: .mono, fade: 0.7, palette: "Neon", face: .script, size: .large, wraps: true,
                  play: .bigRound, side: .middle, seek: .dots, layers: [
                    // Light from the sign round it, nothing across the face.
                    ThemeLayer(shape: "glow", x: 0.05, y: 0.12, size: 1.5, strength: 0.7), ThemeLayer(shape: "glow", x: 1, y: 0.36, size: 1.4, colour: "#3CE7FF", strength: 0.5),
                    ThemeLayer(shape: "frame", size: 0.24, front: true)]),
        PhotoMood(id: "diary", name: "Diary", look: .natural, fade: 0.8, palette: "Paper", bright: true, face: .hand, size: .large, wraps: true, grain: true,
                  play: .bare, form: .taped),
        PhotoMood(id: "loud", name: "Big words", look: .mono, fade: 0.6, face: .poster, caps: true, play: .bigRound, layers: [
                    ThemeLayer(shape: "title", x: 0.5, y: 0.43, size: 0.94, colour: "accent", front: true, tall: 0.36)]),
    ]

    /// Every layer a mood brings: gone again with it. Yours stay.
    static let dressing = all.flatMap(\.layers) + mixLayers.flatMap { $0 }
    /// Where a face stands: `PictureSpot(keeping:)` puts it there. No shape of
    /// a mix goes over it.
    static let face = CGRect(x: 0.24, y: 0.14, width: 0.52, height: 0.24)
    static let mixLayers: [[ThemeLayer]] = [
        [], PhotoExtra.glow.layers,
        [ThemeLayer(shape: "half", x: 0.5, y: 0.6, size: 1.5, turn: 0, strength: 0.28, tall: 0.5)],
        // Beside the face, clear of the buttons in the corners.
        [ThemeLayer(shape: "ring", x: 1.0, y: 0.3, size: 0.42, strength: 0.7), ThemeLayer(shape: "ring", x: 1.0, y: 0.3, size: 0.26, colour: "text", strength: 0.4)],
        [ThemeLayer(shape: "circle", x: 0, y: 0.34, size: 0.3, strength: 0.6)],
        [ThemeLayer(shape: "frame", size: 0.3, front: true)],
        [ThemeLayer(shape: "dots", x: 0.02, y: 0.34, size: 0.36, colour: "text", strength: 0.3)],
    ]

    typealias Print = (look: PictureLook, palette: String?, bright: Bool, fade: Double)
    /// Prints that belong together, so a mix of a cosy mood is a cosy one and
    /// still not the same picture again.
    static func prints(like feel: String?) -> [Print] {
        switch feel {
        case "night", "print", "soft":
            // Whoever is in it keeps their own colours in all of these.
            [(.cosy, "Lamplight", false, 0.75), (.natural, nil, false, 0.7), (.soft, "Coffee", false, 0.6), (.cosy, "Soul", false, 0.7), (.soft, "Lamplight", false, 0.6)]
        case "day", "diary":
            [(.natural, nil, true, 0.75), (.natural, "Paper", true, 0.8), (.natural, "Bold print", true, 0.8)]
        case "poster":
            [(.mono, "Neon", false, 0.7), (.twoColours, nil, false, 0.55), (.natural, "Rose Pine", false, 0.7), (.twoColours, "Neon", false, 0.55), (.natural, nil, false, 0.7)]
        case "neon", "loud":
            // Black and white like the mood, or as they are: never in a colour nobody asked for.
            [(.mono, "Neon", false, 0.7), (.natural, "Rose Pine", false, 0.7), (.mono, nil, false, 0.65), (.natural, nil, false, 0.7)]
        default:
            [(.natural, nil, false, 0.7), (.cosy, "Lamplight", false, 0.75), (.natural, "Paper", true, 0.8), (.soft, "Coffee", false, 0.6), (.natural, "Neon", false, 0.7),
             (.cosy, "Soul", false, 0.7), (.natural, nil, true, 0.75), (.soft, "Rose Pine", false, 0.6), (.natural, "Bold print", true, 0.8), (.cosy, "Coffee", false, 0.7), (.natural, "Rose Pine", false, 0.7)]
        }
    }

    static let faces: [(TitleFace, TitleSize, Bool)] = [(.fashion, .huge, false), (.hand, .large, false), (.poster, .huge, true), (.soul, .large, false), (.wide, .large, true),
                                                        (.typewriter, .large, false), (.script, .large, false), (.engraved, .large, true), (.slab, .large, false), (.marker, .large, false), (.modern, .huge, false), (.chalk, .large, false), (.same, .huge, false)]

    /// Another way to dress the photo, never the same twice in a row. Each part
    /// goes round a list of its own, all of different lengths, and every
    /// print only ever meets colours that suit it.
    static func mix(_ n: Int, like feel: PhotoMood? = nil) -> PhotoMood {
        let seeks: [SeekBarStyle] = [.line, .dots, .wave, .blocks, .mirror], plays: [PlayButtonStyle] = [.bigRound, .white, .square, .bare, .outline, .record, .words]
        let n = abs(n), all = prints(like: feel?.id), print = all[n % all.count], face = faces[(n * 5 + 2) % faces.count]
        // Another place for the photo each time, not only other letters.
        let form: PhotoForm = [.circle, .taped, .full, .cut, .half][n % 5]
        return PhotoMood(id: "mix-\(n)", name: "Mix \(n)", look: print.look, fade: print.fade, palette: print.palette, bright: print.bright, face: face.0, size: .large, caps: face.2,
                         wraps: true, grain: print.look == .print, noCover: form != .full || n % 4 != 3, play: plays[n % plays.count], side: n % 3 == 1 ? .middle : .left,
                         seek: seeks[n % seeks.count], layers: form == .full ? mixLayers[(n * 3 + 1) % mixLayers.count] : [], form: form)
    }

    func paint(_ spec: inout ThemeSpec, photo: Palette?, day: Palette?) {
        let colours = palette.flatMap { name in Palette.all.first { $0.name == name } } ?? (bright ? day : photo)
        colours?.paint(&spec)
        spec.lightPlayer = colours?.dark == false
        spec.pictureLook = look.rawValue
        spec.homeArt = true
        spec.pictureFade = fade; spec.pictureLit = true; spec.pictureForm = form == .full ? nil : form.rawValue
        spec.font = font
        spec.titleFace = face.rawValue; spec.titleSize = size.rawValue
        spec.titleCaps = caps; spec.titleWraps = wraps; spec.grain = grain; spec.wear = nil
        spec.playButton = play.rawValue
        spec.titleTicker = false; spec.titleLaps = false; spec.titleTags = false; spec.display = false; spec.waveScroll = false; spec.waveBubbles = false
        let own = (spec.layers ?? []).filter { mine in !Self.dressing.contains { $0.like(mine) } }
        // Its own go under yours.
        let all = Array((layers + own).prefix(ThemeLayer.most))
        spec.layers = all.isEmpty ? nil : all
        spec.noTitle = all.contains { $0.kind == .title } ? true : nil
        // Out of the photo's way.
        spec.layout = PlayerLayout.classic.rawValue
        spec.noCover = noCover; spec.smallCover = !noCover
        spec.coverScale = nil; spec.coverX = nil; spec.coverY = nil
        spec.coverTurn = nil; spec.titleTurn = nil; spec.coverInk = nil
        spec.reflection = false; spec.artBlur = false; spec.calmPlayer = false; spec.artDrift = false; spec.tapToPlay = false
        spec.chrome = PlayerChrome.standard.rawValue
        spec.titleSpot = TitleSpot.belowCover.rawValue; spec.titleSide = side.rawValue
        spec.seekBar = seek.rawValue
    }
}

/// A little something on the photo, on and off with one tap.
enum PhotoExtra: String, CaseIterable, Identifiable {
    case glow, moon, paws, hearts
    var id: String { rawValue }
    var name: String { switch self { case .glow: "Lamp"; case .moon: "Moon"; case .paws: "Paws"; case .hearts: "Hearts" } }
    var symbol: String { switch self { case .glow: "lamp.table.fill"; case .moon: "moon.stars.fill"; case .paws: "pawprint.fill"; case .hearts: "heart.fill" } }
    /// Near the edges, clear of a face in the middle and of the title.
    var layers: [ThemeLayer] {
        switch self {
        case .glow: [ThemeLayer(shape: "glow", x: 0.85, y: 0.14, size: 1.5, colour: "#FFD9A0", strength: 0.9)]
        case .moon: [ThemeLayer(shape: "moon", x: 0.84, y: 0.16, size: 0.15, colour: "#FFE9B0"), ThemeLayer(shape: "star", x: 0.13, y: 0.14, size: 0.06, turn: 10, colour: "#FFE9B0"),
                     ThemeLayer(shape: "star", x: 0.24, y: 0.2, size: 0.05, turn: -8, colour: "#FFE9B0", strength: 0.8), ThemeLayer(shape: "star", x: 0.66, y: 0.12, size: 0.05, colour: "#FFE9B0", strength: 0.8)]
        case .paws: [ThemeLayer(shape: "paw", x: 0.1, y: 0.35, size: 0.11, turn: 24, colour: "text", strength: 0.85), ThemeLayer(shape: "paw", x: 0.2, y: 0.28, size: 0.11, turn: 12, colour: "text", strength: 0.85),
                     ThemeLayer(shape: "paw", x: 0.1, y: 0.2, size: 0.11, turn: 20, colour: "text", strength: 0.85)]
        case .hearts: [ThemeLayer(shape: "heart", x: 0.87, y: 0.34, size: 0.13, turn: 14, colour: "#FF7A9A"), ThemeLayer(shape: "heart", x: 0.78, y: 0.28, size: 0.07, turn: -10, colour: "#FF7A9A", strength: 0.9),
                       ThemeLayer(shape: "heart", x: 0.91, y: 0.25, size: 0.05, turn: 6, colour: "#FF7A9A", strength: 0.8)]
        }
    }

    func isOn(_ spec: ThemeSpec) -> Bool { layers.allSatisfy { one in spec.layers?.contains { $0.like(one) } == true } }
    func fits(_ spec: ThemeSpec) -> Bool { (spec.layers?.count ?? 0) + layers.count <= ThemeLayer.most }
    func put(_ on: Bool, _ spec: inout ThemeSpec) {
        var all = (spec.layers ?? []).filter { mine in !layers.contains { $0.like(mine) } }
        if on, all.count + layers.count <= ThemeLayer.most { all += layers }
        spec.layers = all.isEmpty ? nil : all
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
    /// How far down the light falls: where `PictureSpot(keeping:)` puts a face.
    var lit: CGFloat = 0.26
    var body: some View {
        let f = look.pictureFade
        if look.pictureLit {
            // Enough at the very top for the clock and buttons on a white sky.
            LinearGradient(stops: [.init(color: base.opacity(f * 0.6), location: 0), .init(color: base.opacity(f * 0.45), location: 0.1), .init(color: base.opacity(f * 0.06), location: 0.17),
                                   .init(color: base.opacity(f * 0.1), location: 0.32), .init(color: base.opacity(f), location: 0.5),
                                   .init(color: base.opacity(min(1, f + 0.12)), location: 1)], startPoint: .top, endPoint: .bottom)
                // Darker is for the room round whoever is in the photo, not for them.
                .overlay {
                    GeometryReader { geo in
                        RadialGradient(stops: [.init(color: .clear, location: 0), .init(color: .clear, location: 0.42), .init(color: base.opacity(f * 0.7), location: 1)],
                                       center: UnitPoint(x: 0.5, y: lit), startRadius: 0, endRadius: geo.size.width * 0.8)
                    }
                }
        } else { base.opacity(f) }
    }
}

/// The upper part of your picture as it lies on the phone, for a small tile: a
/// tile is shorter than a phone, and filling it cut the eyes off.
struct PicturePeek: View {
    let image: UIImage
    var spot = PictureSpot()
    var body: some View {
        Color.clear.overlay(alignment: .top) {
            GeometryReader { geo in
                let phone = PhoneShape.size
                PictureFill(image: image, spot: spot).frame(width: geo.size.width, height: max(geo.size.height, geo.size.width * phone.height / phone.width))
            }
        }
        .clipped().accessibilityHidden(true)
    }
}

/// A theme made of your photo, drawn small.
struct MoodPicture: View {
    let look: Theme
    @State private var image: UIImage?

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            look.background
            if look.picture != nil, image == nil { ProgressView().tint(look.text).frame(maxWidth: .infinity, maxHeight: .infinity) }
            if let image { PhotoPeek(look: look, image: image, base: look.background) }
            LayerArt(look: look, place: .behindPlayer)
            VStack(alignment: .leading, spacing: 5) {
                if !look.noCover { RoundedRectangle(cornerRadius: 3).fill(look.tile).frame(width: 20, height: 20) }
                Text(look.noTitle ? " " : look.titleCaps ? "SONG" : "Song").foregroundStyle(look.text).lineLimit(1).minimumScaleFactor(0.5).fontDesign(nil)
                    .font(look.titleFace.uiFont(12 * look.titleSize.scale).map { Font($0) } ?? .system(size: 12, weight: .bold, design: look.fontDesign))
                Capsule().fill(look.switchOn).frame(width: 34, height: 3)
                Group {
                    switch look.playButton {
                    case .square: RoundedRectangle(cornerRadius: 3).fill(look.switchOn)
                    case .outline: Circle().strokeBorder(look.text, lineWidth: 1.5)
                    case .record: RecordFace(label: look.switchOn)
                    case .mark: MarkFace(colour: look.switchOn)
                    case .words: Text("PLAY").font(.system(size: 8, weight: .black)).foregroundStyle(look.switchOn).fixedSize()
                    case .bare: Image(systemName: "play.fill").font(.system(size: 12)).foregroundStyle(look.text)
                    default: Circle().fill(look.playButton == .bigRound ? look.switchOn : look.text)
                    }
                }
                .frame(width: 14, height: 14).frame(maxWidth: .infinity)
            }
            .padding(8)
            // Without its border: that looks like the one picked.
            LayerArt(look: look.with { $0.layers.removeAll { $0.kind == .frame } }, place: .overPlayer)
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
