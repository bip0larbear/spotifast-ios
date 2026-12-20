import SwiftUI

/// Ten bands and a few presets, like the PC app's equalizer.
struct EqualizerView: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: AppModel
    private let labels = ["32", "64", "125", "250", "500", "1k", "2k", "4k", "8k", "16k"]

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(AppModel.eqPresets, id: \.name) { preset in
                            Chip(title: preset.name, on: preset.gains == model.eqGains) { model.setEQ(preset.gains) }
                        }
                    }
                    .padding(.horizontal, 16)
                }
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
                            .frame(width: 190)
                            .rotationEffect(.degrees(-90))
                            .frame(width: 30, height: 190)
                            Text(labels[band]).font(.caption2).foregroundStyle(theme.dim)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(.horizontal, 8)
                Spacer(minLength: 0)
            }
            .padding(.top, 12)
            .background(theme.background)
            .navigationTitle("Equalizer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}
