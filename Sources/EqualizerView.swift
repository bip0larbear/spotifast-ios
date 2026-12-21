import SwiftUI

/// Ten bands and a few presets, like the PC app's equalizer.
struct EqualizerView: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    private let labels = ["32", "64", "125", "250", "500", "1k", "2k", "4k", "8k", "16k"]

    var body: some View {
        GeometryReader { geo in
            // Sliders as tall as the room allows, so there's no blank half page.
            let length = max(140, min(320, geo.size.height - 120))
            VStack(spacing: 16) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(AppModel.eqPresets, id: \.name) { preset in
                            Chip(title: preset.name, on: preset.gains == model.eqGains) { model.setEQ(preset.gains) }
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .frame(width: geo.size.width)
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
