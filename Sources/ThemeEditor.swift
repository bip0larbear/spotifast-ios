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
                  playButton: look.playButton.rawValue, glass: look.glass,
                  titleSpot: look.titleSpot.rawValue, artBlur: look.artBlur)
        // Album colours stay album colours.
        let album = CoverRole.album
        if look.coverRoles.contains(.background) { background = album }
        if look.coverRoles.contains(.tile) { tile = album }
        if look.coverRoles.contains(.text) { text = album }
        if look.coverRoles.contains(.dim) { dim = album }
        if look.coverRoles.contains(.accent) { accent = album }
        titleTags = look.titleTags
        titleTicker = look.titleTicker
        menus = look.menus.rawValue
        chrome = look.chrome.rawValue
        liveLyric = look.liveLyric
        waveScroll = look.waveScroll
        artDrift = look.artDrift
        waveBubbles = look.waveBubbles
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

/// Settings > Themes > New theme (or Edit). Made to be looked at, like a
/// paint program: a big live Now Playing is the canvas; touch a part of it
/// (background, cover, title, seek bar, buttons) and its tools open below:
/// swatches and a colour wheel, pictures of each style, a slider. Drag the
/// title up or down to move it. Undo and redo, light or dark, and the rarely
/// used options are under More.
struct ThemeEditor: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @AppStorage("theme") private var themeId = Theme.midnight.id
    @State private var spec: ThemeSpec
    @State private var template: String?
    @State private var confirmDelete = false
    @State private var tool: EditorTool
    @State private var history: [ThemeSpec] = []
    @State private var redo: [ThemeSpec] = []
    @State private var showMore = false
    let isNew: Bool

    init(edit: ThemeEdit) {
        _spec = State(initialValue: edit.spec)
        _tool = State(initialValue: edit.isNew ? .start : .background)
        isNew = edit.isNew
    }

    private var look: Theme { (spec.theme() ?? theme).followingCover(CoverTint.shared.color) }

    var body: some View {
        VStack(spacing: 0) {
            topRow
            Picker("Screen", selection: $screen) {
                ForEach(CanvasScreen.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 24).padding(.top, 8)
            .accessibilityIdentifier("canvasScreen")
            Group {
                if screen == .nowPlaying {
                    EditorCanvas(look: look, selected: tool, pick: { part in withAnimation(.easeOut(duration: 0.15)) { tool = part } },
                                 moveTitle: { spot in change { $0.titleSpot = spot.rawValue } })
                } else {
                    ScreenCanvas(look: look, screen: screen, selected: tool) { part in withAnimation(.easeOut(duration: 0.15)) { tool = part } }
                }
            }
            .padding(.horizontal, 24).padding(.vertical, 8)
            .layoutPriority(1)
            toolBar
            ScrollView(.vertical, showsIndicators: false) { tray }
                .frame(height: 170)
                .frame(maxWidth: .infinity)
                .background(theme.tile.opacity(0.5))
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
        .sheet(isPresented: $showMore) { moreSheet }
    }

    // MARK: Top: name, undo, redo, light or dark

    private var topRow: some View {
        HStack(spacing: 10) {
            TextField("Name", text: $spec.name)
                .font(.headline)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("themeName")
            icon("arrow.uturn.backward", "Undo", id: "editorUndo", enabled: !history.isEmpty) { undo() }
            icon("arrow.uturn.forward", "Redo", id: "editorRedo", enabled: !redo.isEmpty) { redoLast() }
            icon(spec.dark == false ? "sun.max.fill" : "moon.fill", spec.dark == false ? "Light look" : "Dark look",
                 id: "editorLightDark", enabled: true) { change { $0.dark = !($0.dark ?? true) } }
        }
        .padding(.horizontal, 16).padding(.top, 8)
    }

    /// An on/off option shown as a picture chip.
    private func toggle(_ label: String, _ symbol: String, id: String, _ key: WritableKeyPath<ThemeSpec, Bool?>) -> some View {
        PictureChip(on: spec[keyPath: key] == true, label: label, id: id) {
            Image(systemName: symbol).font(.title3)
        } action: { change { $0[keyPath: key] = !($0[keyPath: key] ?? false) } }
    }

    private func icon(_ name: String, _ label: String, id: String, enabled: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name).font(.body.weight(.semibold))
                .frame(width: 40, height: 40)
                .background(theme.tile, in: Circle())
                .foregroundStyle(enabled ? theme.text : theme.dim.opacity(0.5))
        }
        .disabled(!enabled)
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }

    // MARK: Tools

    private var toolBar: some View {
        HStack(spacing: 0) {
            ForEach(EditorTool.allCases) { item in
                Button {
                    if item == .more { showMore = true } else { withAnimation(.easeOut(duration: 0.15)) { tool = item } }
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: item.icon).font(.system(size: 18, weight: .semibold))
                        Text(item.title).font(.system(size: 10, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .foregroundStyle(tool == item ? look.switchOn : theme.dim)
                }
                .accessibilityLabel(item.title)
                .accessibilityAddTraits(tool == item ? .isSelected : [])
                .accessibilityIdentifier("tool-\(item.rawValue)")
            }
        }
        .padding(.horizontal, 4)
        .background(theme.background)
    }

    @ViewBuilder private var tray: some View {
        switch tool {
        case .start:
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(Theme.everything.filter { $0.id != spec.id }) { templateChip($0) }
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
            }
        case .background:
            VStack(alignment: .leading, spacing: 10) {
                SwatchRow(label: "Background", hex: binding(\.background))
                HStack(spacing: 10) {
                    PictureChip(on: spec.coverTint == true, label: "Colour from cover", id: "bg-cover") {
                        Image(systemName: "photo.fill").font(.title3)
                    } action: { change { $0.coverTint = !($0.coverTint ?? false) } }
                    PictureChip(on: spec.artBlur == true, label: "Blurred art", id: "bg-blur") {
                        Image(systemName: "drop.halffull").font(.title3)
                    } action: { change { $0.artBlur = !($0.artBlur ?? false) } }
                    PictureChip(on: spec.glass == true, label: "Glass", id: "bg-glass") {
                        Image(systemName: "square.on.square.dashed").font(.title3)
                    } action: { change { $0.glass = !($0.glass ?? false) } }
                }
            }
            .padding(16)
        case .cover:
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    ForEach(PlayerLayout.allCases) { layout in
                        PictureChip(on: (spec.layout ?? "classic") == layout.rawValue, label: layout.name, id: "layout-\(layout.rawValue)") {
                            LayoutPicture(layout: layout, accent: look.switchOn)
                        } action: { change { $0.layout = layout.rawValue } }
                    }
                }
                HStack(spacing: 10) {
                    Image(systemName: "square").foregroundStyle(theme.dim)
                    Slider(value: Binding(get: { spec.radius ?? 6 }, set: { new in change(merging: true) { $0.radius = new.rounded() } }), in: 0...24)
                        .tint(look.switchOn)
                        .accessibilityLabel("Corners")
                        .accessibilityIdentifier("cornerSlider")
                    Image(systemName: "app").foregroundStyle(theme.dim)
                }
                HStack(spacing: 8) {
                    toggle("Art drifts", "arrow.up.left.and.arrow.down.right", id: "cover-drift", \.artDrift)
                    PictureChip(on: spec.chrome == PlayerChrome.uploadPage.rawValue, label: "Card layout", id: "cover-card") {
                        Image(systemName: "rectangle.portrait.inset.filled").font(.title3)
                    } action: { change { $0.chrome = $0.chrome == PlayerChrome.uploadPage.rawValue ? PlayerChrome.standard.rawValue : PlayerChrome.uploadPage.rawValue } }
                }
            }
            .padding(16)
        case .title:
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    ForEach([("default", Font.Design.default), ("rounded", .rounded), ("serif", .serif), ("monospaced", .monospaced)], id: \.0) { key, design in
                        PictureChip(on: (spec.font ?? "default") == key, label: key.capitalized, id: "font-\(key)") {
                            Text("Aa").font(.system(size: 22, weight: .bold, design: design))
                        } action: { change { $0.font = key } }
                    }
                    PictureChip(on: spec.titleSpot == TitleSpot.top.rawValue, label: "Title at the top", id: "title-top") {
                        Image(systemName: "arrow.up.to.line").font(.title3)
                    } action: { change { $0.titleSpot = $0.titleSpot == TitleSpot.top.rawValue ? TitleSpot.belowCover.rawValue : TitleSpot.top.rawValue } }
                }
                HStack(spacing: 8) {
                    toggle("Live lyric", "quote.bubble", id: "title-lyric", \.liveLyric)
                    toggle("Tags", "tag", id: "title-tags", \.titleTags)
                    toggle("Scrolls", "arrow.left.and.right.text.vertical", id: "title-ticker", \.titleTicker)
                }
                SwatchRow(label: "Text", hex: binding(\.text))
            }
            .padding(16)
        case .seek:
            VStack(alignment: .leading, spacing: 10) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(SeekBarStyle.allCases) { style in
                            PictureChip(on: (spec.seekBar ?? "line") == style.rawValue, label: style.name, id: "seek-\(style.rawValue)") {
                                SeekPreview(look: look.with { $0.seekBar = style }).frame(width: 52)
                            } action: { change { $0.seekBar = style.rawValue } }
                        }
                    }
                }
                HStack(spacing: 8) {
                    toggle("Scrolling", "waveform.path", id: "seek-scroll", \.waveScroll)
                    toggle("Lyric lane", "text.line.first.and.arrowtriangle.forward", id: "seek-lane", \.waveBubbles)
                }
                SwatchRow(label: "Accent", hex: binding(\.accent))
            }
            .padding(16)
        case .buttons:
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    ForEach(PlayButtonStyle.allCases) { style in
                        PictureChip(on: (spec.playButton ?? "white") == style.rawValue, label: style.name, id: "play-\(style.rawValue)") {
                            PlayPicture(style: style, accent: look.switchOn)
                        } action: { change { $0.playButton = style.rawValue } }
                    }
                    PictureChip(on: spec.menus == MenuStyle.sheet.rawValue, label: "Big menus", id: "buttons-sheet") {
                        Image(systemName: "rectangle.bottomhalf.inset.filled").font(.title3)
                    } action: { change { $0.menus = $0.menus == MenuStyle.sheet.rawValue ? MenuStyle.native.rawValue : MenuStyle.sheet.rawValue } }
                }
                SwatchRow(label: "Dim text and icons", hex: binding(\.dim))
            }
            .padding(16)
        case .more:
            EmptyView()
        }
    }

    private var moreSheet: some View {
        NavigationStack {
            Form {
                Section("Tiles and rows") {
                    SwatchRow(label: "Tile colour", hex: binding(\.tile))
                }
                if !isNew {
                    Section {
                        ShareLink(item: ThemeFile.text(for: spec), subject: Text(spec.name),
                                  preview: SharePreview("\(spec.name) – a Spotifast theme")) {
                            Label("Share theme", systemImage: "square.and.arrow.up")
                        }
                        .accessibilityIdentifier("shareTheme")
                    } footer: {
                        Text("Only colours and parts. Never your account, music or anything about you.")
                    }
                    Section {
                        Button("Delete theme", role: .destructive) { confirmDelete = true }
                            .accessibilityIdentifier("deleteTheme")
                            .confirmationDialog("Delete \(spec.name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
                                Button("Delete theme", role: .destructive) { showMore = false; delete() }
                            } message: {
                                Text("You can undo this on the Themes page.")
                            }
                    }
                }
            }
            .navigationTitle("More")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { BarButton("Done", bold: true) { showMore = false } } }
        }
        .presentationDetents([.medium, .large])
        .cleanTaps()
    }

    private func templateChip(_ item: Theme) -> some View {
        let chosen = template == item.id
        return Button {
            change {
                $0 = ThemeSpec(from: item, id: $0.id, name: $0.name)
            }
            template = item.id
        } label: {
            VStack(spacing: 6) {
                ThemePreview(look: item)
                    .frame(width: 64, height: 96)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(chosen ? look.switchOn : theme.dim.opacity(0.3), lineWidth: chosen ? 3 : 1))
                Text(item.name).font(.caption2.weight(.semibold)).lineLimit(1).frame(width: 72)
                    .foregroundStyle(theme.text)
            }
        }
        .accessibilityLabel(item.name)
        .accessibilityIdentifier("template-\(item.id)")
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    // MARK: Changes, undo and redo

    /// Changes the theme, remembering the step for Undo. `merging` folds a
    /// slider's many small steps into one.
    private func change(merging: Bool = false, _ edit: (inout ThemeSpec) -> Void) {
        var next = spec
        edit(&next)
        guard next != spec else { return }
        if !(merging && lastWasMerge) { history.append(spec) }
        if history.count > 60 { history.removeFirst() }
        lastWasMerge = merging
        redo.removeAll()
        withAnimation(.easeInOut(duration: 0.2)) { spec = next }
    }
    @State private var lastWasMerge = false
    /// Which screen the canvas shows, to see the theme across the app.
    @State private var screen: CanvasScreen = .nowPlaying

    private func undo() {
        guard let last = history.popLast() else { return }
        redo.append(spec)
        lastWasMerge = false
        withAnimation(.easeInOut(duration: 0.2)) { spec = last }
    }

    private func redoLast() {
        guard let next = redo.popLast() else { return }
        history.append(spec)
        withAnimation(.easeInOut(duration: 0.2)) { spec = next }
    }

    private func binding(_ key: WritableKeyPath<ThemeSpec, String>) -> Binding<String> {
        Binding(get: { spec[keyPath: key] }, set: { new in change { $0[keyPath: key] = new } })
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

/// The editor's tools, one per part of the canvas.
enum EditorTool: String, CaseIterable, Identifiable {
    case start, background, cover, title, seek, buttons, more
    var id: String { rawValue }
    var title: String {
        switch self {
        case .start: "Start"
        case .background: "Back"
        case .cover: "Cover"
        case .title: "Text"
        case .seek: "Seek"
        case .buttons: "Buttons"
        case .more: "More"
        }
    }
    var icon: String {
        switch self {
        case .start: "wand.and.stars"
        case .background: "paintbrush.fill"
        case .cover: "photo"
        case .title: "textformat"
        case .seek: "waveform"
        case .buttons: "play.circle"
        case .more: "ellipsis.circle"
        }
    }
}

/// The big live Now Playing the editor draws on. Each part can be touched
/// to pick its tools; the picked part is outlined. The title can be dragged
/// to the top or back under the cover.
struct EditorCanvas: View {
    let look: Theme
    let selected: EditorTool
    let pick: (EditorTool) -> Void
    let moveTitle: (TitleSpot) -> Void
    @State private var titleDrag: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let side = min(w * 0.78, h * 0.5)
            ZStack {
                background(w: w, h: h)
                    .onTapGesture { pick(.background) }
                VStack(spacing: h * 0.025) {
                    if look.titleSpot == .top { titleBlock(h: h) }
                    cover(side: side)
                    if look.titleSpot != .top { titleBlock(h: h) }
                    seek
                    buttons
                }
                .padding(.horizontal, w * 0.08)
                .padding(.vertical, h * 0.04)
            }
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(selected == .background ? look.switchOn : .white.opacity(0.15), style: outline(selected == .background)))
            .environment(\.colorScheme, look.scheme)
        }
        .aspectRatio(9 / 16, contentMode: .fit)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("themePreview")
    }

    private func outline(_ on: Bool) -> StrokeStyle {
        StrokeStyle(lineWidth: on ? 3 : 1, dash: on ? [8, 5] : [])
    }

    @ViewBuilder private func background(w: CGFloat, h: CGFloat) -> some View {
        let art = LinearGradient(colors: [look.switchOn.opacity(0.9), look.tile, look.background], startPoint: .topLeading, endPoint: .bottomTrailing)
        if look.layout == .fullArt || look.artBlur {
            ZStack { look.background; art.blur(radius: look.artBlur ? 20 : 0).opacity(0.85) }
        } else if look.tintsFromCover {
            LinearGradient(colors: [look.switchOn.opacity(0.55), look.background], startPoint: .top, endPoint: .bottom)
        } else {
            look.background
        }
    }

    private func cover(side: CGFloat) -> some View {
        let art = LinearGradient(colors: [look.switchOn.opacity(0.9), look.tile, look.background], startPoint: .topLeading, endPoint: .bottomTrailing)
        return Group {
            if look.layout == .disc {
                Circle().fill(art).overlay(Circle().fill(look.background).frame(width: side * 0.14))
            } else {
                RoundedRectangle(cornerRadius: look.coverRadius * side / 300, style: .continuous).fill(art)
            }
        }
        .frame(width: side, height: side)
        .overlay(selection(.cover, radius: look.layout == .disc ? side / 2 : look.coverRadius * side / 300 + 4))
        .contentShape(Rectangle())
        .onTapGesture { pick(.cover) }
        .accessibilityElement()
        .accessibilityLabel("Cover")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("canvas-cover")
    }

    private func titleBlock(h: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Song title").font(.system(size: 20, weight: .bold, design: look.fontDesign)).foregroundStyle(look.text)
            Text("Artist").font(.system(size: 15, design: look.fontDesign)).foregroundStyle(look.dim)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(6)
        .overlay(selection(.title, radius: 8))
        .offset(y: titleDrag)
        .contentShape(Rectangle())
        .onTapGesture { pick(.title) }
        .gesture(DragGesture(minimumDistance: 8)
            .onChanged { titleDrag = $0.translation.height; pick(.title) }
            .onEnded { g in
                // Drag far enough up or down to move the title there.
                if g.translation.height < -h * 0.2 { moveTitle(.top) }
                else if g.translation.height > h * 0.2 { moveTitle(.belowCover) }
                withAnimation(.spring(duration: 0.3)) { titleDrag = 0 }
            })
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Drag up or down to move it")
        .accessibilityIdentifier("canvas-title")
    }

    private var seek: some View {
        SeekPreview(look: look)
            .frame(height: look.seekBar == .mirror ? 30 : 16)
            .padding(4)
            .overlay(selection(.seek, radius: 6))
            .contentShape(Rectangle())
            .onTapGesture { pick(.seek) }
            .accessibilityElement()
            .accessibilityLabel("Seek bar")
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("canvas-seek")
    }

    private var buttons: some View {
        HStack {
            Image(systemName: "backward.fill")
            Spacer()
            PlayPicture(style: look.playButton, accent: look.switchOn).scaleEffect(1.3)
            Spacer()
            Image(systemName: "forward.fill")
        }
        .font(.title3)
        .foregroundStyle(look.text)
        .padding(.horizontal, 12).padding(.vertical, 6)
        .overlay(selection(.buttons, radius: 10))
        .contentShape(Rectangle())
        .onTapGesture { pick(.buttons) }
        .accessibilityElement()
        .accessibilityLabel("Buttons")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("canvas-buttons")
    }

    private func selection(_ part: EditorTool, radius: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .strokeBorder(look.switchOn, style: StrokeStyle(lineWidth: 2.5, dash: [7, 4]))
            .padding(-4)
            .opacity(selected == part ? 1 : 0)
    }
}

/// A row of colour swatches, then the colour wheel for any other colour.
struct SwatchRow: View {
    @Environment(\.theme) private var theme
    let label: String
    @Binding var hex: String

    static let swatches = ["#000000", "#121212", "#1E1E2A", "#FFFFFF", "#F2F2F2", "#1DB954", "#FF5500",
                           "#E91429", "#FF2D55", "#8B7CFF", "#0A84FF", "#FFD60A", "#30D158", "#8E8E93"]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                // "Album colour": this part follows the song's cover.
                Button { hex = CoverRole.album } label: {
                    Circle()
                        .fill(AngularGradient(colors: [.red, .orange, .yellow, .green, .blue, .purple, .red], center: .center))
                        .overlay(Image(systemName: "photo").font(.caption.weight(.bold)).foregroundStyle(.white))
                        .frame(width: 30, height: 30)
                        .overlay(Circle().strokeBorder(theme.text, lineWidth: hex == CoverRole.album ? 3 : 0).padding(-4))
                        .padding(2)
                }
                .buttonStyle(CleanTapStyle(pressedOpacity: 0.7))
                .accessibilityLabel("Album colour")
                .accessibilityAddTraits(hex == CoverRole.album ? .isSelected : [])
                .accessibilityIdentifier("album-\(label)")
                ColorPicker(label, selection: Binding(get: { ThemeSpec.color(hex) ?? .gray }, set: { hex = $0.hex }), supportsOpacity: false)
                    .labelsHidden()
                    .frame(width: 34, height: 34)
                    .accessibilityIdentifier("wheel-\(label)")
                ForEach(Self.swatches, id: \.self) { swatch in
                    let on = swatch.caseInsensitiveCompare(hex) == .orderedSame
                    Button { hex = swatch } label: {
                        Circle().fill(ThemeSpec.color(swatch) ?? .gray)
                            .frame(width: 30, height: 30)
                            .overlay(Circle().strokeBorder(theme.dim.opacity(0.4), lineWidth: 1))
                            .overlay(Circle().strokeBorder(theme.text, lineWidth: on ? 3 : 0).padding(-4))
                            .padding(2)
                    }
                    .accessibilityLabel("\(label) \(swatch)")
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(.vertical, 4)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}

/// A choice shown as a picture, with a short label under it.
struct PictureChip<Picture: View>: View {
    @Environment(\.theme) private var theme
    let on: Bool
    let label: String
    let id: String
    @ViewBuilder let picture: () -> Picture
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                picture()
                    .frame(width: 56, height: 44)
                    .background(theme.tile, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(on ? theme.text : .clear, lineWidth: 2.5))
                Text(label).font(.system(size: 10, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
                    .frame(width: 60)
            }
            .foregroundStyle(theme.text)
        }
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier(id)
    }
}

/// A tiny drawing of a Now Playing layout.
struct LayoutPicture: View {
    let layout: PlayerLayout
    let accent: Color
    var body: some View {
        ZStack {
            switch layout {
            case .classic:
                VStack(spacing: 3) { RoundedRectangle(cornerRadius: 2).fill(accent).frame(width: 22, height: 22); Capsule().frame(width: 22, height: 3) }
            case .fullArt:
                RoundedRectangle(cornerRadius: 4).fill(accent.opacity(0.8)).frame(width: 30, height: 36)
                    .overlay(alignment: .bottom) { Capsule().fill(.white).frame(width: 20, height: 3).padding(.bottom, 5) }
            case .disc:
                Circle().fill(accent).frame(width: 26, height: 26).overlay(Circle().fill(.black).frame(width: 5))
            }
        }
    }
}

/// A tiny drawing of a play button style.
struct PlayPicture: View {
    let style: PlayButtonStyle
    let accent: Color
    var body: some View {
        switch style {
        case .white:
            Image(systemName: "play.fill").font(.system(size: 12)).foregroundStyle(.black)
                .frame(width: 28, height: 28).background(.white, in: Circle())
        case .bigRound:
            Image(systemName: "play.fill").font(.system(size: 13)).foregroundStyle(.white)
                .frame(width: 32, height: 32).background(accent, in: Circle())
        case .bare:
            Image(systemName: "play.fill").font(.system(size: 20))
        }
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


/// The screens the editor can show the theme on.
enum CanvasScreen: String, CaseIterable, Identifiable {
    case nowPlaying, library, album, home
    var id: String { rawValue }
    var title: String {
        switch self {
        case .nowPlaying: "Playing"
        case .library: "Library"
        case .album: "Album"
        case .home: "Home"
        }
    }
}

/// The theme on the Library, an album page or Home, drawn small. Touch a
/// part to edit it, as on the Now Playing canvas: the background, rows'
/// titles (text), their second lines and icons (dim), tiles, and anything
/// in the accent colour (play button, ticks, the mini player's speed).
struct ScreenCanvas: View {
    let look: Theme
    let screen: CanvasScreen
    let selected: EditorTool
    let pick: (EditorTool) -> Void

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            ZStack(alignment: .top) {
                look.background.onTapGesture { pick(.background) }
                VStack(alignment: .leading, spacing: 0) {
                    switch screen {
                    case .library: library(w: w)
                    case .album: album(w: w)
                    case .home: home(w: w)
                    case .nowPlaying: EmptyView()
                    }
                    Spacer(minLength: 0)
                    miniPlayer(w: w)
                    tabBar
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(selected == .background ? look.switchOn : .white.opacity(0.15),
                              style: StrokeStyle(lineWidth: selected == .background ? 3 : 1, dash: selected == .background ? [8, 5] : [])))
            .environment(\.colorScheme, look.scheme)
        }
        .aspectRatio(9 / 16, contentMode: .fit)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("screenPreview-\(screen.rawValue)")
    }

    private var art: LinearGradient {
        LinearGradient(colors: [look.switchOn.opacity(0.9), look.tile, look.background], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    private func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { .system(size: size, weight: weight, design: look.fontDesign) }

    private func part<V: View>(_ tool: EditorTool, id: String, radius: CGFloat = 6, @ViewBuilder _ content: () -> V) -> some View {
        content()
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(look.switchOn, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                .opacity(selected == tool ? 1 : 0).padding(-3))
            .contentShape(Rectangle())
            .onTapGesture { pick(tool) }
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier(id)
    }

    private func row(_ title: String, _ second: String, w: CGFloat, saved: Bool = false, square: Bool = true) -> some View {
        HStack(spacing: 8) {
            part(.cover, id: "screen-tile", radius: look.tileRadius / 3) {
                RoundedRectangle(cornerRadius: look.tileRadius / 3).fill(art).frame(width: w * 0.12, height: w * 0.12)
            }
            VStack(alignment: .leading, spacing: 1) {
                part(.title, id: "screen-text") { Text(title).font(font(11, .semibold)).foregroundStyle(look.text).lineLimit(1) }
                part(.buttons, id: "screen-dim") { Text(second).font(font(9)).foregroundStyle(look.dim).lineLimit(1) }
            }
            Spacer(minLength: 0)
            if saved {
                part(.seek, id: "screen-accent") {
                    Image(systemName: look.menus == .sheet ? "checkmark.circle.fill" : "heart.fill").font(.system(size: 11)).foregroundStyle(look.switchOn)
                }
            }
        }
        .padding(.horizontal, w * 0.05).padding(.vertical, 4)
    }

    private func library(w: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            part(.title, id: "screen-heading") { Text("Your Library").font(font(18, .bold)).foregroundStyle(look.text) }
                .padding(.horizontal, w * 0.05).padding(.top, 16).padding(.bottom, 6)
            HStack(spacing: 6) {
                ForEach(["Playlists", "Albums", "Artists"], id: \.self) { chip in
                    Text(chip).font(font(9, .semibold)).foregroundStyle(look.text)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(look.tile, in: Capsule())
                }
            }
            .padding(.horizontal, w * 0.05).padding(.bottom, 6)
            row("Liked Songs", "Playlist · 555 songs", w: w)
            row("Road trip", "Playlist · You", w: w)
            row("Album name", "Album · Artist", w: w)
            row("Artist", "Artist", w: w)
            row("Late night", "Playlist · You", w: w)
        }
    }

    private func album(w: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            ZStack(alignment: .bottomLeading) {
                LinearGradient(colors: [look.tintsFromCover ? look.switchOn.opacity(0.6) : look.tile, look.background], startPoint: .top, endPoint: .bottom)
                    .frame(height: w * 0.9)
                VStack(alignment: .leading, spacing: 4) {
                    part(.cover, id: "screen-cover", radius: 6) {
                        RoundedRectangle(cornerRadius: 6).fill(art).frame(width: w * 0.5, height: w * 0.5)
                    }
                    .frame(maxWidth: .infinity)
                    part(.title, id: "screen-albumTitle") { Text("Album name").font(font(15, .heavy)).foregroundStyle(look.text) }
                    part(.buttons, id: "screen-albumInfo") { Text("Album · 2024 · 12 songs").font(font(9)).foregroundStyle(look.dim) }
                    HStack {
                        Image(systemName: "plus.circle").foregroundStyle(look.dim)
                        Spacer()
                        part(.seek, id: "screen-play", radius: 20) {
                            Image(systemName: "play.fill").font(.system(size: 12, weight: .bold))
                                .foregroundStyle(look.switchOn.ink(preferring: .black))
                                .frame(width: 30, height: 30).background(look.switchOn, in: Circle())
                        }
                    }
                }
                .padding(.horizontal, w * 0.05)
            }
            row("Song one", "Artist", w: w, saved: true)
            row("Song two", "Artist", w: w)
            row("Song three", "Artist", w: w, saved: true)
        }
    }

    private func home(w: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            part(.title, id: "screen-heading") { Text("Good evening").font(font(18, .bold)).foregroundStyle(look.text) }
                .padding(.horizontal, w * 0.05).padding(.top, 16)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible())], spacing: 6) {
                ForEach(0..<6) { i in
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 3).fill(art).frame(width: w * 0.1, height: w * 0.1)
                        Text(["Liked Songs", "Road trip", "Mix", "Album", "Late night", "Radio"][i]).font(font(9, .semibold)).foregroundStyle(look.text).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .background(look.tile, in: RoundedRectangle(cornerRadius: look.tileRadius / 3))
                    .contentShape(Rectangle())
                    .onTapGesture { pick(.cover) }
                }
            }
            .padding(.horizontal, w * 0.05)
            part(.title, id: "screen-shelf") { Text("Recently played").font(font(13, .bold)).foregroundStyle(look.text) }
                .padding(.horizontal, w * 0.05)
            HStack(spacing: 8) {
                ForEach(0..<3) { _ in RoundedRectangle(cornerRadius: look.tileRadius / 3).fill(art).frame(width: w * 0.26, height: w * 0.26) }
            }
            .padding(.horizontal, w * 0.05)
        }
    }

    private func miniPlayer(w: CGFloat) -> some View {
        part(.background, id: "screen-mini", radius: 8) {
            HStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 3).fill(art).frame(width: 22, height: 22)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Song title").font(font(9, .semibold)).foregroundStyle(.white)
                    Text("Artist").font(font(8)).foregroundStyle(.white.opacity(0.7))
                }
                Spacer()
                Image(systemName: look.menus == .sheet ? "checkmark.circle.fill" : "heart.fill").font(.system(size: 10)).foregroundStyle(look.switchOn)
                Image(systemName: "play.fill").font(.system(size: 11)).foregroundStyle(.white)
            }
            .padding(6)
            .background(look.playerBase, in: RoundedRectangle(cornerRadius: 8))
        }
        .padding(.horizontal, 6).padding(.bottom, 4)
    }

    private var tabBar: some View {
        HStack {
            ForEach(["house.fill", "magnifyingglass", "books.vertical"], id: \.self) { icon in
                Image(systemName: icon).font(.system(size: 13)).frame(maxWidth: .infinity)
                    .foregroundStyle(icon == "books.vertical" ? look.text : look.dim)
            }
        }
        .padding(.vertical, 8)
        .background(look.tabBar)
    }
}
