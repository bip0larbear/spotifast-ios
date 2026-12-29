import SwiftUI

/// The speed sheet: slider, presets, reverb. A standard iOS sheet.
struct SpeedSheet: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: AppModel
    @State private var naming = false
    @State private var newName = ""
    @State private var editing = false
    @State private var showEqualizer = false
    @State private var showPart = false
    @State private var showTrim = false

    /// A big round − or + that changes the speed by 0.05.
    private func step(_ by: Double, _ symbol: String) -> some View {
        Button {
            model.setSpeed(min(2, max(0.25, ((model.speed + by) * 20).rounded() / 20)))
        } label: {
            Image(systemName: symbol)
                .font(.title2.weight(.bold))
                .frame(width: 56, height: 56)
                .background(Color.white.opacity(0.12), in: Circle())
        }
        .buttonStyle(CleanTapStyle(pressedOpacity: 1))
        .disabled(by < 0 ? model.speed <= 0.25 : model.speed >= 2)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(spacing: 10) {
                        HStack {
                            step(-0.05, "minus")
                            Text(speedText + "×")
                                .font(.system(size: 56, weight: .bold)).monospacedDigit()
                                .frame(maxWidth: .infinity)
                                .contentTransition(.numericText())
                                .animation(.snappy, value: model.speed)
                            step(0.05, "plus")
                        }
                        SpeedFinish(clock: model.clock)
                        SpeedPicks()
                        HStack(spacing: 10) {
                            Image(systemName: "tortoise.fill").font(.footnote).foregroundStyle(theme.dim).accessibilityHidden(true)
                            Slider(value: Binding(get: { model.speed }, set: { model.setSpeed($0) }), in: 0.25...2, step: 0.05)
                                .accessibilityLabel("Speed").accessibilityValue(speedText + "×")
                                .accessibilityIdentifier("speedSlider")
                                .tint(.white)
                            Image(systemName: "hare.fill").font(.footnote).foregroundStyle(theme.dim).accessibilityHidden(true)
                        }
                    }
                    .listRowBackground(Color.clear)
                }
                Section {
                    if model.presets.count > 1 {
                        GestureHint(key: "presets", text: "Touch and hold ≡ to reorder your presets. Swipe left on one to delete it.")
                            .listRowBackground(Color.clear)
                    }
                    ForEach(model.presets) { preset in
                        Button { model.apply(preset) } label: {
                            HStack {
                                Text(preset.name)
                                Spacer()
                                Text(String(format: "%.2f", preset.speed).replacingOccurrences(of: #"0$"#, with: "", options: .regularExpression) + "×").foregroundStyle(theme.dim)
                                Image(systemName: "checkmark").accessibilityHidden(true).foregroundStyle(theme.link)
                                    .opacity(isOn(preset) ? 1 : 0)
                                if model.presets.count > 1 { DragHandle(color: theme.dim) }
                            }
                        }
                        .foregroundStyle(theme.text)
                        .accessibilityAddTraits(isOn(preset) ? .isSelected : [])
                        .swipeActions {
                            Button("Delete", role: .destructive) { model.deleteCustomPreset(preset) }
                        }
                    }
                    .onMove { model.movePreset(from: $0, to: $1) }
                    .onDelete { offsets in offsets.map { model.presets[$0] }.forEach(model.deleteCustomPreset) }
                    if model.presets.isEmpty {
                        Text("No presets yet. Set a speed, then save it here.").foregroundStyle(theme.dim)
                    }
                    Button("Save as preset…") { newName = ""; naming = true }
                        .foregroundStyle(theme.link)
                } footer: {
                    Text("Pitch changes with speed.")
                }
                Section {
                    Toggle("Reverb", isOn: Binding(get: { model.reverb }, set: { model.setReverb($0) }))
                        .tint(theme.switchOn)
                    Toggle("Save speed for this song", isOn: Binding(get: { model.songKeepsSpeed }, set: { model.setSongKeepsSpeed($0) }))
                        .disabled(model.title.isEmpty)
                        .tint(theme.switchOn)
                    // Buttons, not links: in a list, iOS's links open on a swipe too.
                    SettingsRow(title: "Equalizer", icon: "slider.vertical.3") { showEqualizer = true }
                    // Another device's song can't be looped from here.
                    if !model.mirroring, SongPart.fits(model.durationMs) {
                        SettingsRow(title: "Repeat a part", icon: "repeat") { showPart = true }
                            .accessibilityIdentifier("repeatPart")
                        // Says why a song starts late or stops early.
                        SettingsRow(title: "Start and end", icon: "timer",
                                    detail: model.trim.map { "\(Int($0.from).clock) – \(Int($0.to ?? model.durationMs).clock)" } ?? "") { showTrim = true }
                        .accessibilityIdentifier("songTrim")
                    }
                } footer: {
                    Text(model.perSongSpeed ? "Every song remembers its own speed (Remember speed for each song is on in Settings)."
                         : model.title.isEmpty ? "Everything plays at this speed."
                         : (model.songKeepsSpeed ? "\(model.title) always plays at this speed. Other songs use the speed you last picked." : "Everything plays at this speed. Turn on Save speed for this song to give \(model.title) its own."))
                }
            }
            .environment(\.editMode, .constant(editing ? .active : .inactive))
            .navigationDestination(isPresented: $showEqualizer) { EqualizerView().cleanBack() }
            .navigationDestination(isPresented: $showPart) { PartPage(clock: model.clock).cleanBack() }
            .navigationDestination(isPresented: $showTrim) { TrimPage(clock: model.clock).cleanBack() }
            .scrollContentBackground(.hidden)
            .background(Color.sheetDark)
            .navigationTitle("Playback speed")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // One button at a time: Edit / Done for the list, Close for the sheet.
                ToolbarItem(placement: .topBarLeading) {
                    BarButton(editing ? "Done" : "Edit") { withAnimation { editing.toggle() } }
                        .disabled(model.presets.isEmpty && !editing)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if !editing { BarButton("Close", bold: true) { dismiss() } }
                }
            }
            .alert("Save as preset", isPresented: $naming) {
                TextField("Name", text: $newName)
                Button("Save") { model.saveCurrentAsPreset(named: newName) }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Saves \(speedText)× with reverb \(model.reverb ? "on" : "off").")
            }
        }
        .presentationDetents([.fraction(0.75), .large])
        .presentationDragIndicator(.visible)
        .tint(theme.text)
        .preferredColorScheme(.dark)
    }

    private var speedText: String {
        String(format: "%.2f", model.speed).replacingOccurrences(of: #"0$"#, with: "", options: .regularExpression)
    }

    private func isOn(_ preset: SpeedPreset) -> Bool {
        abs(preset.speed - model.speed) < 0.001 && preset.reverb == model.reverb
    }
}

extension Color {
    /// The speed sheet's background (and the equalizer page inside it).
    static let sheetDark = Color(red: 0.11, green: 0.11, blue: 0.118)
}
