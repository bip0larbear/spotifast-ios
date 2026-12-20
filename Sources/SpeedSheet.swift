import SwiftUI

/// The speed sheet: slider, presets, reverb. A standard iOS sheet.
struct SpeedSheet: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: AppModel
    @State private var naming = false
    @State private var newName = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(spacing: 6) {
                        Text(speedText + "×")
                            .font(.system(size: 56, weight: .bold)).monospacedDigit()
                            .frame(maxWidth: .infinity)
                        HStack(spacing: 10) {
                            Text("0.25×").font(.footnote).foregroundStyle(theme.dim)
                            Slider(value: Binding(get: { model.speed }, set: { model.setSpeed($0) }), in: 0.25...2, step: 0.05)
                                .tint(.white)
                            Text("2×").font(.footnote).foregroundStyle(theme.dim)
                        }
                    }
                    .listRowBackground(Color.clear)
                }
                Section {
                    ForEach(model.presets) { preset in
                        Button { model.apply(preset) } label: {
                            HStack {
                                Text(preset.name)
                                Spacer()
                                Text(String(format: "%g×", preset.speed)).foregroundStyle(theme.dim)
                                Image(systemName: "checkmark").foregroundStyle(theme.link)
                                    .opacity(isOn(preset) ? 1 : 0)
                            }
                        }
                        .foregroundStyle(theme.text)
                        .swipeActions {
                            if !SpeedPreset.builtIn.contains(preset) {
                                Button("Delete", role: .destructive) { model.deleteCustomPreset(preset) }
                            }
                        }
                    }
                    .onMove { model.movePreset(from: $0, to: $1) }
                    Button("Save as preset…") { newName = ""; naming = true }
                        .foregroundStyle(theme.link)
                } footer: {
                    Text("Pitch changes with speed.")
                }
                Section {
                    Toggle("Reverb", isOn: Binding(get: { model.reverb }, set: { model.setReverb($0) }))
                        .tint(theme.switchOn)
                } footer: {
                    Text(model.title.isEmpty ? "One speed for every song. Turn on per-song speed in Settings to change that."
                         : "Applies to every song. Turn on per-song speed in Settings to let \(model.title) keep its own.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color(red: 0.11, green: 0.11, blue: 0.118))
            .navigationTitle("Playback speed")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { EditButton() }
                ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() }.fontWeight(.semibold) }
            }
            .alert("Save as preset", isPresented: $naming) {
                TextField("Name", text: $newName)
                Button("Save") { model.saveCurrentAsPreset(named: newName) }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Saves \(speedText)× with reverb \(model.reverb ? "on" : "off").")
            }
        }
        .presentationDetents([.large])
        .preferredColorScheme(.dark)
    }

    private var speedText: String {
        String(format: "%.2f", model.speed).replacingOccurrences(of: #"0$"#, with: "", options: .regularExpression)
    }

    private func isOn(_ preset: SpeedPreset) -> Bool {
        abs(preset.speed - model.speed) < 0.001 && preset.reverb == model.reverb
    }
}
