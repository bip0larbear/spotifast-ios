import SwiftUI

/// How a theme shows a Canvas. Only Spotify has them, so every other look is
/// made up in the theme's own manner. It follows from the theme's parts, so
/// themes made in the editor get a fitting one too.
enum CanvasLook: String, CaseIterable {
    /// Spotify: the video everywhere, nearly black behind the controls.
    case spotify
    /// An upload page: the video in the art card, the title on its strips at
    /// the top, the waveform along the bottom.
    case card
    /// A modern phone player: the video melts into its cover's own blurred
    /// colours; left alone, a glass bar floats over it.
    case melt
    /// A desktop library: the controls on a frosted panel, and left alone the
    /// little display with the title in the middle and both times.
    case panel
    /// A zine: hard black slabs with a white rule, nothing faded.
    case slab
    /// A stage: the edges fall away into the theme's own dark, the title
    /// centred at the front.
    case stage

    /// The controls stand on something of their own, not on the video.
    var hasOwnGround: Bool { self == .melt || self == .panel }
}

extension Theme {
    var canvasLook: CanvasLook {
        if chrome == .uploadPage { return .card }
        if glass { return artBlur ? .melt : .panel }
        if fontDesign == .monospaced || seekBar == .blocks { return .slab }
        if layout == .fullArt { return .stage }
        return .spotify
    }
}

/// What darkens a Canvas so the text on it reads, in the theme's manner.
struct CanvasShade: View {
    let look: CanvasLook
    /// The theme's own dark.
    let base: Color
    let idle: Bool

    var body: some View {
        ZStack {
            LinearGradient(stops: full, startPoint: .top, endPoint: .bottom).opacity(idle ? 0 : 1)
            LinearGradient(stops: alone, startPoint: .top, endPoint: .bottom).opacity(idle ? 1 : 0)
            if look == .stage {
                GeometryReader { geo in
                    RadialGradient(colors: [.clear, base.opacity(0.75)], center: .init(x: 0.5, y: 0.4),
                                   startRadius: geo.size.width * 0.35, endRadius: geo.size.height * 0.62)
                }
            }
        }
        .allowsHitTesting(false)
    }

    private func stops(_ parts: (Double, CGFloat)...) -> [Gradient.Stop] {
        parts.map { .init(color: (look == .stage ? base : .black).opacity($0.0), location: $0.1) }
    }

    /// With the controls showing.
    private var full: [Gradient.Stop] {
        switch look {
        case .spotify: stops((0.3, 0), (0, 0.13), (0, 0.38), (0.6, 0.56), (0.88, 0.72), (0.96, 1))
        case .stage: stops((0.45, 0), (0, 0.16), (0, 0.38), (0.65, 0.56), (0.92, 0.72), (1, 1))
        case .card: stops((0.25, 0), (0, 0.2), (0, 0.45), (0.45, 0.62), (0.68, 0.74), (0.8, 1))
        case .melt, .panel: stops((0.35, 0), (0, 0.14), (0, 1))
        case .slab: stops((0, 0), (0, 1))
        }
    }

    /// Left alone.
    private var alone: [Gradient.Stop] {
        switch look {
        case .spotify: stops((0.3, 0), (0, 0.13), (0, 0.72), (0.75, 1))
        case .stage: stops((0.45, 0), (0, 0.16), (0, 0.6), (0.92, 1))
        case .card: stops((0.25, 0), (0, 0.2), (0, 0.84), (0.55, 1))
        case .melt, .panel: stops((0.35, 0), (0, 0.14), (0, 1))
        case .slab: stops((0, 0), (0, 1))
        }
    }
}

/// The ground the controls stand on over a Canvas, on looks that have one.
struct CanvasGround: ViewModifier {
    let look: CanvasLook?

    func body(content: Content) -> some View {
        switch look {
        case .panel:
            let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
            content.padding(.horizontal, -6).padding(.bottom, 12)
                .background(.black.opacity(0.45), in: shape)
                .surface(true, .clear, in: shape)
                .overlay { shape.strokeBorder(.white.opacity(0.14), lineWidth: 1) }
                .padding(.horizontal, 10)
        case .slab:
            // On past the foot of the page, so no video shows under it.
            content.padding(.bottom, 8)
                .background(alignment: .top) { CanvasSlab(ruleOnTop: true).padding(.bottom, -400) }
        default: content
        }
    }
}

/// A flat black block with a white rule along the edge facing the video.
struct CanvasSlab: View {
    let ruleOnTop: Bool
    var body: some View {
        Color.black.overlay(alignment: ruleOnTop ? .top : .bottom) { Color.white.frame(height: 2) }
    }
}

/// How long Now Playing is left alone before its buttons make room for the Canvas.
enum CanvasRest {
    static let key = "canvasIdleAfter"
    /// Seconds; 0 is never.
    static let choices = [8, 30, 60, 0]
    static let usual = 30

    static func name(_ seconds: Int) -> String {
        seconds == 0 ? "Never" : seconds == 60 ? "After 1 minute" : "After \(seconds) seconds"
    }

    static func isDue(alone: TimeInterval, after seconds: Int) -> Bool { seconds > 0 && alone > Double(seconds) }
}

/// All that stays over a Canvas left alone, besides the top bar.
struct CanvasIdle<Like: View>: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @ViewBuilder let like: Like

    /// The line being sung stays, for following along without a touch.
    private func lyric(centered: Bool = false, strips: Bool = false) -> some View {
        LiveLyricLine(clock: model.clock, centered: centered, strips: strips)
            .shadow(color: .black.opacity(strips ? 0 : 0.5), radius: 5, y: 1)
    }

    var body: some View {
        switch theme.canvasLook {
        case .spotify:
            VStack(spacing: 12) {
                lyric()
                HStack(spacing: 12) { cover(4); names(); Spacer(minLength: 8); like }
                IdleSeek(clock: model.clock)
            }
            .padding(.horizontal, 24).padding(.top, 20).padding(.bottom, 16)
        case .card:
            VStack(alignment: .leading, spacing: 6) {
                lyric(strips: true)
                // On its strips, unless they are already at the top.
                if theme.titleSpot != .top {
                    Text(model.title).font(theme.title(.title3, .title3)).titled(theme).lineLimit(1).tagged(true)
                    Text(model.artist).font(.subheadline).lineLimit(1).tagged(true)
                }
                HStack(spacing: 10) { IdleSeek(clock: model.clock); like }
            }
            .padding(.leading, 22).padding(.trailing, 14).padding(.top, 20).padding(.bottom, 14)
        case .melt:
            let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
            VStack(spacing: 8) {
                lyric()
                HStack(spacing: 12) {
                    cover(10); names(); Spacer(minLength: 4); like
                    Button { model.togglePause() } label: {
                        Image(systemName: model.audible ? "pause.fill" : "play.fill").font(.title2).hitTarget()
                    }
                    .buttonStyle(CleanTapStyle(pressedOpacity: 1))
                    .accessibilityLabel(model.audible ? "Pause" : "Play").accessibilityIdentifier("playPause")
                }
                IdleSeek(clock: model.clock)
            }
            .padding(.horizontal, 12).padding(.top, 10).padding(.bottom, 12)
            .background(.black.opacity(0.25), in: shape)
            .surface(true, .clear, in: shape)
            .padding(.horizontal, 12).padding(.bottom, 8)
        case .panel:
            let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
            VStack(spacing: 5) {
                lyric(centered: true).padding(.horizontal, -24).padding(.bottom, 4)
                LapsTogether { VStack(spacing: 5) {
                    SongLine(model.title, font: theme.title(.headline, .headline, .semibold)).textCase(theme.titleCase).fontDesign(theme.titleDesign).fontWidth(theme.titleWidth)
                    SongLine(model.artist, font: .subheadline).foregroundStyle(.white.opacity(0.75))
                } }
                IdleTimes(clock: model.clock)
            }
            .padding(.horizontal, 44)
            .frame(maxWidth: .infinity)
            .overlay(alignment: .topTrailing) { like.offset(x: 6, y: -6) }
            .padding(.horizontal, 8).padding(.vertical, 12)
            .background(.black.opacity(0.4), in: shape)
            .surface(true, .clear, in: shape)
            .overlay { shape.strokeBorder(.white.opacity(0.18), lineWidth: 1) }
            .padding(.horizontal, 16).padding(.bottom, 10)
        case .slab:
            VStack(spacing: 10) {
                lyric()
                HStack(spacing: 12) { names(upper: true); Spacer(minLength: 8); like }
                IdleSeek(clock: model.clock)
            }
            .padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 14)
            .background { CanvasSlab(ruleOnTop: true).ignoresSafeArea(edges: .bottom) }
        case .stage:
            VStack(spacing: 6) {
                lyric(centered: true).padding(.bottom, 8)
                Text(model.title).font(theme.title(.title, .title1)).titled(theme).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.7)
                Text(model.artist).font(.body).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
                HStack(spacing: 12) { IdleSeek(clock: model.clock); like }.padding(.top, 8)
            }
            .padding(.horizontal, 28).padding(.top, 24).padding(.bottom, 16)
        }
    }

    private func cover(_ radius: CGFloat) -> some View {
        Cover(url: model.coverUrl, radius: radius).frame(width: 46, height: 46)
    }

    private func names(upper: Bool = false) -> some View {
        LapsTogether { VStack(alignment: .leading, spacing: 2) {
            SongLine(model.title, font: theme.title(.headline, .headline, .semibold))
                .textCase(upper ? .uppercase : theme.titleCase).fontDesign(theme.titleDesign).fontWidth(theme.titleWidth)
            SongLine(model.artist, font: .subheadline).foregroundStyle(.white.opacity(0.72))
        } }
    }
}

/// The song's position with nothing to grab, in the theme's own seek bar.
struct IdleSeek: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @ObservedObject var clock: PlaybackClock

    var body: some View {
        let fraction = min(1, max(0, clock.ms / max(1, model.durationMs)))
        Group {
            switch theme.seekBar {
            case .wave: WaveBars(bars: model.waveform, fraction: fraction, accent: theme.switchOn, loading: model.loading).frame(height: 22)
            case .mirror: WaveBars(bars: model.waveform, fraction: fraction, accent: theme.switchOn, loading: model.loading, anchor: .bottom, count: 80).frame(height: 30)
            case .blocks: Segments(count: 28, fraction: fraction, accent: theme.switchOn, round: false, loading: model.loading).frame(height: 6)
            case .dots: Segments(count: 22, fraction: fraction, accent: theme.switchOn, round: true, loading: model.loading).frame(height: 8)
            case .line, .arc:
                MiniProgress(clock: clock, ink: .white).padding(.horizontal, -8)
                    .background { Capsule().fill(.white.opacity(0.3)) }
            }
        }
        .accessibilityHidden(true)
    }
}

/// The desktop library's little display: time so far, the line, the length.
private struct IdleTimes: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var clock: PlaybackClock

    var body: some View {
        HStack(spacing: 8) {
            Text(Int(clock.ms).clock)
            IdleSeek(clock: clock)
            Text(Int(model.durationMs).clock)
        }
        .font(.caption).monospacedDigit().foregroundStyle(.white.opacity(0.75))
    }
}

/// The saved mark of the song playing, for Now Playing and the mini player.
/// Until it's known (Spotify can't be asked right now), a dotted ring: a plus
/// or an empty heart would say "not saved".
struct LikeIcon: View {
    let liked: Bool?
    let mark: LikeMark

    static func symbol(_ liked: Bool?, mark: LikeMark) -> String {
        switch liked {
        case true?: mark.symbol(true)
        case false?: mark.symbol(false)
        case nil: "circle.dotted"
        }
    }

    static func label(_ liked: Bool?, saved: String, unsaved: String) -> String {
        switch liked {
        case true?: saved
        case false?: unsaved
        case nil: "Not known yet whether it's in Liked Songs"
        }
    }

    var body: some View { Image(systemName: Self.symbol(liked, mark: mark)).opacity(liked == nil ? 0.6 : 1) }
}
