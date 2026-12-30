import SwiftUI

/// Something laid on a theme by hand: a shape, a frame or a few words, with a
/// place, a size, a turn and a colour. The app draws all of them itself, so a
/// shared theme still only picks among what's here.
struct ThemeLayer: Codable, Equatable {
    var shape: String
    /// The middle, from 0 to 1 across and down the screen.
    var x = 0.5
    var y = 0.35
    /// Its width, as a share of the screen's width.
    var size = 0.5
    /// Degrees, to the right.
    var turn = 0.0
    /// A colour of the theme ("accent", "text", "background" or "tile"), so
    /// it changes with the theme, or "#RRGGBB".
    var colour = ColourPart.accent.rawValue
    var strength = 1.0
    /// Over the cover and the buttons, not behind them.
    var front: Bool?
    /// On every page, not only Now Playing.
    var pages: Bool?
    /// What `words` says.
    var words: String?
    /// A cut-out's picture, kept on this phone only.
    var photo: String?
    /// How high it is for its width; nil is the shape's own.
    var tall: Double?
    /// The letters of `words`; nil is the titles'.
    var face: String?
    /// A white edge, like a sticker's.
    var edge: Bool?
    /// Mixes with what's under it, like ink on paper.
    var ink: Bool?
    /// A cut-out printed in one colour, its own.
    var mono: Bool?
    /// A title's lettering: how it bends, only its outline, standing off the page,
    /// and the room between letters and lines.
    var bend: String?
    var outline, stack: Bool?
    var spread, lead: Double?
    /// The colour of a 3D letter's side, nil for a darker one of its own, and whether it falls to the left.
    var side: String?
    var leftward: Bool?

    /// The same thing, wherever it was put.
    func like(_ other: ThemeLayer) -> Bool {
        var moved = other
        moved.x = x; moved.y = y
        // A lamp turned up or down is the same lamp.
        if kind == .glow { moved.strength = strength }
        return moved == self
    }

    static let most = 12
    static let sizes = 0.05...1.6
    static let strengths = 0.1...1.0
    static let turns = -180.0...180.0
    static let longest = 24
    /// How high a new cut-out may be, for the screen's width: over the cover, not over the title.
    static let clearOfTitle = 0.6
    static let heights = 0.05...3.0
    /// Shapes that can be stretched into bars and slabs.
    static let stretched: Set<LayerShape> = [.circle, .square, .triangle, .stripe, .half, .glow, .title, .artist]
    /// Say something, in letters of their own.
    static let written: Set<LayerShape> = [.words, .title, .artist]
    /// Say what's playing, so only Now Playing has them.
    static let sung: Set<LayerShape> = [.title, .artist]
    static let colours = [ColourPart.accent, .text, .tile, .background].map(\.rawValue)

    var kind: LayerShape { LayerShape(rawValue: shape) ?? .circle }
    var tallness: CGFloat { tall.map { CGFloat($0) } ?? kind.tall }

    /// Every number within what the editor's sliders allow.
    func tidy() -> ThemeLayer {
        var t = self
        func hold(_ v: Double, _ r: ClosedRange<Double>) -> Double { min(max(v, r.lowerBound), r.upperBound) }
        t.x = hold(x, 0...1); t.y = hold(y, 0...1)
        t.size = hold(size, Self.sizes); t.turn = hold(turn, Self.turns); t.strength = hold(strength, Self.strengths)
        if Self.sung.contains(kind) { t.pages = nil; t.spread = spread.map { hold($0, Self.spreads) }; t.lead = lead.map { hold($0, Self.leads) } }
        else { t.bend = nil; t.outline = nil; t.stack = nil; t.spread = nil; t.lead = nil; t.side = nil; t.leftward = nil }
        // Words and borders have one shape only; a cut-out keeps its photo's.
        t.tall = kind == .cutout ? hold(tall ?? 1, 0.1...6) : Self.stretched.contains(kind) ? tall.map { hold($0, Self.heights) } : nil
        return t
    }

    /// The room it takes on a screen, before it's turned.
    func frame(in screen: CGSize) -> CGRect {
        if kind == .frame { return CGRect(origin: .zero, size: screen) }
        let wide = CGFloat(size) * screen.width, high = wide * tallness
        return CGRect(x: CGFloat(x) * screen.width - wide / 2, y: CGFloat(y) * screen.height - high / 2, width: wide, height: high)
    }

    /// A new one where it can be seen: stickers and words on top, beside the
    /// title and not over it; the rest big enough to show round the cover.
    static func fresh(_ shape: LayerShape) -> ThemeLayer {
        switch shape {
        case .star, .heart, .bolt, .moon, .cloud, .flower, .paw: ThemeLayer(shape: shape.rawValue, x: 0.82, y: 0.16, size: 0.24, turn: 12, front: true)
        case .words: ThemeLayer(shape: shape.rawValue, x: 0.5, y: 0.17, size: 0.6, turn: -8, front: true, words: "Loud")
        case .title: ThemeLayer(shape: shape.rawValue, x: 0.5, y: 0.31, size: 0.88, colour: ColourPart.text.rawValue, front: true)
        case .artist: ThemeLayer(shape: shape.rawValue, x: 0.5, y: 0.15, size: 0.6, front: true)
        case .glow: PhotoExtra.glow.layers[0]
        case .frame: ThemeLayer(shape: shape.rawValue, size: 0.35, front: true)
        case .cutout: ThemeLayer(shape: shape.rawValue, x: 0.5, y: 0.31, size: 0.7, front: true)
        default: ThemeLayer(shape: shape.rawValue, x: 0.5, y: 0.34, size: 1.05, strength: 0.7)
        }
    }

    /// Whether all of it, turned, is on the screen.
    func fits(in screen: CGSize) -> Bool { CGRect(origin: .zero, size: screen).insetBy(dx: -4, dy: -4).contains(turned(in: screen)) }

    private func turned(in screen: CGSize) -> CGRect {
        let box = frame(in: screen), angle: Double = turn * Double.pi / 180
        let c = CGFloat(abs(cos(angle))), s = CGFloat(abs(sin(angle)))
        let wide: CGFloat = box.width * c + box.height * s, high: CGFloat = box.width * s + box.height * c
        return CGRect(x: box.midX - wide / 2, y: box.midY - high / 2, width: wide, height: high)
    }

    /// The box drawn round it: only what's on the screen of a big one.
    func outline(in screen: CGSize) -> CGRect {
        if fits(in: screen) { return frame(in: screen) }
        let seen = turned(in: screen).intersection(CGRect(origin: .zero, size: screen).insetBy(dx: 3, dy: 3))
        return seen.isNull ? frame(in: screen) : seen
    }

    /// The one a finger touches: the uppermost, small ones a little easier.
    static func at(_ point: CGPoint, in layers: [ThemeLayer], screen: CGSize) -> Int? {
        layers.indices.reversed().first { i in
            let layer = layers[i], box = layer.frame(in: screen)
            guard layer.kind != .frame else { return false }
            // Turned back, so the box is straight again.
            let turn = CGAffineTransform(rotationAngle: -CGFloat(layer.turn) * .pi / 180)
            let away = CGPoint(x: point.x - box.midX, y: point.y - box.midY).applying(turn)
            return abs(away.x) <= max(box.width / 2, 14) && abs(away.y) <= max(box.height / 2, 14)
        }
    }
}

enum LayerShape: String, CaseIterable, Identifiable {
    case circle, ring, square, triangle, star, heart, bolt, rays, stripe, stripes, dots, frame, words, moon, cloud, flower, paw, half, glow
    /// The song's own name and artist, as big as a poster's, in one block.
    case title, artist
    /// Somebody or something out of a photo of yours. Not among the shapes
    /// to pick from, and never in a shared theme: photos stay on the phone.
    case cutout
    static let allCases: [LayerShape] = [.title, .artist, .words, .circle, .ring, .square, .triangle, .star, .heart, .bolt, .rays, .moon, .cloud, .flower, .paw, .half, .glow, .stripe, .stripes, .dots, .frame]

    var id: String { rawValue }
    var name: String {
        switch self {
        case .circle: "Circle"
        case .ring: "Ring"
        case .square: "Block"
        case .triangle: "Triangle"
        case .star: "Star"
        case .heart: "Heart"
        case .bolt: "Bolt"
        case .rays: "Sun rays"
        case .stripe: "Stripe"
        case .stripes: "Stripes"
        case .dots: "Print dots"
        case .frame: "Border"
        case .words: "Words"
        case .cutout: "Cut-out"
        case .moon: "Moon"
        case .cloud: "Cloud"
        case .flower: "Flower"
        case .paw: "Paw"
        case .half: "Half circle"
        case .glow: "Glow"
        case .title: "Song title"
        case .artist: "Artist"
        }
    }
    /// How high it is for its width.
    var tall: CGFloat {
        switch self {
        case .stripe: 0.16
        case .stripes: 0.5
        case .words: 0.34
        case .bolt: 1.4
        case .half: 0.5
        case .cloud: 0.62
        case .title: 0.72
        case .artist: 0.2
        default: 1
        }
    }

    /// The shape in `box`; `frame` and `words` are drawn another way.
    func path(in box: CGRect) -> Path {
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: box.minX + x * box.width, y: box.minY + y * box.height) }
        func lines(_ points: [(CGFloat, CGFloat)]) -> Path {
            var p = Path()
            p.addLines(points.map { at($0.0, $0.1) })
            p.closeSubpath()
            return p
        }
        /// A point on a circle round the middle, `far` of the way out.
        func round(_ turn: Double, _ far: CGFloat) -> (CGFloat, CGFloat) {
            (0.5 + 0.5 * far * CGFloat(sin(turn)), 0.5 - 0.5 * far * CGFloat(cos(turn)))
        }
        switch self {
        case .circle, .glow: return Path(ellipseIn: box)
        case .ring:
            let line = box.width * 0.12
            return Path(ellipseIn: box.insetBy(dx: line / 2, dy: line / 2)).strokedPath(StrokeStyle(lineWidth: line))
        case .square, .stripe: return Path(box)
        case .triangle: return lines([(0.5, 0.05), (1, 0.95), (0, 0.95)])
        case .star:
            return lines((0..<10).map { i in round(Double(i) * .pi / 5, i % 2 == 0 ? 1 : 0.42) })
        case .heart:
            var p = Path()
            p.move(to: at(0.5, 0.95))
            p.addCurve(to: at(0, 0.34), control1: at(0.36, 0.8), control2: at(0, 0.62))
            p.addCurve(to: at(0.5, 0.24), control1: at(0, 0), control2: at(0.4, 0))
            p.addCurve(to: at(1, 0.34), control1: at(0.6, 0), control2: at(1, 0))
            p.addCurve(to: at(0.5, 0.95), control1: at(1, 0.62), control2: at(0.64, 0.8))
            p.closeSubpath()
            return p
        case .bolt: return lines([(0.62, 0), (0.08, 0.56), (0.44, 0.56), (0.32, 1), (0.92, 0.4), (0.54, 0.4)])
        case .rays:
            var p = Path()
            for i in 0..<16 {
                let from = Double(i) * .pi / 8
                p.addPath(lines([(0.5, 0.5), round(from - 0.098, 1), round(from + 0.098, 1)]))
            }
            return p
        case .stripes:
            var p = Path()
            for i in 0..<4 { p.addRect(CGRect(x: box.minX, y: box.minY + CGFloat(i) * box.height * 0.28, width: box.width, height: box.height * 0.16)) }
            return p
        case .dots:
            // Bigger towards the foot, as a printed shadow is.
            var p = Path()
            let many = 12, step = box.width / CGFloat(many)
            for row in 0..<many {
                let wide = step * (0.16 + 0.74 * CGFloat(row) / CGFloat(many - 1))
                for column in 0..<many {
                    let shift: CGFloat = row % 2 == 0 ? 0.25 : 0.75
                    let x = box.minX + (CGFloat(column) + shift) * step, y = box.minY + (CGFloat(row) + 0.5) * step
                    p.addEllipse(in: CGRect(x: x - wide / 2, y: y - wide / 2, width: wide, height: wide))
                }
            }
            return p
        case .moon: return Path(ellipseIn: box).subtracting(Path(ellipseIn: box.offsetBy(dx: box.width * 0.34, dy: -box.height * 0.12)))
        case .cloud:
            var p = Path()
            for (x, y, wide, high) in [(0.0, 0.42, 0.42, 0.58), (0.2, 0.0, 0.46, 0.9), (0.5, 0.2, 0.36, 0.75), (0.62, 0.46, 0.38, 0.54)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
                p.addEllipse(in: CGRect(origin: at(x, y), size: CGSize(width: wide * box.width, height: high * box.height)))
            }
            p.addRect(CGRect(origin: at(0.2, 0.6), size: CGSize(width: 0.62 * box.width, height: 0.4 * box.height)))
            return p
        case .flower:
            var p = Path()
            for i in 0..<6 {
                let petal = round(Double(i) * .pi / 3, 0.62), wide = box.width * 0.38
                p.addEllipse(in: CGRect(x: at(petal.0, 0).x - wide / 2, y: at(0, petal.1).y - wide / 2, width: wide, height: wide))
            }
            // Its middle is open, so it reads as a flower.
            return p.union(Path(ellipseIn: box.insetBy(dx: box.width * 0.26, dy: box.height * 0.26)))
                .subtracting(Path(ellipseIn: box.insetBy(dx: box.width * 0.4, dy: box.height * 0.4)))
        case .paw:
            var p = Path()
            for (x, y, wide, high) in [(0.02, 0.34, 0.2, 0.28), (0.24, 0.06, 0.22, 0.32), (0.54, 0.06, 0.22, 0.32), (0.78, 0.34, 0.2, 0.28), (0.22, 0.46, 0.56, 0.48)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
                p.addEllipse(in: CGRect(origin: at(x, y), size: CGSize(width: wide * box.width, height: high * box.height)))
            }
            return p
        case .half:
            var p = Path()
            p.addEllipse(in: CGRect(x: box.minX, y: box.minY, width: box.width, height: box.height * 2))
            return p.intersection(Path(box))
        case .frame, .words, .cutout, .title, .artist: return Path(box)
        }
    }
}

extension Theme {
    func colour(of layer: ThemeLayer, onPages: Bool = false) -> Color {
        switch layer.colour {
        case ColourPart.accent.rawValue: switchOn
        case ColourPart.text.rawValue: onPages || lightPlaying || scheme == .dark ? text : .white
        case ColourPart.background.rawValue: background
        case ColourPart.tile.rawValue: tile
        default: ThemeSpec.color(layer.colour) ?? switchOn
        }
    }

    /// How strong a layer is on Home and the lists, where the theme's words
    /// run right over it: as picked, or less if they couldn't be read on it.
    func pageStrength(of layer: ThemeLayer) -> Double {
        // A photo has every colour in it.
        if layer.kind == .cutout, layer.mono != true { return min(layer.strength, 0.4) }
        let paint = colour(of: layer, onPages: true)
        let small = min(3, dim.contrast(with: background) * 0.8), large = min(4.5, text.contrast(with: background) * 0.8)
        var share = layer.strength
        while share > 0.12 {
            let ground = background.under(paint, CGFloat(share))
            if text.contrast(with: ground) >= large, dim.contrast(with: ground) >= small { return share }
            share -= 0.05
        }
        return min(layer.strength, 0.12)
    }
}

/// A theme's layers, standing still: nothing is worked out again while the
/// music plays.
struct LayerArt: View {
    enum Place { case behindPlayer, overPlayer, pages }
    let look: Theme
    let place: Place

    static func has(_ look: Theme, _ place: Place) -> Bool { look.layers.contains { belongs($0, place) } }
    private static func belongs(_ layer: ThemeLayer, _ place: Place) -> Bool {
        switch place {
        case .behindPlayer: layer.front != true
        case .overPlayer: layer.front == true
        case .pages: layer.pages == true
        }
    }

    var body: some View {
        if Self.has(look, place) {
            GeometryReader { room in
                ZStack {
                    ForEach(Array(look.layers.enumerated()), id: \.offset) { _, layer in
                        if Self.belongs(layer, place) { LayerView(layer: layer, look: look, screen: room.size, onPages: place == .pages) }
                    }
                }
                .frame(width: room.size.width, height: room.size.height)
            }
            .clipped().allowsHitTesting(false).accessibilityHidden(true)
        }
    }
}

/// One layer in its place on a screen. Plain shapes, not a `Canvas`: in the
/// editor's small phone a big Canvas came out cut off part of the way down.
struct LayerView: View {
    @Environment(\.songNames) private var song
    let layer: ThemeLayer
    let look: Theme
    let screen: CGSize
    var onPages = false
    /// On a page, but where no words run over it: as strong as it was made.
    var whole = false

    var body: some View {
        let box = layer.frame(in: screen), paint = look.colour(of: layer, onPages: onPages)
        Group {
            switch layer.kind {
            case .frame:
                // As round as a phone's own corners, so none of it is cut off.
                RoundedRectangle(cornerRadius: screen.width * 0.12, style: .continuous)
                    .strokeBorder(paint, lineWidth: CGFloat(layer.size) * screen.width * 0.12)
            case .words:
                Text(said).font(Font(letters(in: box.size))).foregroundStyle(paint).fontDesign(nil).fontWidth(nil).lineLimit(1).fixedSize()
            case .title, .artist:
                let name = capitals(layer.kind == .title ? song.title : song.artist)
                if layer.lettered { LetterBlock(text: name, face: face, layer: layer, paint: paint) } else { NameBlock(text: name, face: face).foregroundStyle(paint) }
            case .glow:
                // Soft light, as from a lamp: nothing of an edge.
                EllipticalGradient(stops: [.init(color: paint, location: 0), .init(color: paint.opacity(0.5), location: 0.35),
                                           .init(color: paint.opacity(0.14), location: 0.7), .init(color: paint.opacity(0), location: 1)])
            case .cutout:
                if let image = layer.photo.flatMap({ OwnPicture.cut($0) }) {
                    if layer.mono == true { Image(uiImage: image).resizable().grayscale(1).contrast(1.25).colorMultiply(paint) } else { Image(uiImage: image).resizable() }
                }
            default:
                LayerOutline(kind: layer.kind).fill(paint)
                    // Lights in the sky shine a little; as a sticker or as ink they don't.
                    .shadow(color: [.moon, .star].contains(layer.kind) && layer.edge != true && layer.ink != true ? paint.opacity(0.75) : .clear, radius: box.width * 0.22)
            }
        }
        .frame(width: box.width, height: box.height)
        .modifier(StickerEdge(width: layer.edge == true ? max(1, box.width * 0.02) : 0))
        .rotationEffect(.degrees(layer.kind == .frame ? 0 : layer.turn))
        .opacity(onPages && !whole ? look.pageStrength(of: layer) : layer.strength)
        .position(x: box.midX, y: box.midY)
        // Ink darkens paper and covers; on a dark page it would be gone, so there it's light instead.
        .blendMode(blend)
    }

    private var blend: BlendMode {
        if layer.ink == true { return layer.front == true || look.lightPlaying || onPages && look.scheme == .light ? .multiply : .screen }
        // Light on a photo brightens what's bright and leaves black eyes black: laid over it, it was fog.
        // Soft light, not overlay: that took the green out of brown walls and turned them red.
        return layer.kind == .glow && layer.front != true && look.picture != nil ? .softLight : .normal
    }

    private var said: String {
        let words = layer.words.flatMap { $0.isEmpty ? nil : $0 } ?? "Words"
        return capitals(words)
    }
    private func capitals(_ words: String) -> String { look.titleCaps ? words.uppercased() : words }
    private var face: TitleFace { layer.face.flatMap { TitleFace(rawValue: $0) } ?? look.titleFace }

    /// As wide as its box, whatever it says; not taller either.
    private func letters(in box: CGSize) -> UIFont {
        let face = face
        func font(_ size: CGFloat) -> UIFont { face.uiFont(size) ?? UIFont.systemFont(ofSize: size, weight: .black) }
        let room = (said as NSString).size(withAttributes: [.font: font(100)])
        guard room.width > 0, room.height > 0 else { return font(20) }
        return font(max(1, 100 * min(box.width / room.width, box.width * 0.5 / room.height)))
    }
}

private struct SongNamesKey: EnvironmentKey { static let defaultValue = SongNames(title: "Song title", artist: "Artist") }
struct SongNames: Equatable { let title, artist: String }
extension EnvironmentValues {
    /// What's playing, for the layers that say it.
    var songNames: SongNames {
        get { self[SongNamesKey.self] }
        set { self[SongNamesKey.self] = newValue }
    }
}

/// A name set as on a poster: one to four lines, each as wide as the block,
/// broken where they fill it best.
struct NameBlock: View {
    let text: String
    let face: TitleFace

    var body: some View {
        GeometryReader { room in
            let lines = Self.lines(text, face, in: room.size)
            VStack(spacing: 0) {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    Text(line.words).font(Font(Self.font(face, line.size))).fontDesign(nil).fontWidth(nil).lineLimit(1).fixedSize()
                        .frame(height: line.height)
                }
            }
            .frame(width: room.size.width, height: room.size.height)
        }
    }

    struct Line: Equatable { let words: String; let size, height: CGFloat }

    static func font(_ face: TitleFace, _ size: CGFloat) -> UIFont { face.uiFont(size) ?? UIFont.systemFont(ofSize: size, weight: .black) }

    /// Without a spread of its own the font's own spacing stays: even a kern of 0 switches that off.
    static func set(_ font: UIFont, _ spread: CGFloat) -> [NSAttributedString.Key: Any] {
        spread == 0 ? [.font: font] : [.font: font, .kern: spread * font.pointSize]
    }

    static func lines(_ text: String, _ face: TitleFace, in room: CGSize, spread: CGFloat = 0, lead: CGFloat = 1) -> [Line] {
        // A very long name is set from its start only.
        let words = text.split(separator: " ").prefix(14).map(String.init)
        guard !words.isEmpty, room.width > 1, room.height > 1 else { return [] }
        let test = font(face, 100), rise = test.lineHeight * 0.8 * lead
        func wide(_ s: String) -> CGFloat { max(1, (s as NSString).size(withAttributes: set(test, spread)).width) }
        var best: [Line] = [], most: CGFloat = 0
        for count in 1...min(4, words.count) {
            let rows = split(words, count).map { ($0, wide($0)) }
            // No line so tall that a short word ("Me") takes the whole block.
            let sizes = rows.map { min(room.width / $0.1, room.height * 0.6 / rise) }
            let high = sizes.reduce(0) { $0 + $1 * rise }, fit = min(1, room.height / high)
            let filled = zip(rows, sizes).reduce(CGFloat(0)) { $0 + $1.0.1 * $1.1 * $1.1 * rise } * fit * fit
            if filled > most {
                most = filled
                best = zip(rows, sizes).map { Line(words: $0.0, size: max(1, 100 * $1 * fit), height: rise * $1 * fit) }
            }
        }
        // iOS spaces small letters wider than big ones: measured again at their own size.
        return best.map { line in
            let real = (line.words as NSString).size(withAttributes: set(font(face, line.size), spread)).width
            return real > room.width ? Line(words: line.words, size: max(1, line.size * room.width / real * 0.99), height: line.height) : line
        }
    }

    /// `count` lines as even as the words allow.
    static func split(_ words: [String], _ count: Int) -> [String] {
        var left = words[...], out: [String] = []
        for row in 0..<count {
            let rows = count - row
            if rows == 1 { out.append(left.joined(separator: " ")); break }
            let share = Double(left.reduce(0) { $0 + $1.count + 1 }) / Double(rows)
            var line = [left.removeFirst()], long = Double(line[0].count + 1)
            while left.count > rows - 1, let next = left.first, long + Double(next.count + 1) / 2 <= share {
                line.append(next); long += Double(next.count + 1); left.removeFirst()
            }
            out.append(line.joined(separator: " "))
        }
        return out
    }
}

/// Cut out of white paper, with a soft shadow under it.
private struct StickerEdge: ViewModifier {
    let width: CGFloat
    func body(content: Content) -> some View {
        if width > 0 {
            content
                .shadow(color: .white, radius: 0, x: width, y: 0).shadow(color: .white, radius: 0, x: -width, y: 0)
                .shadow(color: .white, radius: 0, x: 0, y: width).shadow(color: .white, radius: 0, x: 0, y: -width)
                .shadow(color: .black.opacity(0.35), radius: width, y: width)
        } else { content }
    }
}

private struct LayerOutline: Shape {
    let kind: LayerShape
    func path(in rect: CGRect) -> Path { kind.path(in: rect) }
}

/// A few layers that go together, to start from.
struct LayerSet: Identifiable {
    let id: String
    let name: String
    let layers: [ThemeLayer]
    /// What else it takes to look finished: a cover out of its way.
    var dress: (inout ThemeSpec) -> Void = { _ in }

    /// Whether all of them are on it, wherever they were put and however big you made them.
    func isOn(_ spec: ThemeSpec) -> Bool {
        // The soul sleeve has the rings of the seventies, under its own big title.
        matches(spec) && (titled || !LayerSet.all.contains { $0.titled && $0.matches(spec) })
    }

    /// Whether it brings a title of its own.
    var titled: Bool { layers.contains { $0.kind == .title } }

    private func matches(_ spec: ThemeSpec) -> Bool {
        layers.allSatisfy { one in spec.layers?.contains { $0.shape == one.shape && $0.colour == one.colour } == true }
    }

    /// The set on a theme without stickers, under the title you bent. The words, moon, paws and hearts you
    /// added to the last one stay, unless they came with it.
    func on(_ bare: ThemeSpec, from old: ThemeSpec) -> ThemeSpec {
        var new = bare
        let title = titled ? [] : (bare.layers ?? []).filter { $0.kind == .title }
        new.layers = layers
        dress(&new)
        if !title.isEmpty { new.layers = (new.layers ?? []) + title }
        let worn = LayerSet.all.filter { $0.isOn(old) }.flatMap(\.layers)
        for extra in PhotoExtra.allCases where extra.isOn(old) && !extra.layers.contains(where: { one in worn.contains { $0.like(one) } }) {
            let mine = (old.layers ?? []).filter { my in extra.layers.contains { my.like($0) } }
            if (new.layers?.count ?? 0) + mine.count <= ThemeLayer.most { new.layers = (new.layers ?? []) + mine }
        }
        // The moon you put on a photo stays in its corner: the sun comes up lower down.
        if id == "sunrise", new.picture != nil, new.layers?.contains(where: { $0.kind == .moon }) == true {
            for at in (new.layers ?? []).indices where new.layers?[at].kind == .circle || new.layers?[at].kind == .rays { new.layer(at) { $0.x = 0.94; $0.y = 0.36 } }
        }
        let said = (old.layers ?? []).filter { my in my.kind == .words && !worn.contains { $0.like(my) } }
        if !said.isEmpty, (new.layers?.count ?? 0) + said.count <= ThemeLayer.most { new.layers = (new.layers ?? []) + said }
        new.settle(from: bare)
        return new
    }

    /// Made for its own paper; a photo keeps the colours it has.
    static func paper(_ name: String, _ spec: inout ThemeSpec) {
        guard spec.picture == nil, let found = Palette.all.first(where: { $0.name == name }) else { return }
        found.paint(&spec)
        spec.lightPlayer = !found.dark
    }

    /// Some in the theme's own colours, some in the colours they're known by.
    static let all = [
        LayerSet(id: "sunrise", name: "Sunrise", layers: [
            ThemeLayer(shape: "rays", x: 0.5, y: 0.225, size: 1.1, colour: "#FF9F43", strength: 0.28),
            // Round a smaller cover, and clear of the words above and below it.
            ThemeLayer(shape: "circle", x: 0.5, y: 0.225, size: 0.48, colour: "#FFC145")]) {
            // Over a photo it would hide whoever is on it: up in the corner instead.
            if $0.picture != nil, let sun = $0.layers?.firstIndex(where: { $0.kind == .circle }) { $0.layer(sun) { $0.x = 0.86; $0.y = 0.15; $0.size = 0.24 } }
            // Its rays come from there too, not across the face.
            if $0.picture != nil, let rays = $0.layers?.firstIndex(where: { $0.kind == .rays }) { $0.layer(rays) { $0.x = 0.86; $0.y = 0.15; $0.size = 0.7 } }
            guard $0.sizesCover, $0.smallCover != true, $0.coverScale == nil else { return }
            $0.coverScale = 0.46; $0.coverX = 0.5; $0.coverY = 0
            $0.reflection = false
        },
        LayerSet(id: "poster", name: "Gig poster", layers: [
            ThemeLayer(shape: "stripe", x: 0.5, y: 0.2, size: 1.6, turn: -14),
            ThemeLayer(shape: "stripe", x: 0.5, y: 0.5, size: 1.6, turn: -14, strength: 0.6),
            ThemeLayer(shape: "dots", x: 0.8, y: 0.86, size: 0.9, colour: "text", strength: 0.25)]),
        LayerSet(id: "retro", name: "Seventies", layers: [
            ThemeLayer(shape: "ring", x: 1, y: 0.28, size: 0.7, colour: "#C8452F"),
            ThemeLayer(shape: "ring", x: 1, y: 0.28, size: 0.5, colour: "#E8892B"),
            ThemeLayer(shape: "ring", x: 1, y: 0.28, size: 0.3, colour: "#F2C14E")]) { $0.layout = PlayerLayout.classic.rawValue; $0.noCover = false; $0.smallCover = false; $0.coverScale = 0.56; $0.coverX = 0; $0.coverY = 1 },
        LayerSet(id: "stage", name: "Spotlights", layers: [
            ThemeLayer(shape: "triangle", x: 0.2, y: 0.28, size: 0.9, turn: -18, strength: 0.3),
            ThemeLayer(shape: "triangle", x: 0.8, y: 0.28, size: 0.9, turn: 18, strength: 0.3)]),
        LayerSet(id: "sticker", name: "Stickers", layers: [
            ThemeLayer(shape: "star", x: 0.86, y: 0.2, size: 0.24, turn: 14, colour: "#FFD23F", front: true),
            // On the cover's edge: lower down it hid the start of the title.
            ThemeLayer(shape: "heart", x: 0.13, y: 0.38, size: 0.17, turn: -16, colour: "#FF5C8A", front: true)]),
        LayerSet(id: "title", name: "Big title", layers: [
            ThemeLayer(shape: "square", x: 0.5, y: 0.285, size: 1.1, front: true, tall: 0.48),
            ThemeLayer(shape: "title", x: 0.5, y: 0.285, size: 0.9, colour: "background", front: true, tall: 0.52)]) { $0.noCover = true },
        LayerSet(id: "soul", name: "Soul sleeve", layers: StarterLook.sleeve) { LayerSet.paper("Soul", &$0); $0.noCover = true; $0.playButton = PlayButtonStyle.record.rawValue },
        LayerSet(id: "brutal", name: "Concrete", layers: StarterLook.concrete) { StarterLook.grey(&$0); $0.noCover = true; $0.titleCaps = true; $0.playButton = PlayButtonStyle.words.rawValue },
        LayerSet(id: "border", name: "Framed", layers: [ThemeLayer(shape: "frame", size: 0.35, front: true)]),
    ]
}

extension ThemeSpec {
    /// The names of all its photos, so none in use is thrown away.
    var photos: [String] { [picture].compactMap { $0 } + (otherPhotos ?? []).map(\.id) + (layers ?? []).compactMap(\.photo) }

    /// Changes one layer, if it's still there.
    mutating func layer(_ at: Int, _ edit: (inout ThemeLayer) -> Void) {
        guard var all = layers, all.indices.contains(at) else { return }
        edit(&all[at])
        all[at] = all[at].tidy()
        layers = all
    }
}
