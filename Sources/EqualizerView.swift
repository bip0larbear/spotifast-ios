import SwiftUI

/// Held down, the sound as it is without what's set here; let go, with it.
struct HoldToCompare: View {
    @Environment(\.theme) private var theme
    let hear: (Bool) -> Void
    /// Also let go when iOS takes the touch over, which `onEnded` never hears.
    @GestureState private var held = false
    @State private var without = false

    var body: some View {
        Text(without ? "Without" : "Hold to compare").font(.subheadline.weight(.semibold))
            .foregroundStyle(without ? theme.background : theme.text)
            .padding(.horizontal, 14).frame(height: 34)
            .background(without ? theme.text : theme.tile, in: Capsule())
            .hitTarget()
            .gesture(DragGesture(minimumDistance: 0).updating($held) { _, on, _ in on = true })
            .onChange(of: held) { _, on in set(on) }
            .onDisappear { if without { set(false) } }
            .accessibilityElement().accessibilityLabel("Compare without the equalizer")
            .accessibilityValue(without ? "Without" : "With").accessibilityAddTraits(.isButton)
            // A finger can't be held down with VoiceOver: there it switches.
            .accessibilityAction { set(!without) }
            .accessibilityIdentifier("holdToCompare")
    }

    private func set(_ on: Bool) {
        guard on != without else { return }
        without = on
        Haptics.tick()
        hear(on)
    }
}

/// Ten bands on top; under them the sounds you saved and the ready ones, all
/// one tap away, so you hear and see each as you try it.
struct EqualizerView: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @State private var dragging = false
    /// The one of yours picked last: moving a band and saving offers its name.
    @State private var lastOwn: String?
    @State private var saving = false
    @State private var renaming: String?
    @State private var name = ""
    private let labels = ["32", "64", "125", "250", "500", "1k", "2k", "4k", "8k", "16k"]

    private var ready: SoundPreset? { AppModel.eqPresets.first { $0.gains == model.eqGains } }
    private var own: SoundPreset? {
        let same = model.ownSounds.all.filter { $0.gains == model.eqGains }
        return same.first { $0.name == lastOwn } ?? same.first
    }

    var body: some View {
        GeometryReader { geo in
            // Half the page for the bands, the rest for the sounds, which
            // roll by themselves: pulling a band never moves the page.
            let length = max(120, geo.size.height * 0.48 - 80)
            VStack(spacing: 14) {
                HStack(alignment: .top, spacing: 0) {
                    ForEach(0..<10, id: \.self) { band in
                        VStack(spacing: 6) {
                            Text(model.eqGains[band] == 0 ? "0" : String(format: "%+.0f", model.eqGains[band])).font(.caption2.monospacedDigit()).foregroundStyle(theme.dim)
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
                nowRow
                ScrollViewReader { reader in
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        yours.id("yours")
                        heading("Ready to use").padding(.top, 8)
                        FlowLayout(spacing: 8) {
                            ForEach(AppModel.eqPresets) { preset in
                                Chip(title: preset.name, on: own == nil && preset == ready) { pick(preset) }
                            }
                        }
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("eqPresets")
                    }
                    .padding(.horizontal, 16).padding(.bottom, 24)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                // A sound just saved is in sight.
                .onChange(of: model.ownSounds.all.count) { withAnimation { reader.scrollTo("yours", anchor: .top) } }
                }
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
        .alert("Save this sound", isPresented: $saving) {
            TextField("Name", text: $name)
            Button("Save") {
                guard let saved = model.ownSounds.save(model.eqGains, as: name) else { return }
                lastOwn = saved.name
                Haptics.tick()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(model.ownSounds.all.isEmpty ? "Give it a name, such as Car or Headphones." : "A name you used before is replaced.")
        }
        .alert("Rename", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $name)
            Button("Rename") {
                guard let old = renaming else { return }
                if model.ownSounds.rename(old, to: name) { lastOwn = OwnSounds.clean(name) }
                else if !OwnSounds.clean(name).isEmpty { model.say("You already have one called \(OwnSounds.clean(name))") }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    /// What plays now, and Save as soon as it's a sound of your own: always
    /// in sight, however far down the list is.
    private var nowRow: some View {
        HStack {
            Text(own?.name ?? ready?.name ?? "Your own sound").font(.headline).foregroundStyle(theme.text).lineLimit(1)
                .accessibilityIdentifier("soundNow")
            Spacer(minLength: 8)
            if model.eqGains.contains(where: { $0 != 0 }) { HoldToCompare(hear: model.hearWithoutEQ) }
            // Nothing new to keep while a sound that's here already plays.
            if own == nil, ready == nil {
                Chip(title: "Save…", on: true) {
                    name = lastOwn.flatMap { model.ownSounds.named($0)?.name } ?? model.ownSounds.freeName
                    saving = true
                }
                .accessibilityIdentifier("saveSound")
            }
        }
        .padding(.horizontal, 16).frame(height: 36)
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(.footnote.weight(.semibold)).foregroundStyle(theme.dim).accessibilityAddTraits(.isHeader)
    }

    private var yours: some View {
        VStack(alignment: .leading, spacing: 10) {
        heading("Yours")
        if model.ownSounds.all.isEmpty {
            Text("Move the bands until it sounds right, then tap Save.").font(.subheadline).foregroundStyle(theme.dim)
                .fixedSize(horizontal: false, vertical: true)
        }
        FlowLayout(spacing: 8) {
            ForEach(model.ownSounds.all) { sound in
                Chip(title: sound.name, on: sound == own) { pick(sound); lastOwn = sound.name }
                    .accessibilityIdentifier("ownSound-\(sound.name)")
            }
        }
        if let own {
            HStack(spacing: 20) {
                Button("Rename") { name = own.name; renaming = own.name }.accessibilityIdentifier("renameSound")
                Button("Delete") { delete(own) }.accessibilityIdentifier("deleteSound")
            }
            .buttonStyle(CleanTapStyle(pressedOpacity: 0.6))
            .font(.subheadline.weight(.medium)).foregroundStyle(theme.switchOn)
            .frame(minHeight: 32)
        }
        }
    }

    private func pick(_ preset: SoundPreset) {
        model.setEQ(preset.gains)
        Haptics.tick()
    }

    private func delete(_ sound: SoundPreset) {
        guard let gone = model.ownSounds.remove(sound.name) else { return }
        model.say("Deleted \(sound.name)", undo: { [weak model] in model?.ownSounds.putBack(gone.sound, at: gone.at) })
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
    @GestureState private var touching = false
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
            // Also when iOS took the touch over: the page stayed held for good.
            .onChange(of: touching) { _, on in if !on { dragging = false } }
            .highPriorityGesture(DragGesture(minimumDistance: 0)
                .updating($touching) { _, on, _ in on = true }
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
