import SwiftUI

/// Ten bands and a few presets, like the PC app's equalizer.
struct EqualizerView: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @State private var dragging = false
    private let labels = ["32", "64", "125", "250", "500", "1k", "2k", "4k", "8k", "16k"]

    var body: some View {
        GeometryReader { geo in
            // The presets wrap onto lines (none cut off at an edge), and the
            // sliders take all the height left, so the page has no blank half.
            let chipsHeight: CGFloat = 96
            let length = max(140, geo.size.height - chipsHeight - 80)
            VStack(spacing: 16) {
                FlowLayout(spacing: 8) {
                    ForEach(AppModel.eqPresets, id: \.name) { preset in
                        Chip(title: preset.name, on: preset.gains == model.eqGains) { model.setEQ(preset.gains) }
                    }
                }
                .padding(.horizontal, 16)
                .frame(width: geo.size.width, height: chipsHeight, alignment: .topLeading)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("eqPresets")
                HStack(alignment: .top, spacing: 0) {
                    ForEach(0..<10, id: \.self) { band in
                        VStack(spacing: 6) {
                            Text(String(format: "%+.0f", model.eqGains[band])).font(.caption2.monospacedDigit()).foregroundStyle(theme.dim)
                            VerticalBand(value: Binding(get: { model.eqGains[band] }, set: { value in
                                var next = model.eqGains
                                next[band] = value.rounded()
                                if next != model.eqGains { model.setEQ(next) }
                            }), range: -12...12, tint: theme.switchOn, length: length, dragging: $dragging)
                            .accessibilityLabel("\(labels[band]) hertz")
                            Text(labels[band]).font(.caption2).foregroundStyle(theme.dim)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .frame(width: geo.size.width - 16)
                .clipped()
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("eqBands")
            }
            .padding(.top, 12)
            .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
        }
        .background(Color.sheetDark.ignoresSafeArea())
        // A band being dragged down must never pull the sheet down with it.
        .interactiveDismissDisabled(dragging)
        .navigationTitle("Equalizer")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Color.sheetDark, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
    }
}

/// An up-and-down slider you can grab anywhere along its length. The system
/// slider turned on its side moves only from its knob, so a drag that started
/// elsewhere on the band pulled the whole sheet down instead.
struct VerticalBand: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let tint: Color
    let length: CGFloat
    @Binding var dragging: Bool
    let knob: CGFloat = 28

    var body: some View {
        GeometryReader { g in
            let h = g.size.height
            let span = range.upperBound - range.lowerBound
            let frac = (min(max(value, range.lowerBound), range.upperBound) - range.lowerBound) / span
            let y = knob / 2 + (h - knob) * (1 - frac)
            ZStack(alignment: .top) {
                Capsule().fill(Color.white.opacity(0.18)).frame(width: 4, height: h)
                Capsule().fill(tint).frame(width: 4, height: max(0, h - y)).offset(y: y)
                Circle().fill(.white).frame(width: knob, height: knob)
                    .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                    .offset(y: y - knob / 2)
            }
            .frame(width: g.size.width, height: h)
            .contentShape(Rectangle())
            .highPriorityGesture(DragGesture(minimumDistance: 0)
                .onChanged { drag in
                    if !dragging { dragging = true }
                    let f = 1 - (drag.location.y - knob / 2) / max(1, h - knob)
                    value = range.lowerBound + min(1, max(0, f)) * span
                }
                .onEnded { _ in dragging = false })
        }
        .frame(width: 30, height: length)
        .accessibilityRepresentation {
            Slider(value: $value, in: range, step: 1)
        }
    }
}

/// Lays its items out left to right, starting a new line when one is full.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews)
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(0, rows.count - 1))
        return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews) {
            var x = bounds.minX
            for index in row.items {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row { var items: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(width: CGFloat, _ subviews: Subviews) -> [Row] {
        var rows: [Row] = [Row()]
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            if !rows[rows.count - 1].items.isEmpty, rows[rows.count - 1].width + spacing + size.width > width {
                rows.append(Row())
            }
            var row = rows[rows.count - 1]
            row.width += (row.items.isEmpty ? 0 : spacing) + size.width
            row.height = max(row.height, size.height)
            row.items.append(index)
            rows[rows.count - 1] = row
        }
        return rows
    }
}
