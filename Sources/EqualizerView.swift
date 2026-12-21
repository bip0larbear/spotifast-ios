import SwiftUI

/// Ten bands and a few presets, like the PC app's equalizer.
struct EqualizerView: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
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
                            Slider(value: Binding(get: { model.eqGains[band] }, set: { value in
                                var next = model.eqGains
                                next[band] = value.rounded()
                                model.setEQ(next)
                            }), in: -12...12)
                            .tint(theme.switchOn)
                            .frame(width: length)
                            .rotationEffect(.degrees(-90))
                            .frame(width: 30, height: length)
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
        .navigationTitle("Equalizer")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Color.sheetDark, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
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
