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

    static let most = 12
    static let sizes = 0.05...1.6
    static let strengths = 0.1...1.0
    static let turns = -180.0...180.0
    static let longest = 24
    static let colours = [ColourPart.accent, .text, .tile, .background].map(\.rawValue)

    var kind: LayerShape { LayerShape(rawValue: shape) ?? .circle }

    /// Every number within what the editor's sliders allow.
    func tidy() -> ThemeLayer {
        var t = self
        func hold(_ v: Double, _ r: ClosedRange<Double>) -> Double { min(max(v, r.lowerBound), r.upperBound) }
        t.x = hold(x, 0...1); t.y = hold(y, 0...1)
        t.size = hold(size, Self.sizes); t.turn = hold(turn, Self.turns); t.strength = hold(strength, Self.strengths)
        return t
    }

    /// The room it takes on a screen, before it's turned.
    func frame(in screen: CGSize) -> CGRect {
        if kind == .frame { return CGRect(origin: .zero, size: screen) }
        let wide = CGFloat(size) * screen.width, high = wide * kind.tall
        return CGRect(x: CGFloat(x) * screen.width - wide / 2, y: CGFloat(y) * screen.height - high / 2, width: wide, height: high)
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
    case circle, ring, square, triangle, star, heart, bolt, rays, stripe, stripes, dots, frame, words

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
        }
    }
    /// How high it is for its width.
    var tall: CGFloat {
        switch self {
        case .stripe: 0.16
        case .stripes: 0.5
        case .words: 0.34
        case .bolt: 1.4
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
        case .circle: return Path(ellipseIn: box)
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
        case .frame, .words: return Path(box)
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
}

/// A theme's layers, all in one still picture: nothing moves or is worked out
/// again while the music plays.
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
            Canvas { page, size in
                for layer in look.layers where Self.belongs(layer, place) { Self.draw(layer, look, on: page, size, onPages: place == .pages) }
            }
            .allowsHitTesting(false).accessibilityHidden(true)
        }
    }

    static func draw(_ layer: ThemeLayer, _ look: Theme, on page: GraphicsContext, _ size: CGSize, onPages: Bool = false) {
        var page = page
        let box = layer.frame(in: size), paint = look.colour(of: layer, onPages: onPages)
        page.opacity = layer.strength
        if layer.kind == .frame {
            let wide = CGFloat(layer.size) * size.width * 0.12
            // As round as a phone's own corners, so none of it is cut off.
            let line = RoundedRectangle(cornerRadius: size.width * 0.12, style: .continuous).path(in: box.insetBy(dx: wide / 2, dy: wide / 2))
            page.stroke(line, with: .color(paint), lineWidth: wide)
            return
        }
        page.translateBy(x: box.midX, y: box.midY)
        page.rotate(by: .degrees(layer.turn))
        page.translateBy(x: -box.midX, y: -box.midY)
        guard layer.kind == .words else { return page.fill(layer.kind.path(in: box), with: .color(paint)) }
        let said = layer.words.flatMap { $0.isEmpty ? nil : $0 } ?? "Words"
        let font = look.titleFace.uiFont(100) ?? UIFont.systemFont(ofSize: 100, weight: .black)
        let words = page.resolve(Text(look.titleCaps ? said.uppercased() : said).font(Font(font)).foregroundStyle(paint))
        // As wide as its box, whatever it says.
        let room = words.measure(in: CGSize(width: CGFloat.infinity, height: .infinity))
        guard room.width > 0 else { return }
        let scale = min(box.width / room.width, box.width * 0.5 / room.height)
        page.translateBy(x: box.midX, y: box.midY)
        page.scaleBy(x: scale, y: scale)
        page.draw(words, at: .zero, anchor: .center)
    }
}

/// A few layers that go together, to start from.
struct LayerSet: Identifiable {
    let id: String
    let name: String
    let layers: [ThemeLayer]

    static let all = [
        LayerSet(id: "sunrise", name: "Sunrise", layers: [
            ThemeLayer(shape: "rays", x: 0.5, y: 0.34, size: 1.6, strength: 0.35),
            ThemeLayer(shape: "circle", x: 0.5, y: 0.34, size: 1)]),
        LayerSet(id: "poster", name: "Gig poster", layers: [
            ThemeLayer(shape: "stripe", x: 0.5, y: 0.2, size: 1.6, turn: -14),
            ThemeLayer(shape: "stripe", x: 0.5, y: 0.5, size: 1.6, turn: -14, strength: 0.6),
            ThemeLayer(shape: "dots", x: 0.8, y: 0.86, size: 0.9, colour: "text", strength: 0.25)]),
        LayerSet(id: "retro", name: "Seventies", layers: [
            ThemeLayer(shape: "ring", x: 1, y: 0.92, size: 1.5, strength: 0.35),
            ThemeLayer(shape: "ring", x: 1, y: 0.92, size: 1.1, strength: 0.6),
            ThemeLayer(shape: "ring", x: 1, y: 0.92, size: 0.7)]),
        LayerSet(id: "stage", name: "Spotlights", layers: [
            ThemeLayer(shape: "triangle", x: 0.2, y: 0.28, size: 0.9, turn: -18, strength: 0.3),
            ThemeLayer(shape: "triangle", x: 0.8, y: 0.28, size: 0.9, turn: 18, strength: 0.3)]),
        LayerSet(id: "sticker", name: "Stickers", layers: [
            ThemeLayer(shape: "star", x: 0.88, y: 0.14, size: 0.24, turn: 14, front: true),
            ThemeLayer(shape: "heart", x: 0.12, y: 0.5, size: 0.17, turn: -16, front: true)]),
        LayerSet(id: "border", name: "Framed", layers: [ThemeLayer(shape: "frame", size: 0.35, front: true)]),
    ]
}

extension ThemeSpec {
    /// Changes one layer, if it's still there.
    mutating func layer(_ at: Int, _ edit: (inout ThemeLayer) -> Void) {
        guard var all = layers, all.indices.contains(at) else { return }
        edit(&all[at])
        all[at] = all[at].tidy()
        layers = all
    }
}
