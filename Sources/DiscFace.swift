import SwiftUI

/// What the Disc layout spins.
enum DiscStyle: String, CaseIterable, Identifiable {
    /// The cover printed on a CD: a silver hub round a real hole, a silver edge.
    case cd
    /// A black record with grooves, the cover as its label.
    case vinyl

    var id: String { rawValue }
    var name: String { self == .cd ? "CD" : "Vinyl" }
}

/// A CD or a record with the song's cover on it. The one drawing of a disc:
/// Now Playing, the next song's disc while you swipe, theme tiles and the
/// editor all use it. Every size is a share of the disc's width.
struct DiscFace<Art: View>: View {
    let style: DiscStyle
    /// How far it has turned. The light on it stays where it is, as it would.
    var angle: Double = 0
    @ViewBuilder let art: () -> Art

    /// The hole through the middle; what's behind the disc shows.
    static var hole: CGFloat { 0.10 }

    private static var silver: AngularGradient {
        let light = Color(white: 0.96), mid = Color(white: 0.74), dark = Color(white: 0.55)
        return AngularGradient(colors: [light, mid, dark, mid, light, mid, dark, mid, light], center: .center)
    }

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let hole = side * (style == .cd ? Self.hole : 0.035)
            ZStack {
                switch style {
                case .cd: cd(side)
                case .vinyl: vinyl(side)
                }
            }
            .frame(width: side, height: side)
            .clipShape(Circle())
            .mask { HoleShape(hole: hole).fill(style: FillStyle(eoFill: true)) }
            .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private func cd(_ side: CGFloat) -> some View {
        ZStack {
            Circle().fill(Self.silver)
            // The printed cover, leaving a thin silver edge.
            art().frame(width: side * 0.96, height: side * 0.96).clipShape(Circle())
                .rotationEffect(.degrees(angle))
            // The hub: silver, then the clear plastic round the hole.
            Circle().fill(Self.silver).frame(width: side * 0.34)
                .overlay(Circle().strokeBorder(.black.opacity(0.25), lineWidth: max(0.5, side * 0.003)))
            Circle().fill(Color(white: 0.86).opacity(0.92)).frame(width: side * 0.235)
                .overlay(Circle().strokeBorder(.white.opacity(0.8), lineWidth: max(0.5, side * 0.005)))
            Circle().strokeBorder(.black.opacity(0.18), lineWidth: max(0.5, side * 0.004)).frame(width: side * 0.165)
            shine(0.26, tinted: true)
            Circle().strokeBorder(.white.opacity(0.55), lineWidth: max(0.5, side * 0.004))
        }
    }

    private func vinyl(_ side: CGFloat) -> some View {
        ZStack {
            Circle().fill(Color(white: 0.055))
            Grooves().stroke(Color(white: 0.24), lineWidth: max(0.35, side * 0.0014))
            // The wider gaps between songs.
            ForEach([0.60, 0.77], id: \.self) { at in
                Circle().strokeBorder(Color(white: 0.02), lineWidth: side * 0.009).frame(width: side * at)
            }
            shine(0.20, tinted: false)
            Circle().strokeBorder(Color(white: 0.32), lineWidth: max(0.5, side * 0.005))
            art().frame(width: side * 0.40, height: side * 0.40).clipShape(Circle())
                .overlay(Circle().strokeBorder(.black.opacity(0.5), lineWidth: max(0.5, side * 0.005)))
                .rotationEffect(.degrees(angle))
        }
    }

    /// Two soft beams of light across the disc, with a CD's hint of rainbow.
    private func shine(_ strength: Double, tinted: Bool) -> some View {
        let clear = Color.white.opacity(0), beam = Color.white.opacity(strength)
        let warm = tinted ? Color(red: 1, green: 0.75, blue: 0.85).opacity(strength * 0.6) : beam.opacity(0.5)
        let cool = tinted ? Color(red: 0.7, green: 0.95, blue: 1).opacity(strength * 0.6) : beam.opacity(0.5)
        return Circle().fill(AngularGradient(stops: [
            .init(color: clear, location: 0), .init(color: clear, location: 0.06),
            .init(color: warm, location: 0.10), .init(color: beam, location: 0.125), .init(color: cool, location: 0.15),
            .init(color: clear, location: 0.20), .init(color: clear, location: 0.56),
            .init(color: warm, location: 0.60), .init(color: beam, location: 0.625), .init(color: cool, location: 0.65),
            .init(color: clear, location: 0.70), .init(color: clear, location: 1),
        ], center: .center))
    }
}

/// The disc's outline with a hole in the middle (filled even-odd).
private struct HoleShape: Shape {
    let hole: CGFloat
    func path(in rect: CGRect) -> Path {
        var p = Path(ellipseIn: rect)
        p.addEllipse(in: CGRect(x: rect.midX - hole / 2, y: rect.midY - hole / 2, width: hole, height: hole))
        return p
    }
}

/// A record's grooves: fine circles from the label to the edge, one path.
private struct Grooves: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let side = min(rect.width, rect.height)
        // Closer than about two points they'd blur into grey.
        let count = max(4, min(34, Int(side * 0.27 / 2.2)))
        for i in 0..<count {
            let r = side * (0.215 + 0.27 * CGFloat(i) / CGFloat(count))
            p.addEllipse(in: CGRect(x: rect.midX - r, y: rect.midY - r, width: r * 2, height: r * 2))
        }
        return p
    }
}

/// The disc's turning. It goes by the song really moving on, not by
/// "playing": the song can be marked playing while nothing is heard yet. It
/// eases up to speed, eases to a stop, and never turns back by itself.
final class DiscSpin {
    private(set) var angle: Double = 0
    /// Degrees a second now.
    private(set) var rate: Double = 0
    private var last: Date?
    private var drag: (angle: Double, ms: Double)?

    /// 18° for each second of song: a turn in 20 seconds at 1×.
    static let perSecond = 18.0
    /// Seconds to get most of the way to a new speed.
    static let ease = 0.25

    func turn(to date: Date, moving: Bool, speed: Double, draggedMs: Double? = nil) -> Double {
        // A frame drawn late (the app was away) turns no further than a tenth of a second.
        let step = min(0.1, max(0, last.map { date.timeIntervalSince($0) } ?? 0))
        last = date
        if let ms = draggedMs {
            // Along with your finger on the ring.
            let from = drag ?? (angle, ms)
            drag = from
            angle = from.angle + (ms - from.ms) / 1000 * Self.perSecond
            rate = 0
            return angle
        }
        drag = nil
        let want = moving ? Self.perSecond * speed : 0
        rate += (want - rate) * (1 - exp(-step / Self.ease))
        if !moving, rate < 0.05 { rate = 0 }
        angle += rate * step
        return angle
    }
}
