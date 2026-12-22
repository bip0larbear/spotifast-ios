import SwiftUI
import UIKit

/// The owner's own themes, made in Settings > Themes > New theme. Kept on the
/// phone (not in the app), so they survive updates.
final class CustomThemes: ObservableObject {
    static let shared = CustomThemes()
    private let key = "customThemes"

    @Published private(set) var specs: [ThemeSpec] = []

    private init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let saved = try? JSONDecoder().decode([ThemeSpec].self, from: data) {
            specs = saved
        }
    }

    var themes: [Theme] { specs.compactMap { $0.theme() } }

    func spec(_ id: String) -> ThemeSpec? { specs.first { $0.id == id } }

    func save(_ spec: ThemeSpec) {
        if let i = specs.firstIndex(where: { $0.id == spec.id }) { specs[i] = spec } else { specs.append(spec) }
        store()
    }

    /// The theme just deleted and where it was, for Undo.
    @Published private(set) var recentlyRemoved: (spec: ThemeSpec, index: Int)?

    func remove(_ id: String) {
        guard let i = specs.firstIndex(where: { $0.id == id }) else { return }
        recentlyRemoved = (specs[i], i)
        specs.remove(at: i)
        store()
    }

    /// Puts the theme just deleted back where it was.
    @discardableResult func undoRemove() -> ThemeSpec? {
        guard let gone = recentlyRemoved else { return nil }
        recentlyRemoved = nil
        specs.insert(gone.spec, at: min(gone.index, specs.count))
        store()
        return gone.spec
    }

    func forgetRemoved() { recentlyRemoved = nil }

    /// A copy of any theme, built in or own, as a new own theme.
    @discardableResult func duplicate(_ look: Theme) -> ThemeSpec {
        let id = "custom-" + UUID().uuidString.prefix(8).lowercased()
        var copy = spec(look.id).map { s -> ThemeSpec in var c = s; c.id = id; return c }
            ?? ThemeSpec(from: look, id: id, name: look.name)
        copy.name = String((look.name + " copy").prefix(40))
        save(copy)
        return copy
    }

    func rename(_ id: String, to name: String) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, var s = spec(id) else { return }
        s.name = String(clean.prefix(40))
        save(s)
    }

    private func store() {
        if let data = try? JSONEncoder().encode(specs) { UserDefaults.standard.set(data, forKey: key) }
    }
}

extension ThemeSpec {
    /// A theme written down, to start a new one from it.
    init(from look: Theme, id: String, name: String) {
        let font: String = switch look.fontDesign {
            case .rounded: "rounded"
            case .serif: "serif"
            case .monospaced: "monospaced"
            default: "default"
        }
        self.init(id: id, name: name, detail: nil, background: look.background.hex, tile: look.tile.hex,
                  text: look.text.hex, dim: look.dim.hex, accent: look.switchOn.hex, dark: look.scheme == .dark,
                  coverTint: look.tintsFromCover, radius: Double(look.tileRadius), font: font,
                  seekBar: look.seekBar.rawValue, layout: look.layout.rawValue,
                  playButton: look.playButton.rawValue, glass: look.glass)
    }

    /// A short line under the name, from the parts chosen.
    var summary: String {
        let parts = [PlayerLayout(rawValue: layout ?? "")?.name, SeekBarStyle(rawValue: seekBar ?? "")?.name,
                     glass == true ? "glass" : nil]
        return parts.compactMap { $0 }.joined(separator: ", ")
    }
}

extension Color {
    /// "#RRGGBB".
    var hex: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        func byte(_ v: CGFloat) -> Int { Int((max(0, min(1, v)) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(r), byte(g), byte(b))
    }
}

/// What the editor is open for: a new theme or one of the owner's own.
struct ThemeEdit: Identifiable, Hashable {
    let spec: ThemeSpec
    let isNew: Bool
    var id: String { spec.id }

    static func == (a: ThemeEdit, b: ThemeEdit) -> Bool { a.id == b.id && a.isNew == b.isNew }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    /// A new theme, starting from the one in use.
    static func new(from look: Theme) -> ThemeEdit {
        let id = "custom-" + UUID().uuidString.prefix(8).lowercased()
        return ThemeEdit(spec: ThemeSpec(from: look, id: id, name: "My theme"), isNew: true)
    }
}

/// Settings > Themes > New theme (or Edit): start from any theme, then swap
/// parts and colours, with the result drawn live at the top.
struct ThemeEditor: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @AppStorage("theme") private var themeId = Theme.midnight.id
    @State private var spec: ThemeSpec
    @State private var template: String?
    @State private var confirmDelete = false
    let isNew: Bool

    init(edit: ThemeEdit) {
        _spec = State(initialValue: edit.spec)
        isNew = edit.isNew
    }

    private var look: Theme { spec.theme() ?? theme }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                ThemePreview(look: look)
                PlayerPreview(look: look)
            }
            .frame(height: 220)
            .padding(.horizontal, 16).padding(.vertical, 10)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Preview of \(spec.name)")
            .accessibilityIdentifier("themePreview")
            Form {
                Section("Name") {
                    TextField("Name", text: $spec.name)
                        .accessibilityIdentifier("themeName")
                }
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(Theme.everything.filter { $0.id != spec.id }) { item in
                                templateChip(item)
                            }
                        }
                        .padding(.horizontal, 16).padding(.vertical, 6)
                    }
                    .listRowInsets(EdgeInsets())
                } header: {
                    Text("Start from")
                } footer: {
                    Text("Takes that theme's colours and parts. Change any of them below.")
                }
                Section("Now Playing") {
                    choice("Layout", part(\.layout, PlayerLayout.classic), PlayerLayout.allCases) { $0.name }
                    choice("Seek bar", part(\.seekBar, SeekBarStyle.line), SeekBarStyle.allCases) { $0.name }
                    choice("Play button", part(\.playButton, PlayButtonStyle.white), PlayButtonStyle.allCases) { $0.name }
                    Toggle("Frosted glass", isOn: flag(\.glass))
                }
                Section {
                    Toggle("Light theme", isOn: Binding(get: { spec.dark == false }, set: { spec.dark = !$0 }))
                    colour("Background", \.background)
                    colour("Tiles", \.tile)
                    colour("Text", \.text)
                    colour("Dim text", \.dim)
                    colour("Accent", \.accent)
                    Toggle("Colour Now Playing from the cover", isOn: flag(\.coverTint))
                } header: {
                    Text("Colours")
                }
                Section("Shape and type") {
                    HStack {
                        Text("Corners")
                        Slider(value: Binding(get: { spec.radius ?? 6 }, set: { spec.radius = $0.rounded() }), in: 0...20)
                    }
                    // Chips with the clean tap, not iOS's segmented picker (which
                    // switches when a swipe ends on it).
                    HStack(spacing: 8) {
                        ForEach([("Default", "default"), ("Rounded", "rounded"), ("Serif", "serif"), ("Mono", "monospaced")], id: \.1) { title, key in
                            Chip(title: title, on: (spec.font ?? "default") == key) { spec.font = key }
                                .accessibilityIdentifier("font-\(key)")
                        }
                    }
                }
                if !isNew {
                    Section {
                        // Plain text: anyone can paste it into Themes > Add a shared theme.
                        ShareLink(item: ThemeFile.text(for: spec), subject: Text(spec.name),
                                  preview: SharePreview("\(spec.name) – a Spotifast theme")) {
                            Label("Share theme", systemImage: "square.and.arrow.up")
                        }
                        .accessibilityIdentifier("shareTheme")
                    } footer: {
                        Text("Shares the theme as plain text: its colours and parts, nothing else. Never your account, music or anything about you.")
                    }
                    Section {
                        Button("Delete theme", role: .destructive) { confirmDelete = true }
                            .accessibilityIdentifier("deleteTheme")
                            // Anchored to the button, so iOS shows it there on every size.
                            .confirmationDialog("Delete \(spec.name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
                                Button("Delete theme", role: .destructive) { delete() }
                            } message: {
                                Text("You can undo this on the Themes page.")
                            }
                    }
                }
            }
            .scrollContentBackground(.hidden)
        }
        .background(theme.background.ignoresSafeArea())
        .navigationTitle(isNew ? "New theme" : "Edit theme")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                BarButton("Save", bold: true) { save() }
                    .disabled(spec.name.trimmingCharacters(in: .whitespaces).isEmpty)
                    .accessibilityIdentifier("saveTheme")
            }
        }
    }

    /// A row that opens a list of choices, on a clean tap only (iOS's own
    /// picker opens when a swipe ends on it).
    private func choice<T: Hashable & Identifiable>(_ title: String, _ value: Binding<T>, _ all: [T],
                                                     name: @escaping (T) -> String) -> some View {
        Menu {
            Picker(title, selection: value) {
                ForEach(all) { Text(name($0)).tag($0) }
            }
        } label: {
            HStack {
                Text(title).foregroundStyle(theme.text)
                Spacer()
                Text(name(value.wrappedValue)).foregroundStyle(theme.dim)
                Image(systemName: "chevron.up.chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(theme.dim)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(CleanTapStyle(pressedOpacity: 0.6))
    }

    private func templateChip(_ item: Theme) -> some View {
        let chosen = template == item.id
        return Button {
            withAnimation(.easeInOut(duration: 0.2)) {
                spec = ThemeSpec(from: item, id: spec.id, name: spec.name)
                template = item.id
            }
        } label: {
            HStack(spacing: 6) {
                ZStack {
                    Circle().fill(item.background)
                    Circle().fill(item.switchOn).padding(5)
                }
                .frame(width: 20, height: 20)
                .overlay(Circle().strokeBorder(theme.dim.opacity(0.4), lineWidth: 1))
                Text(item.name).font(.subheadline).lineLimit(1).fixedSize()
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .foregroundStyle(chosen ? theme.background : theme.text)
            .background(chosen ? theme.text : theme.tile, in: Capsule())
        }
        .accessibilityIdentifier("template-\(item.id)")
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    private func colour(_ title: String, _ key: WritableKeyPath<ThemeSpec, String>) -> some View {
        ColorPicker(title, selection: Binding(
            get: { ThemeSpec.color(spec[keyPath: key]) ?? .gray },
            set: { spec[keyPath: key] = $0.hex }
        ), supportsOpacity: false)
    }

    private func part<P: RawRepresentable & Hashable>(_ key: WritableKeyPath<ThemeSpec, String?>, _ fallback: P) -> Binding<P>
    where P.RawValue == String {
        Binding(get: { P(rawValue: spec[keyPath: key] ?? "") ?? fallback },
                set: { spec[keyPath: key] = $0.rawValue })
    }

    private func flag(_ key: WritableKeyPath<ThemeSpec, Bool?>) -> Binding<Bool> {
        Binding(get: { spec[keyPath: key] ?? false }, set: { spec[keyPath: key] = $0 })
    }

    private func save() {
        spec.name = spec.name.trimmingCharacters(in: .whitespaces)
        spec.detail = spec.summary
        CustomThemes.shared.save(spec)
        themeId = spec.id
        dismiss()
    }

    private func delete() {
        CustomThemes.shared.remove(spec.id)
        if themeId == spec.id { themeId = Theme.midnight.id }
        dismiss()
    }
}

/// A small drawing of Now Playing with a theme's parts: layout, seek bar,
/// play button and glass.
struct PlayerPreview: View {
    let look: Theme

    var body: some View {
        let art = LinearGradient(colors: [look.switchOn.opacity(0.9), look.tile], startPoint: .topLeading, endPoint: .bottomTrailing)
        VStack(spacing: 10) {
            Capsule().fill(Color.white.opacity(0.5)).frame(width: 18, height: 3).padding(.top, 12)
            Spacer(minLength: 0)
            switch look.layout {
            case .classic:
                RoundedRectangle(cornerRadius: min(look.coverRadius, 10)).fill(art)
                    .aspectRatio(1, contentMode: .fit).padding(.horizontal, 12)
            case .disc:
                ZStack {
                    Circle().fill(art).padding(8)
                    Circle().fill(look.background).frame(width: 10, height: 10)
                    if look.seekBar == .arc {
                        ArcShape(start: 150, sweep: 240).stroke(Color.white.opacity(0.25), lineWidth: 3)
                        ArcShape(start: 150, sweep: 96).stroke(look.switchOn, lineWidth: 3)
                    }
                }
                .aspectRatio(1, contentMode: .fit).padding(.horizontal, 10)
            case .fullArt:
                Spacer(minLength: 40)
            }
            VStack(alignment: .leading, spacing: 3) {
                Capsule().fill(Color.white.opacity(0.95)).frame(width: 54, height: 5)
                Capsule().fill(Color.white.opacity(0.6)).frame(width: 34, height: 4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            if !(look.layout == .disc && look.seekBar == .arc) {
                SeekPreview(look: look).frame(height: 14).padding(.horizontal, 12)
            }
            HStack(spacing: 14) {
                Image(systemName: "backward.fill").font(.system(size: 10))
                playButton
                Image(systemName: "forward.fill").font(.system(size: 10))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background {
                if look.glass { Capsule().fill(.ultraThinMaterial) }
            }
            .padding(.bottom, 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            if look.layout == .fullArt {
                ZStack {
                    art
                    LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .center, endPoint: .bottom)
                }
            } else {
                LinearGradient(colors: [look.tintsFromCover ? look.switchOn.opacity(0.45) : look.playerBase, look.background],
                               startPoint: .top, endPoint: .bottom)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .environment(\.colorScheme, .dark)
        .accessibilityHidden(true)
    }

    @ViewBuilder private var playButton: some View {
        switch look.playButton {
        case .white:
            Circle().fill(Color.white).frame(width: 22, height: 22)
                .overlay(Image(systemName: "play.fill").font(.system(size: 9)).foregroundStyle(.black))
        case .bigRound:
            Circle().fill(look.switchOn).frame(width: 30, height: 30)
                .overlay(Image(systemName: "play.fill").font(.system(size: 12)).foregroundStyle(look.switchOn.ink(preferring: .white)))
                .shadow(color: look.switchOn.opacity(0.5), radius: 4)
        case .bare:
            Image(systemName: "play.fill").font(.system(size: 18)).foregroundStyle(.white)
        }
    }
}

/// A theme's seek bar, drawn small.
struct SeekPreview: View {
    let look: Theme

    var body: some View {
        switch look.seekBar {
        case .line, .arc:
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.25)).frame(height: 3)
                GeometryReader { geo in
                    Capsule().fill(Color.white).frame(width: geo.size.width * 0.4, height: 3)
                }
                .frame(height: 3)
            }
        case .wave, .mirror: WaveBars(bars: Demo.waveform, fraction: 0.4, accent: look.switchOn, loading: false)
        case .blocks: Segments(count: 16, fraction: 0.4, accent: look.switchOn, round: false, loading: false).frame(height: 7)
        case .dots: Segments(count: 14, fraction: 0.4, accent: look.switchOn, round: true, loading: false).frame(height: 7)
        }
    }
}
