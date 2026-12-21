import SwiftUI

/// The drawn part of the seek bar, in the theme's style. Touch handling stays
/// in `ScrubBar`; this only draws.
struct SeekTrack: View {
    let style: SeekBarStyle
    let fraction: Double
    let width: CGFloat
    let dragging: Bool
    let loading: Bool
    /// The song's real waveform (100 bars, 0–255), or nil until measured.
    let bars: [UInt8]?
    let accent: Color

    var body: some View {
        let x = width * fraction
        ZStack(alignment: .leading) {
            switch style {
            case .line:
                Capsule().fill(.white.opacity(0.25)).frame(height: dragging ? 6 : 4)
                    .overlay { LoadingSweep(active: loading).clipShape(Capsule()) }
                Capsule().fill(.white).frame(width: x, height: dragging ? 6 : 4)
                Circle().fill(.white)
                    .frame(width: dragging ? 18 : 12, height: dragging ? 18 : 12)
                    .offset(x: x - (dragging ? 9 : 6))
            case .wave:
                WaveBars(bars: bars, fraction: fraction, accent: accent, loading: loading)
                    .frame(height: dragging ? 40 : 34)
                if dragging {
                    Capsule().fill(.white).frame(width: 2, height: 42).offset(x: x - 1)
                }
            case .blocks:
                Segments(count: 28, fraction: fraction, accent: accent, round: false, loading: loading)
                    .frame(height: dragging ? 14 : 10)
            case .dots:
                Segments(count: 22, fraction: fraction, accent: accent, round: true, loading: loading)
                    .frame(height: dragging ? 14 : 11)
            }
        }
        .animation(.easeOut(duration: 0.12), value: dragging)
    }
}

/// The waveform: real loudness bars once measured, low flat bars until then.
struct WaveBars: View {
    let bars: [UInt8]?
    let fraction: Double
    let accent: Color
    let loading: Bool

    var body: some View {
        GeometryReader { geo in
            let count = 64
            let gap: CGFloat = 1.5
            let barWidth = max(1, (geo.size.width - gap * CGFloat(count - 1)) / CGFloat(count))
            let shape = HStack(alignment: .center, spacing: gap) {
                ForEach(0..<count, id: \.self) { i in
                    RoundedRectangle(cornerRadius: barWidth / 2)
                        .frame(width: barWidth, height: max(3, geo.size.height * height(i, of: count)))
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            ZStack(alignment: .leading) {
                Color.white.opacity(0.32)
                accent.frame(width: geo.size.width * fraction)
                // The glow only lights the bars, not the gaps between them.
                LoadingSweep(active: loading)
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .leading)
            .mask(shape)
        }
    }

    /// Bar `i` of `count`, from the 100 measured bars (the loudest of the ones it covers).
    private func height(_ i: Int, of count: Int) -> CGFloat {
        guard let bars, bars.count > 0 else { return 0.18 }
        let from = i * bars.count / count
        let to = max(from + 1, (i + 1) * bars.count / count)
        let peak = bars[from..<min(to, bars.count)].max() ?? 0
        return CGFloat(peak) / 255
    }
}

/// A row of squares or beads that light up as the song plays.
struct Segments: View {
    let count: Int
    let fraction: Double
    let accent: Color
    let round: Bool
    let loading: Bool

    var body: some View {
        GeometryReader { geo in
            let gap: CGFloat = round ? 4 : 3
            let size = (geo.size.width - gap * CGFloat(count - 1)) / CGFloat(count)
            HStack(spacing: gap) {
                ForEach(0..<count, id: \.self) { i in
                    let on = (Double(i) + 0.5) / Double(count) <= fraction
                    let fill = on ? accent : Color.white.opacity(0.22)
                    if round {
                        Circle().fill(fill).frame(width: min(size, geo.size.height), height: min(size, geo.size.height))
                            .frame(width: size)
                    } else {
                        Rectangle().fill(fill).frame(width: size, height: geo.size.height)
                    }
                }
            }
            .frame(height: geo.size.height)
            .overlay { LoadingSweep(active: loading).mask(Rectangle()) }
        }
    }
}

/// Spotify-style "it's loading" feedback: a soft white glow sweeping across,
/// over and over, for as long as the song loads. A slow pulse with Reduce Motion.
struct LoadingSweep: View {
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if active {
            TimelineView(.animation) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                GeometryReader { geo in
                    if reduceMotion {
                        Color.white.opacity(0.15 + 0.15 * sin(t * 3))
                    } else {
                        let phase = (t.truncatingRemainder(dividingBy: 1.1)) / 1.1
                        let band = max(60, geo.size.width * 0.35)
                        LinearGradient(colors: [.white.opacity(0), .white.opacity(0.85), .white.opacity(0)],
                                       startPoint: .leading, endPoint: .trailing)
                            .frame(width: band)
                            .offset(x: -band + (geo.size.width + band) * phase)
                    }
                }
            }
            .blendMode(.plusLighter)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .transition(.opacity)
        }
    }
}
