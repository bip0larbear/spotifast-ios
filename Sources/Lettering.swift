import CoreText
import SwiftUI

/// How the lines of a big title bend, as on an old record sleeve.
enum LetterBend: String, CaseIterable, Identifiable {
    case straight, arch, bulge, wave, uphill
    var id: String { rawValue }
    var name: String { switch self { case .straight: "Straight"; case .arch: "Arch"; case .bulge: "Bulge"; case .wave: "Wave"; case .uphill: "Uphill" } }

    /// Where a point of the block goes: `u` from -1 to 1 across, `v` from 0 to 1 down. It stays in the block.
    /// An arch fans out like a real one: with straight sides its letters looked sliced off.
    func moved(_ u: CGFloat, _ v: CGFloat) -> CGPoint { CGPoint(x: self == .arch ? u * (1 - 0.14 * v) : u, y: down(u, v)) }

    private func down(_ u: CGFloat, _ v: CGFloat) -> CGFloat {
        switch self {
        case .straight: v
        case .arch: v * 0.68 + 0.32 * u * u
        case .bulge: 0.5 + (v - 0.5) * (1 - 0.45 * u * u)
        case .wave: v * 0.76 + 0.24 * (0.5 - 0.5 * sin(.pi * u))
        case .uphill: v * 0.7 + 0.3 * (1 - u) / 2
        }
    }
}

extension ThemeLayer {
    static let spreads = -0.06...0.3, leads = 0.75...1.4
    var bent: LetterBend { bend.flatMap { LetterBend(rawValue: $0) } ?? .straight }
    /// Set as shapes, not as plain text.
    var lettered: Bool { bent != .straight || outline == true || stack == true || spread != nil || lead != nil }
}

/// The song's name as shapes: they bend, and can be a line or stand off the page.
struct LetterBlock: View {
    let text: String
    let face: TitleFace
    let layer: ThemeLayer
    let paint: Color

    var body: some View {
        GeometryReader { room in
            if let letters = Self.path(text, face, layer, in: room.size) {
                let path = Path(letters), line = max(1, room.size.width * 0.007), deep = room.size.width * Self.deep / 5
                let way: CGFloat = layer.leftward == true ? -1 : 1, side = layer.side.flatMap { ThemeSpec.color($0) } ?? Self.shade(paint)
                ZStack {
                    if layer.stack == true {
                        ForEach(1..<6) { i in path.offsetBy(dx: deep * CGFloat(i) * way, dy: deep * CGFloat(i)).fill(side) }
                    }
                    if layer.outline != true { path.fill(paint) } else { path.stroke(paint, style: StrokeStyle(lineWidth: line, lineJoin: .round)) }
                }
                // The room kept for the side is on the right.
                .offset(x: layer.stack == true && way < 0 ? deep * 5 : 0)
            } else {
                // Emoji have no outline to bend.
                NameBlock(text: text, face: face).foregroundStyle(paint)
            }
        }
    }

    /// How far a letter stands off, for the block's width.
    private static let deep: CGFloat = 0.022

    /// The side of a letter that stands off the page.
    static func shade(_ colour: Color) -> Color {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(colour).getRed(&r, green: &g, blue: &b, alpha: &a)
        return Color(red: r * 0.42, green: g * 0.42, blue: b * 0.42)
    }

    private final class Kept { let path: CGPath?; init(_ path: CGPath?) { self.path = path } }
    private static let kept: NSCache<NSString, Kept> = { let c = NSCache<NSString, Kept>(); c.countLimit = 40; return c }()

    /// nil when a letter can't be drawn as a shape.
    static func path(_ text: String, _ face: TitleFace, _ layer: ThemeLayer, in room: CGSize) -> CGPath? {
        let spread = CGFloat(layer.spread ?? 0), lead = CGFloat(layer.lead ?? 1)
        let key = "\(text)|\(face.rawValue)|\(layer.bent.rawValue)|\(spread)|\(lead)|\(layer.stack == true)|\(Int(room.width))x\(Int(room.height))" as NSString
        if let known = kept.object(forKey: key) { return known.path }
        let made = draw(text, face, layer.bent, spread, lead, room).map { held($0, in: room, spare: layer.stack == true ? room.width * deep : 0) }
        kept.setObject(Kept(made), forKey: key)
        return made
    }

    private static func draw(_ text: String, _ face: TitleFace, _ bend: LetterBend, _ spread: CGFloat, _ lead: CGFloat, _ room: CGSize) -> CGPath? {
        let lines = NameBlock.lines(text, face, in: room, spread: spread, lead: lead), all = CGMutablePath()
        var top = (room.height - lines.reduce(0) { $0 + $1.height }) / 2
        for line in lines {
            let font = NameBlock.font(face, line.size)
            let set = CTLineCreateWithAttributedString(NSAttributedString(string: line.words, attributes: NameBlock.set(font, spread)))
            let wide = CGFloat(CTLineGetTypographicBounds(set, nil, nil, nil)) - spread * line.size
            let base = top + line.height / 2 - font.lineHeight / 2 + font.ascender
            for run in CTLineGetGlyphRuns(set) as? [CTRun] ?? [] {
                guard let own = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName] else { continue }
                let used = own as! CTFont, count = CTRunGetGlyphCount(run)
                if CTFontGetSymbolicTraits(used).contains(.traitColorGlyphs) { return nil }
                var glyphs = [CGGlyph](repeating: 0, count: count), places = [CGPoint](repeating: .zero, count: count)
                CTRunGetGlyphs(run, CFRange(location: 0, length: 0), &glyphs); CTRunGetPositions(run, CFRange(location: 0, length: 0), &places)
                for (glyph, place) in zip(glyphs, places) {
                    guard let shape = CTFontCreatePathForGlyph(used, glyph, nil) else { continue }
                    all.addPath(shape, transform: CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: (room.width - wide) / 2 + place.x, ty: base - place.y))
                }
            }
            top += line.height
        }
        return all.isEmpty ? nil : bend == .straight ? all : bent(all, bend)
    }

    /// Tight lines and accents reach past the block: all of it a little smaller then.
    private static func held(_ path: CGPath, in room: CGSize, spare: CGFloat) -> CGPath {
        let box = path.boundingBoxOfPath, wide = room.width * 0.95 - spare, high = room.height - spare
        guard box.width > 0, box.height > 0, wide > 0, high > 0 else { return path }
        let scale = min(1, wide / box.width, high / box.height)
        let size = CGSize(width: box.width * scale, height: box.height * scale)
        // Where it was, as far as it fits.
        let x = min(max(box.midX - size.width / 2 - spare / 2, room.width * 0.025), room.width * 0.975 - spare - size.width), y = min(max(box.midY - size.height / 2 - spare / 2, 0), high - size.height)
        var move = CGAffineTransform(a: scale, b: 0, c: 0, d: scale, tx: x - box.minX * scale, ty: y - box.minY * scale)
        return path.copy(using: &move) ?? path
    }

    /// Straight strokes are cut in short pieces first, or they'd stay straight.
    private static func bent(_ path: CGPath, _ bend: LetterBend) -> CGPath {
        let box = path.boundingBoxOfPath, out = CGMutablePath()
        guard box.width > 1, box.height > 1 else { return path }
        func go(_ p: CGPoint) -> CGPoint {
            let to = bend.moved((p.x - box.midX) / (box.width / 2), (p.y - box.minY) / box.height)
            return CGPoint(x: box.midX + to.x * box.width / 2, y: box.minY + to.y * box.height)
        }
        var here = CGPoint.zero, first = CGPoint.zero
        func line(to end: CGPoint) {
            let steps = max(1, Int((abs(end.x - here.x) / box.width * 40).rounded(.up)))
            for i in 1...steps {
                let t = CGFloat(i) / CGFloat(steps)
                out.addLine(to: go(CGPoint(x: here.x + (end.x - here.x) * t, y: here.y + (end.y - here.y) * t)))
            }
            here = end
        }
        path.applyWithBlock { element in
            let p = element.pointee.points
            switch element.pointee.type {
            case .moveToPoint: here = p[0]; first = here; out.move(to: go(here))
            case .addLineToPoint: line(to: p[0])
            case .addQuadCurveToPoint: out.addQuadCurve(to: go(p[1]), control: go(p[0])); here = p[1]
            case .addCurveToPoint: out.addCurve(to: go(p[2]), control1: go(p[0]), control2: go(p[1])); here = p[2]
            case .closeSubpath: line(to: first); out.closeSubpath()
            @unknown default: break
            }
        }
        return out
    }
}
