import MediaPlayer
import SwiftUI

/// Pieces of Now Playing and of lists that only some themes use.

private struct PlayerInk: EnvironmentKey { static let defaultValue = Color.white }
private struct RowGround: EnvironmentKey { static let defaultValue: Color? = nil }

extension EnvironmentValues {
    /// What the song position is drawn in: white, or dark on the pale display.
    var playerInk: Color {
        get { self[PlayerInk.self] }
        set { self[PlayerInk.self] = newValue }
    }
    /// What a list row lies on, where it isn't the page's own colour.
    var rowGround: Color? {
        get { self[RowGround.self] }
        set { self[RowGround.self] = newValue }
    }
}

extension Color {
    /// This colour with a share of another over it, as one solid colour.
    func under(_ other: Color, _ share: CGFloat) -> Color {
        var a: (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0), b = a
        guard UIColor(self).getRed(&a.0, green: &a.1, blue: &a.2, alpha: &a.3),
              UIColor(other).getRed(&b.0, green: &b.1, blue: &b.2, alpha: &b.3) else { return self }
        return Color(red: a.0 + (b.0 - a.0) * share, green: a.1 + (b.1 - a.1) * share, blue: a.2 + (b.2 - a.2) * share)
    }
}

/// The phone's own volume, as its side buttons change it. Apple's slider:
/// apps can't set the volume any other way. The Simulator shows none.
struct SystemVolume: View {
    @Environment(\.playerInk) private var ink
    @Environment(\.theme) private var theme
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "speaker.fill").font(.caption)
            Slider(ink: UIColor(ink), knob: !theme.calmPlayer && !theme.coverEdges).id(theme.calmPlayer).frame(height: 30)
            Image(systemName: "speaker.wave.3.fill").font(.caption)
        }
        .foregroundStyle(ink.opacity(0.7))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("systemVolume")
    }

    private struct Slider: UIViewRepresentable {
        let ink: UIColor
        let knob: Bool

        /// Apple's view puts its slider at the top of its room, above the
        /// middle of the speakers beside it.
        private final class Centred: MPVolumeView {
            override func volumeSliderRect(forBounds bounds: CGRect) -> CGRect {
                let usual = super.volumeSliderRect(forBounds: bounds)
                return CGRect(x: bounds.minX, y: bounds.midY - usual.height / 2, width: bounds.width, height: usual.height)
            }
        }

        func makeUIView(context: Context) -> MPVolumeView {
            let view = Centred()
            return view
        }
        func updateUIView(_ view: MPVolumeView, context: Context) {
            guard view.tintColor != ink || view.volumeThumbImage(for: .normal) == nil else { return }
            view.tintColor = ink
            view.setVolumeThumbImage(Self.thumb(knob ? ink : .clear), for: .normal)
        }
        func sizeThatFits(_ proposal: ProposedViewSize, uiView: MPVolumeView, context: Context) -> CGSize? {
            CGSize(width: proposal.width ?? 200, height: 30)
        }

        /// A small dot, as on the song position.
        private static func thumb(_ ink: UIColor) -> UIImage {
            UIGraphicsImageRenderer(size: CGSize(width: 14, height: 14)).image { context in
                ink.setFill()
                context.cgContext.fillEllipse(in: CGRect(x: 0, y: 0, width: 14, height: 14))
            }
        }
    }
}

/// The cover standing on a shiny floor (`reflection`).
struct Reflected: ViewModifier {
    let on: Bool
    let url: String?
    let radius: CGFloat
    /// How far down it shows, for the room under the cover.
    static let depth: CGFloat = 40

    func body(content: Content) -> some View {
        content.overlay {
            if on {
                GeometryReader { geo in
                    Cover(url: url, radius: radius)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .scaleEffect(y: -1)
                        .mask(LinearGradient(stops: [.init(color: .black.opacity(0.4), location: 0),
                                                     .init(color: .clear, location: min(1, Self.depth / max(1, geo.size.height)))],
                                             startPoint: .top, endPoint: .bottom))
                        .offset(y: geo.size.height + 2)
                }
                .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
    }
}

/// The app's own mark as a button (`PlayButtonStyle.mark`): the icon's ring,
/// face and soft triangle, in any colour.
struct MarkFace: View {
    let colour: Color
    var pause = false
    var waits = false
    /// No shine: on a page that is plain colour too.
    var flat = false
    private static let sign = Color(red: 0.047, green: 0.059, blue: 0.051)

    var body: some View {
        GeometryReader { room in
            let side = min(room.size.width, room.size.height), unit = side / 814
            ZStack {
                if !flat { Circle().fill(colour.under(.black, 0.3)) }
                Circle().fill(LinearGradient(stops: [.init(color: colour.under(.white, flat ? 0 : 0.34), location: 0), .init(color: colour, location: 0.6)], startPoint: .top, endPoint: .bottom))
                    .padding(flat ? 14 * unit : 50 * unit)
                if waits {
                    ProgressView().tint(Self.sign).scaleEffect(side > 60 ? 1.3 : 0.9)
                } else if pause {
                    HStack(spacing: 84 * unit) {
                        ForEach(0..<2, id: \.self) { _ in RoundedRectangle(cornerRadius: 36 * unit, style: .continuous).fill(Self.sign).frame(width: 92 * unit, height: 306 * unit) }
                    }
                } else {
                    MarkTriangle().fill(Self.sign)
                    MarkTriangle().stroke(Self.sign, style: StrokeStyle(lineWidth: 64 * unit, lineJoin: .round))
                }
            }
            .frame(width: side, height: side)
            .position(x: room.size.width / 2, y: room.size.height / 2)
        }
    }
}

/// As in the icon's drawing (tools/icon_art.py), whose button is 814 wide.
private struct MarkTriangle: Shape {
    func path(in rect: CGRect) -> Path {
        let unit = rect.width / 814
        var path = Path()
        path.move(to: CGPoint(x: 309 * unit, y: 272 * unit))
        path.addLine(to: CGPoint(x: 309 * unit, y: 542 * unit))
        path.addLine(to: CGPoint(x: 553 * unit, y: 407 * unit))
        path.closeSubpath()
        return path
    }
}

/// A small record with a coloured label, for the play button (`PlayButtonStyle.record`).
struct RecordFace: View {
    let label: Color
    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            ZStack {
                Circle().fill(Color(white: 0.07))
                ForEach([0.94, 0.82, 0.7], id: \.self) { part in
                    Circle().strokeBorder(.white.opacity(0.16), lineWidth: max(0.5, side / 90)).frame(width: side * part, height: side * part)
                }
                Circle().fill(label).frame(width: side * 0.52, height: side * 0.52)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        // Seen on a black page too.
        .overlay(Circle().strokeBorder(.white.opacity(0.14), lineWidth: 1))
    }
}

/// A brushed metal button face (`PlayButtonStyle.metal`).
struct MetalFace: View {
    var body: some View {
        Circle().fill(LinearGradient(colors: [Color(white: 0.98), Color(white: 0.78), Color(white: 0.66)], startPoint: .top, endPoint: .bottom))
            .overlay { Circle().strokeBorder(LinearGradient(colors: [.white, Color(white: 0.45)], startPoint: .top, endPoint: .bottom), lineWidth: 1.5) }
            .shadow(color: .black.opacity(0.4), radius: 4, y: 2)
    }
    static let ink = Color(white: 0.16)
}

/// The pale display a desktop player shows the song in (`display`).
struct DisplayFace: ViewModifier {
    static let ink = Color(red: 0.13, green: 0.15, blue: 0.1)

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        content
            .foregroundStyle(Self.ink)
            .environment(\.playerInk, Self.ink)
            .background(LinearGradient(colors: [Color(red: 0.93, green: 0.94, blue: 0.85), Color(red: 0.84, green: 0.87, blue: 0.74)],
                                       startPoint: .top, endPoint: .bottom), in: shape)
            .overlay { shape.strokeBorder(.black.opacity(0.35), lineWidth: 1) }
    }
}
