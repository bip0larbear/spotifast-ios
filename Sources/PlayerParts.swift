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

/// Every other row a shade darker, as in a desktop library (`stripes`).
struct Striped: ViewModifier {
    @Environment(\.theme) private var theme
    let row: Int

    func body(content: Content) -> some View {
        if theme.stripes, row % 2 == 1 {
            let ground = theme.background.under(theme.tile, 0.55)
            content.background(ground).environment(\.rowGround, ground)
        } else {
            content
        }
    }
}

/// The phone's own volume, as its side buttons change it. Apple's slider:
/// apps can't set the volume any other way. The Simulator shows none.
struct SystemVolume: View {
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "speaker.fill").font(.caption)
            Slider().frame(height: 30)
            Image(systemName: "speaker.wave.3.fill").font(.caption)
        }
        .foregroundStyle(.white.opacity(0.7))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("systemVolume")
    }

    private struct Slider: UIViewRepresentable {
        func makeUIView(context: Context) -> MPVolumeView {
            let view = MPVolumeView()
            view.tintColor = .white
            view.setVolumeThumbImage(Self.thumb, for: .normal)
            return view
        }
        func updateUIView(_ view: MPVolumeView, context: Context) {}
        func sizeThatFits(_ proposal: ProposedViewSize, uiView: MPVolumeView, context: Context) -> CGSize? {
            CGSize(width: proposal.width ?? 200, height: 30)
        }

        /// A small white dot, as on the song position.
        private static let thumb: UIImage = UIGraphicsImageRenderer(size: CGSize(width: 14, height: 14)).image { context in
            UIColor.white.setFill()
            context.cgContext.fillEllipse(in: CGRect(x: 0, y: 0, width: 14, height: 14))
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
