import PhotosUI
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
            specs = saved.map { $0.filled() }
        }
        let used = Set(specs.compactMap(\.picture))
        Task.detached(priority: .background) { OwnPicture.tidy(keeping: used) }
    }

    var themes: [Theme] { specs.compactMap { $0.theme() } }

    func spec(_ id: String) -> ThemeSpec? { specs.first { $0.id == id } }

    func save(_ new: ThemeSpec) {
        let spec = new.filled()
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
        picture = look.picture
        pictureFade = look.picture == nil ? nil : look.pictureFade
        if look.picture != nil { pictureX = look.pictureSpot.x; pictureY = look.pictureSpot.y; pictureZoom = look.pictureSpot.zoom }
        titleFace = look.titleFace.rawValue
        titleSize = look.titleSize.rawValue
        titleCaps = look.titleCaps
        grain = look.grain
        smallCover = look.smallCover
        waveBubbles = look.waveBubbles
        tapToPlay = look.tapToPlay
        pillMini = look.pillMini
        songLengths = look.songLengths
        coverBars = look.coverBars
        stripes = look.stripes
        reflection = look.reflection
        display = look.display
        volumeBar = look.volumeBar
        outlineIcons = look.outlineIcons
        rowLines = look.rowLines
        for page in Self.pages { self[keyPath: page.spec] = look[keyPath: page.theme] }
        discStyle = look.discStyle.rawValue
    }

    /// Some options only show together with another: the lyric lane lies over
    /// the sliding waveform, the arc goes round the disc. Picking one brings
    /// what it needs, and one that can't show any more is switched off, so
    /// every option that is lit can be seen.
    mutating func settle(from old: ThemeSpec) {
        if waveBubbles == true, old.waveBubbles != true { waveScroll = true; seekBar = SeekBarStyle.mirror.rawValue }
        if waveScroll == true, old.waveScroll != true { seekBar = SeekBarStyle.mirror.rawValue }
        if seekBar == SeekBarStyle.arc.rawValue, old.seekBar != seekBar { layout = PlayerLayout.disc.rawValue }
        if artDrift == true, old.artDrift != true { layout = PlayerLayout.fullArt.rawValue }
        if tapToPlay == true, old.tapToPlay != true { layout = PlayerLayout.fullArt.rawValue; chrome = PlayerChrome.uploadPage.rawValue }
        if display == true, old.display != true { seekBar = SeekBarStyle.line.rawValue; titleSpot = TitleSpot.belowCover.rawValue }
        if reflection == true, old.reflection != true { layout = PlayerLayout.classic.rawValue }
        if artBlur == true, old.artBlur != true, layout == PlayerLayout.fullArt.rawValue { layout = PlayerLayout.classic.rawValue }
        if smallCover == true, old.smallCover != true { layout = PlayerLayout.classic.rawValue }
        // Now Playing shows one of them.
        if picture != nil, old.picture != picture { artBlur = false }
        dropHidden()
    }

    mutating func dropHidden() {
        if smallCover == true, layout != PlayerLayout.classic.rawValue { smallCover = false }
        if waveScroll == true, seekBar != SeekBarStyle.mirror.rawValue { waveScroll = false }
        if waveBubbles == true, waveScroll != true { waveBubbles = false }
        if artDrift == true, layout != PlayerLayout.fullArt.rawValue { artDrift = false }
        if artBlur == true, layout == PlayerLayout.fullArt.rawValue { artBlur = false }
        if display == true, seekBar != SeekBarStyle.line.rawValue || titleSpot == TitleSpot.top.rawValue { display = false }
        if reflection == true, layout != PlayerLayout.classic.rawValue { reflection = false }
        if tapToPlay == true, layout != PlayerLayout.fullArt.rawValue || chrome != PlayerChrome.uploadPage.rawValue { tapToPlay = false }
        if seekBar == SeekBarStyle.arc.rawValue, layout != PlayerLayout.disc.rawValue { seekBar = SeekBarStyle.line.rawValue }
    }

    /// Two choices of a name, as an on and an off.
    var titleOnTop: Bool? {
        get { titleSpot == TitleSpot.top.rawValue }
        set { titleSpot = (newValue == true ? TitleSpot.top : .belowCover).rawValue }
    }
    var bigMenus: Bool? {
        get { menus == MenuStyle.sheet.rawValue }
        set { menus = (newValue == true ? MenuStyle.sheet : .native).rawValue }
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
/// named colours, pictures of each style, a slider. Drag the title up or
/// down to move it. Start puts your own photo first, with colours to match.
/// tools/judge-editor.md is how it's judged.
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
    /// The Colours tray: ready sets, or one colour at a time.
    @State private var readyColours = false
    @State private var colour = ColourPart.accent
    /// The picture being picked also sets the colours and makes room for itself.
    @State private var photoLeads = false
    @State private var photoPalette: Palette?
    @State private var movePicture = false
    @State private var showFull = false
    @State private var pickPicture = false
    @State private var picked: PhotosPickerItem?
    @ObservedObject private var test = TestMode.shared
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var cover = CoverTint.shared
    let isNew: Bool

    init(edit: ThemeEdit) {
        // Options that don't show in this theme aren't lit.
        var spec = edit.spec
        spec.dropHidden()
        _spec = State(initialValue: spec)
        _tool = State(initialValue: edit.isNew ? .start : .background)
        isNew = edit.isNew
    }

    private var look: Theme { (spec.theme() ?? theme).followingCover(model.hasTrack ? cover.color : Sample.cover?.color) }

    var body: some View {
        VStack(spacing: 0) {
            titleBar
            topRow
            HStack(spacing: 10) {
                Picker("Screen", selection: $screen) {
                    ForEach(CanvasScreen.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("canvasScreen")
                icon("arrow.up.left.and.arrow.down.right", "See it at full size", id: "editorFullSize", enabled: true) { showFull = true }
                Button { test.start() } label: {
                    Text("Test").font(.subheadline.weight(.bold)).fixedSize()
                        .padding(.horizontal, 14).frame(height: 40)
                        .background(look.switchOn, in: Capsule())
                        .foregroundStyle(look.switchOn.ink(preferring: .white))
                }
                .accessibilityLabel("Test this theme in the app")
                .accessibilityIdentifier("testTheme")
            }
            .padding(.horizontal, 16).padding(.top, 8)
            EditorCanvas(look: look, screen: screen, selected: tool,
                         pick: { part, id in
                             if part == .colours { colour = ColourPart(part: id); readyColours = false }
                             withAnimation(.easeOut(duration: 0.15)) { tool = part }
                         },
                         moveTitle: { spot in change { $0.titleSpot = spot.rawValue } })
            .padding(.horizontal, 24).padding(.vertical, 8)
            .layoutPriority(1)
            toolBar
            ScrollView(.vertical, showsIndicators: false) { tray }
                // Each tray opens at its top.
                .id(tool)
                .frame(height: max(180, PhoneShape.size.height * 0.27))
                // Fades out at the foot: there's more below.
                .mask(LinearGradient(stops: [.init(color: .black, location: 0.9), .init(color: .black.opacity(0.25), location: 1)], startPoint: .top, endPoint: .bottom))
                .frame(maxWidth: .infinity)
                .background(theme.tile.opacity(0.5))
        }
        .background(theme.background.ignoresSafeArea())
        .tint(theme.text)
        .preferredColorScheme(theme.scheme)
        .task(id: spec.picture) {
            guard let id = spec.picture else { photoPalette = nil; return }
            photoPalette = await Task.detached(priority: .userInitiated) { OwnPicture.image(id)?.cgImage.flatMap(PhotoColours.palette) }.value
        }
        .fullScreenCover(isPresented: $movePicture) {
            if let id = spec.picture, let image = OwnPicture.image(id) {
                PictureMover(look: look, image: image) { spot in
                    change { $0.pictureX = spot.x; $0.pictureY = spot.y; $0.pictureZoom = spot.zoom }
                }
            }
        }
        .photosPicker(isPresented: $pickPicture, selection: $picked, matching: .images)
        .onChange(of: picked) { _, item in
            guard let item else { return }
            picked = nil
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) { use(data) }
                else { model.say("That picture couldn't be opened", icon: "exclamationmark.circle") }
            }
        }
        .fullScreenCover(isPresented: $showFull) { FullPreview(look: look, screen: screen) }
        .fullScreenCover(isPresented: $test.on, onDismiss: endTest) { TestApp(look: look, canSave: hasName) }
    }

    private func use(_ data: Data) {
        let leads = photoLeads
        Task {
            // Off the main thread: a photo can be 50 megapixels.
            guard let id = await Task.detached(priority: .userInitiated, operation: { OwnPicture.keep(data) }).value else {
                model.say("That picture couldn't be opened", icon: "exclamationmark.circle"); return
            }
            let palette = leads ? await Task.detached(priority: .userInitiated) { OwnPicture.image(id)?.cgImage.flatMap(PhotoColours.palette) }.value : nil
            change {
                $0.picture = id
                $0.pictureX = nil; $0.pictureY = nil; $0.pictureZoom = nil
                guard leads else { return }
                palette?.paint(&$0)
                // Out of the photo's way, and the photo clear to see.
                $0.layout = PlayerLayout.classic.rawValue
                $0.smallCover = true
                $0.pictureFade = OwnPicture.fades.lowerBound
            }
            // Full-screen art hides it on Now Playing: show a page that has it.
            if leads { screen = .nowPlaying } else if screen == .nowPlaying, look.layout == .fullArt { screen = .home }
        }
    }

    private var hasName: Bool { !spec.name.trimmingCharacters(in: .whitespaces).isEmpty }

    private func endTest() {
        test.idle = false
        if test.words != .song { test.words = .song; LyricsStore.shared.reload(model: model) }
        if test.keeps { test.keeps = false; save() }
    }

    // MARK: Top: name, undo, redo, light or dark

    /// As the top bar of any other page.
    private var titleBar: some View {
        ZStack {
            Text(isNew ? "New theme" : "Edit theme").font(.headline).foregroundStyle(theme.text)
                .accessibilityAddTraits(.isHeader)
            HStack {
                BarIcon(systemName: "chevron.left", label: "Back") { dismiss() }
                    .fontWeight(.semibold).accessibilityIdentifier("BackButton")
                Spacer()
                if !isNew { moreMenu }
                BarButton("Save", bold: true) { save() }
                    .disabled(!hasName)
                    .accessibilityIdentifier("saveTheme")
            }
            .padding(.horizontal, 8)
        }
        .frame(height: 44)
        .confirmationDialog("Delete \(spec.name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete theme", role: .destructive) { delete() }
        } message: {
            Text("You can undo this on the Themes page.")
        }
    }

    /// Share or delete a theme already saved.
    private var moreMenu: some View {
        Menu {
            Section("Shares colours and parts only, never your picture or account") {
                ShareLink(item: ThemeFile.text(for: spec), subject: Text(spec.name),
                          preview: SharePreview("\(spec.name) – a Spotifast theme")) {
                    Label("Share theme", systemImage: "square.and.arrow.up")
                }
                .accessibilityIdentifier("shareTheme")
            }
            Button(role: .destructive) { afterMenu { confirmDelete = true } } label: { Label("Delete theme", systemImage: "trash") }
                .accessibilityIdentifier("deleteTheme")
        } label: {
            Image(systemName: "ellipsis").foregroundStyle(theme.text).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.automatic)
        .accessibilityLabel("More")
        .accessibilityIdentifier("editorMore")
    }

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

    private var discArt: some View {
        LinearGradient(colors: [look.switchOn, look.tile], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// One page choice as a titled row of chips. Picking one shows the page
    /// it changes, so there is always something to see.
    private func choices<Choice: ScreenChoice>(_ title: String, _ kind: Choice.Type, _ key: WritableKeyPath<ThemeSpec, String?>,
                                               _ id: String, on page: CanvasScreen) -> some View {
        extras(title) {
            ForEach(Choice.allCases, id: \.self) { choice in
                PictureChip(on: (spec[keyPath: key] ?? Choice.allCases[0].rawValue) == choice.rawValue, label: choice.name, id: "\(id)-\(choice.rawValue)") {
                    Image(systemName: choice.symbol).font(.title3)
                } action: { screen = page; change { $0[keyPath: key] = choice.rawValue } }
            }
        }
    }

    private func extras<Row: View>(_ title: String, @ViewBuilder _ row: () -> Row) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(theme.dim).padding(.horizontal, 16)
            ScrollView(.horizontal, showsIndicators: false) { HStack(alignment: .top, spacing: 8) { row() }.padding(.horizontal, 16).padding(.top, 5) }
        }
    }

    /// An on/off option: a chip with a tick to fill. `on`: the page it shows on.
    private func toggle(_ label: String, _ symbol: String, id: String, _ key: WritableKeyPath<ThemeSpec, Bool?>, on page: CanvasScreen? = nil) -> some View {
        PictureChip(on: spec[keyPath: key] == true, label: label, id: id, flips: true) {
            Image(systemName: symbol).font(.title3)
        } action: {
            if let page { screen = page }
            change { $0[keyPath: key] = !($0[keyPath: key] ?? false) }
        }
    }

    /// Opens the Colours tray at the colour this tray's parts are painted in.
    private func colourLink(_ part: ColourPart) -> some View {
        PictureChip(on: false, label: "\(part.name) colour", id: "to-colour-\(part.rawValue)") {
            Circle().fill(shown(part)).overlay(Circle().strokeBorder(theme.dim.opacity(0.5), lineWidth: 1)).frame(width: 26, height: 26)
        } action: {
            colour = part; readyColours = false
            withAnimation(.easeOut(duration: 0.15)) { tool = .colours }
        }
    }

    private func shown(_ part: ColourPart) -> Color {
        switch part {
        case .background: look.background
        case .accent: look.switchOn
        case .text: look.text
        case .dim: look.dim
        case .tile: look.tile
        }
    }

    /// Opens a tray, and the screen its choices show on.
    private func open(_ item: EditorTool) {
        withAnimation(.easeOut(duration: 0.15)) { tool = item }
        switch item {
        case .pages: if screen == .nowPlaying { screen = .home }
        case .cover, .seek, .buttons: screen = .nowPlaying
        default: break
        }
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
                    open(item)
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: item.icon).accessibilityHidden(true).font(.system(size: 18, weight: .semibold))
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
            extras("Start from your photo, or from any theme") {
                photoCard
                ForEach(Theme.everything.filter { $0.id != spec.id }) { templateChip($0) }
            }
            .padding(.vertical, 10)
        case .colours:
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Chip(title: "One by one", on: !readyColours) { readyColours = false }.accessibilityIdentifier("colours-each")
                    Chip(title: "Ready sets", on: readyColours) { readyColours = true }.accessibilityIdentifier("colours-ready")
                }
                .padding(.horizontal, 16)
                if readyColours {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            if let photoPalette { paletteChip(photoPalette) }
                            ForEach(Palette.all) { paletteChip($0) }
                        }
                        .padding(.horizontal, 16)
                    }
                } else {
                    HStack(spacing: 0) { ForEach(ColourPart.allCases) { colourChip($0) } }.padding(.horizontal, 10)
                    Text(colour.paints).font(.caption).foregroundStyle(theme.dim).padding(.horizontal, 16)
                        .accessibilityIdentifier("colourPaints")
                    SwatchRow(label: colour.name, hex: binding(colour.key)).padding(.leading, 16)
                        .id(colour)
                }
            }
            .padding(.vertical, 8)
        case .pages:
            VStack(alignment: .leading, spacing: 12) {
                choices("Home", HomeStyle.self, \.home, "home", on: .home)
                choices("Library", LibraryStyle.self, \.library, "library", on: .library)
                choices("Playlist and album pages", HeaderStyle.self, \.header, "header", on: .album)
                choices("Rows", RowStyle.self, \.rows, "rows", on: .library)
                extras("On rows") {
                    toggle("Lines", "rectangle.split.1x2", id: "rows-lines", \.rowLines, on: .album)
                    toggle("Stripes", "line.3.horizontal", id: "rows-stripes", \.stripes, on: .album)
                    toggle("Song lengths", "clock", id: "rows-lengths", \.songLengths, on: .album)
                    toggle("Playing mark on cover", "waveform", id: "rows-bars", \.coverBars, on: .home)
                }
                choices("Section titles", HeadingStyle.self, \.headings, "headings", on: .home)
                choices("Tabs over lists", TabsStyle.self, \.tabs, "tabs", on: .library)
                choices("Bottom bar", BarStyle.self, \.bar, "bar", on: .library)
                extras("Foot of the app") {
                    toggle("Round mini player", "capsule", id: "bar-pill", \.pillMini, on: .library)
                    toggle("Thin icons", "house", id: "bar-outline", \.outlineIcons, on: .library)
                    colourLink(.tile)
                }
            }
            .padding(.vertical, 12)
        case .background:
            VStack(alignment: .leading, spacing: 12) {
                extras("Behind everything") {
                    PictureChip(on: spec.picture != nil, label: "Your picture", id: "bg-picture") {
                        Image(systemName: "photo.on.rectangle.angled").font(.title3)
                    } action: { pick(leading: false) }
                    colourLink(.background)
                    toggle("Paper grain", "circle.dotted", id: "bg-grain", \.grain)
                    toggle("Frosted glass", "square.on.square.dashed", id: "bg-glass", \.glass)
                }
                if spec.picture != nil { pictureTools }
                extras("Behind the song playing") {
                    toggle("Cover's colour", "photo.fill", id: "bg-cover", \.coverTint, on: .nowPlaying)
                    toggle("Blurred cover", "drop.halffull", id: "bg-blur", \.artBlur, on: .nowPlaying)
                }
            }
            .padding(.vertical, 12)
        case .cover:
            VStack(alignment: .leading, spacing: 12) {
                extras("Layout") {
                    layoutChip("Big cover", "layout-classic", on: look.layout == .classic && !look.smallCover) {
                        LayoutPicture(layout: .classic, accent: look.switchOn)
                    } _: { $0.layout = PlayerLayout.classic.rawValue; $0.smallCover = false }
                    layoutChip("Small cover", "layout-small", on: look.layout == .classic && look.smallCover) {
                        VStack(alignment: .leading, spacing: 3) {
                            Spacer(minLength: 0)
                            RoundedRectangle(cornerRadius: 2).fill(look.switchOn).frame(width: 12, height: 12)
                            Capsule().frame(width: 24, height: 3)
                        }
                        .padding(.bottom, 8)
                    } _: { $0.smallCover = true }
                    layoutChip("Full screen", "layout-fullArt", on: look.layout == .fullArt) {
                        LayoutPicture(layout: .fullArt, accent: look.switchOn)
                    } _: { $0.layout = PlayerLayout.fullArt.rawValue }
                    // Which disc spins; picking one shows the disc.
                    ForEach(DiscStyle.allCases) { style in
                        layoutChip(style.name, "disc-\(style.rawValue)", on: look.layout == .disc && look.discStyle == style) {
                            DiscFace(style: style) { discArt }.frame(width: 36, height: 36)
                        } _: { $0.discStyle = style.rawValue; $0.layout = PlayerLayout.disc.rawValue }
                    }
                }
                extras("Corners") {
                    HStack(spacing: 10) {
                        Text("Square").font(.caption).foregroundStyle(theme.dim)
                        Slider(value: Binding(get: { spec.radius ?? 6 }, set: { new in change(merging: true) { $0.radius = new.rounded() } }), in: 0...24)
                            .tint(look.switchOn).frame(width: 210)
                            .accessibilityLabel("Corners")
                            .accessibilityIdentifier("cornerSlider")
                        Text("Round").font(.caption).foregroundStyle(theme.dim)
                    }
                }
                extras("Extras") {
                    toggle("Reflection", "square.bottomhalf.filled", id: "cover-reflection", \.reflection, on: .nowPlaying)
                    toggle("Slow zoom", "arrow.up.left.and.arrow.down.right", id: "cover-drift", \.artDrift, on: .nowPlaying)
                    toggle("Tap cover to play", "hand.tap", id: "cover-tap", \.tapToPlay, on: .nowPlaying)
                }
            }
            .padding(.vertical, 12)
        case .title:
            VStack(alignment: .leading, spacing: 12) {
                extras("Letters of titles") {
                    ForEach(TitleFace.allCases) { face in
                        PictureChip(on: look.titleFace == face, label: face.name, id: "face-\(face.rawValue)") {
                            Text("Aa").font(face.uiFont(22).map { Font($0) } ?? .system(size: 22, weight: .bold, design: look.fontDesign)).lineLimit(1).fontDesign(nil)
                        } action: { change { $0.titleFace = face.rawValue } }
                    }
                }
                extras("Size of titles") {
                    ForEach(TitleSize.allCases) { size in
                        PictureChip(on: look.titleSize == size, label: size.name, id: "size-\(size.rawValue)") {
                            Text("A").font(.system(size: 14 * size.scale, weight: .bold))
                        } action: { change { $0.titleSize = size.rawValue } }
                    }
                    toggle("Capitals", "textformat", id: "title-caps", \.titleCaps)
                    colourLink(.text)
                }
                extras("Letters everywhere else") {
                    ForEach([("default", "Plain", Font.Design.default), ("rounded", "Rounded", .rounded), ("serif", "Book", .serif), ("monospaced", "Code", .monospaced)], id: \.0) { key, name, design in
                        PictureChip(on: (spec.font ?? "default") == key, label: name, id: "font-\(key)") {
                            Text("Aa").font(.system(size: 22, weight: .bold, design: design)).fontDesign(nil)
                        } action: { change { $0.font = key } }
                    }
                }
                extras("The song's title") {
                    toggle("At the top", "arrow.up.to.line", id: "title-top", Self.titleOnTop, on: .nowPlaying)
                    toggle("On black strips", "tag", id: "title-tags", \.titleTags, on: .nowPlaying)
                    toggle("Long ones roll past", "arrow.left.and.right", id: "title-ticker", \.titleTicker, on: .nowPlaying)
                    toggle("In a pale screen", "rectangle.inset.filled", id: "title-display", \.display, on: .nowPlaying)
                    toggle("Line being sung", "quote.bubble", id: "title-lyric", \.liveLyric, on: .nowPlaying)
                }
                if spec.liveLyric == true { LyricNote().padding(.horizontal, 16) }
            }
            .padding(.vertical, 12)
        case .seek:
            VStack(alignment: .leading, spacing: 12) {
                extras("How far the song is") {
                    ForEach(SeekBarStyle.allCases) { style in
                        PictureChip(on: (spec.seekBar ?? "line") == style.rawValue, label: style.name, id: "seek-\(style.rawValue)") {
                            SeekPreview(look: look.with { $0.seekBar = style }).frame(width: 52)
                        } action: { screen = .nowPlaying; change { $0.seekBar = style.rawValue } }
                    }
                }
                extras("Waveform") {
                    toggle("Slides past", "waveform.path", id: "seek-scroll", \.waveScroll, on: .nowPlaying)
                    toggle("Lyrics over it", "text.bubble", id: "seek-lane", \.waveBubbles, on: .nowPlaying)
                    colourLink(.accent)
                }
                if spec.waveBubbles == true { LyricNote().padding(.horizontal, 16) }
            }
            .padding(.vertical, 12)
        case .buttons:
            VStack(alignment: .leading, spacing: 12) {
                extras("Play button") {
                    ForEach(PlayButtonStyle.allCases) { style in
                        PictureChip(on: (spec.playButton ?? "white") == style.rawValue, label: style.name, id: "play-\(style.rawValue)") {
                            PlayPicture(style: style, accent: look.switchOn)
                        } action: { screen = .nowPlaying; change { $0.playButton = style.rawValue } }
                    }
                    colourLink(.accent)
                }
                extras("Buttons round the song") {
                    ForEach(PlayerChrome.allCases) { chrome in
                        PictureChip(on: look.chrome == chrome, label: chrome.name, id: "chrome-\(chrome.rawValue)") {
                            Image(systemName: chrome.symbol).font(.title3)
                        } action: { screen = .nowPlaying; change { $0.chrome = chrome.rawValue } }
                    }
                }
                extras("Extras") {
                    toggle("Volume", "speaker.wave.2", id: "buttons-volume", \.volumeBar, on: .nowPlaying)
                    toggle("Big menus", "rectangle.bottomhalf.inset.filled", id: "buttons-sheet", Self.bigMenus)
                }
            }
            .padding(.vertical, 12)
        }
    }

    /// Two options kept as names, switched on and off like the others.
    private static let titleOnTop: WritableKeyPath<ThemeSpec, Bool?> = \.titleOnTop
    private static let bigMenus: WritableKeyPath<ThemeSpec, Bool?> = \.bigMenus

    /// A choice of where the cover is, shown on Now Playing.
    private func layoutChip<Picture: View>(_ label: String, _ id: String, on: Bool, @ViewBuilder _ picture: @escaping () -> Picture,
                                           _ edit: @escaping (inout ThemeSpec) -> Void) -> some View {
        PictureChip(on: on, label: label, id: id, picture: picture) { screen = .nowPlaying; change(edit) }
    }

    private func pick(leading: Bool) {
        photoLeads = leading
        if let sample = Demo.picture { use(sample) } else { pickPicture = true }
    }

    /// Your photo as the whole idea of the theme: behind it, with colours to
    /// match and the cover out of its way.
    private var photoCard: some View {
        Button { pick(leading: true) } label: {
            VStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(theme.dim.opacity(0.6), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                    .overlay {
                        if let id = spec.picture, let image = OwnPicture.image(id) {
                            PictureFill(image: image, spot: look.pictureSpot).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        } else {
                            Image(systemName: "photo.on.rectangle.angled").font(.title2.weight(.semibold)).foregroundStyle(theme.text)
                        }
                    }
                    .frame(width: 72, height: 110)
                Text("Your photo").font(.caption2.weight(.semibold)).lineLimit(1).frame(width: 78).foregroundStyle(theme.text)
            }
        }
        .accessibilityLabel("Your photo")
        .accessibilityHint("Makes a theme from a photo: behind every page, with colours to match")
        .accessibilityIdentifier("start-photo")
    }

    private var pictureTools: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                Text("Fade").font(.subheadline).foregroundStyle(theme.dim)
                Slider(value: Binding(get: { spec.pictureFade ?? OwnPicture.usualFade }, set: { new in change(merging: true) { $0.pictureFade = new } }), in: OwnPicture.fades)
                    .tint(look.switchOn)
                    .accessibilityLabel("Fade the picture").accessibilityIdentifier("pictureFade")
            }
            HStack(spacing: 18) {
                Button("Move and zoom") { movePicture = true }.accessibilityIdentifier("pictureMove")
                Button("Remove") { change { $0.picture = nil; $0.pictureFade = nil; $0.pictureX = nil; $0.pictureY = nil; $0.pictureZoom = nil } }
                    .accessibilityLabel("Remove the picture").accessibilityIdentifier("pictureRemove")
            }
            .font(.subheadline.weight(.semibold)).foregroundStyle(theme.text).frame(minHeight: 44)
            Text("The picture stays on this phone. Sharing the theme leaves it out.").font(.caption).foregroundStyle(theme.dim)
        }
        .padding(.horizontal, 16)
    }

    private func colourChip(_ part: ColourPart) -> some View {
        Button { colour = part } label: {
            VStack(spacing: 5) {
                Circle().fill(shown(part)).frame(width: 34, height: 34)
                    .overlay(Circle().strokeBorder(theme.dim.opacity(0.5), lineWidth: 1))
                    .overlay(Circle().strokeBorder(theme.text, lineWidth: colour == part ? 2.5 : 0).padding(-4))
                Text(part.name).font(.system(size: 11, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                    .foregroundStyle(colour == part ? theme.text : theme.dim)
            }
            .frame(maxWidth: .infinity).padding(.top, 4).contentShape(Rectangle())
        }
        .accessibilityLabel("\(part.name) colour").accessibilityHint(part.paints)
        .accessibilityAddTraits(colour == part ? .isSelected : [])
        .accessibilityIdentifier("colour-\(part.rawValue)")
    }

    /// Five colours at once; the theme's shapes and layout stay.
    private func paletteChip(_ palette: Palette) -> some View {
        var own = spec
        palette.paint(&own)
        let chosen = own == spec
        func paint(_ hex: String) -> Color { ThemeSpec.color(hex) ?? .gray }
        return Button { change { palette.paint(&$0) } } label: {
            VStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 6) {
                    RoundedRectangle(cornerRadius: 6).fill(paint(palette.tile)).frame(height: 34)
                    Capsule().fill(paint(palette.text)).frame(width: 36, height: 5)
                    Capsule().fill(paint(palette.dim)).frame(width: 26, height: 4)
                    Spacer(minLength: 0)
                    Circle().fill(paint(palette.accent)).frame(width: 18, height: 18)
                }
                .padding(8)
                .frame(width: 64, height: 96)
                .background(paint(palette.background), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(chosen ? look.switchOn : theme.dim.opacity(0.3), lineWidth: chosen ? 3 : 1))
                Text(palette.name).font(.caption2.weight(.semibold)).lineLimit(1).frame(width: 72)
                    .foregroundStyle(theme.text)
            }
        }
        .accessibilityLabel(palette.name)
        .accessibilityIdentifier("palette-\(palette.id)")
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    private func templateChip(_ item: Theme) -> some View {
        let chosen = template == item.id
        return Button {
            change {
                $0 = ThemeSpec(from: item, id: $0.id, name: $0.name)
                $0.dropHidden()
            }
            template = item.id
        } label: {
            VStack(spacing: 6) {
                // Drawn at its own size, then made small, so nothing is cut off.
                ThemePreview(look: item)
                    .frame(width: 144, height: 220)
                    .scaleEffect(0.5).frame(width: 72, height: 110)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(chosen ? look.switchOn : theme.dim.opacity(0.3), lineWidth: chosen ? 3 : 1))
                Text(item.name).font(.caption2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75).frame(width: 78)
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
        next.settle(from: spec)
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
    case start, colours, pages, background, cover, title, seek, buttons
    var id: String { rawValue }
    var title: String {
        switch self {
        case .start: "Start"
        case .pages: "Pages"
        case .colours: "Colours"
        case .background: "Backdrop"
        case .cover: "Cover"
        case .title: "Text"
        case .seek: "Timeline"
        case .buttons: "Buttons"
        }
    }
    var icon: String {
        switch self {
        case .start: "wand.and.stars"
        case .pages: "rectangle.3.group"
        case .colours: "paintpalette.fill"
        case .background: "photo.on.rectangle"
        case .cover: "square.fill"
        case .title: "textformat"
        case .seek: "waveform"
        case .buttons: "play.circle"
        }
    }
    /// The part of the screen it changes, for VoiceOver.
    var partName: String {
        switch self {
        case .start: "Theme"
        case .pages: "Page layout"
        case .colours: "Colour"
        case .background: "Background"
        case .cover: "Cover"
        case .title: "Text"
        case .seek: "Seek bar"
        case .buttons: "Buttons"
        }
    }
}

/// The canvas: the app's real screen in the theme being made, small, with
/// the song playing now. Each part can be touched to pick its tools; the
/// picked parts are outlined. On Now Playing the title can be dragged to the
/// top or back under the cover.
struct EditorCanvas: View {
    let look: Theme
    let screen: CanvasScreen
    let selected: EditorTool
    let pick: (EditorTool, String) -> Void
    let moveTitle: (TitleSpot) -> Void
    @State private var parts: [PreviewPart] = []
    @State private var titleDrag: CGFloat = 0

    var body: some View {
        let phone = PhoneShape.size
        PhonePreview(look: look, screen: screen) { parts = $0 }
            // Each screen is a new picture, not the last one changed.
            .id(screen)
            .overlay {
                GeometryReader { geo in
                    ZStack(alignment: .topLeading) {
                        Color.clear.contentShape(Rectangle()).onTapGesture { pick(.background, "") }
                        ForEach(Array(parts.enumerated()), id: \.offset) { i, part in
                            touchable(part, first: parts.firstIndex { $0.id == part.id } == i, height: geo.size.height)
                        }
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(selected == .background ? look.switchOn : Color.gray.opacity(0.4),
                              style: StrokeStyle(lineWidth: selected == .background ? 3 : 1, dash: selected == .background ? [8, 5] : []))
                .allowsHitTesting(false))
            .aspectRatio(phone.width / phone.height, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .onChange(of: screen) { parts = [] }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(screen == .nowPlaying ? "themePreview" : "screenPreview-\(screen.rawValue)")
    }

    private func touchable(_ part: PreviewPart, first: Bool, height: CGFloat) -> some View {
        let title = part.id == "canvas-title"
        return RoundedRectangle(cornerRadius: 6, style: .continuous)
            .strokeBorder(look.switchOn, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
            .opacity(selected == part.tool && part.tool != .background ? 1 : 0)
            .contentShape(Rectangle())
            .frame(width: part.frame.width, height: part.frame.height)
            .onTapGesture { pick(part.tool, part.id) }
            .gesture(DragGesture(minimumDistance: 8)
                .onChanged { titleDrag = $0.translation.height; pick(.title, part.id) }
                .onEnded { g in
                    // Drag far enough up or down to move the title there.
                    if g.translation.height < -height * 0.2 { moveTitle(.top) }
                    else if g.translation.height > height * 0.2 { moveTitle(.belowCover) }
                    withAnimation(.spring(duration: 0.3)) { titleDrag = 0 }
                }, including: title ? .all : .subviews)
            .accessibilityElement()
            .accessibilityLabel(part.tool.partName)
            .accessibilityAddTraits(.isButton)
            .accessibilityHint(title ? "Drag up or down to move it" : "")
            .accessibilityIdentifier(part.id)
            // One of each is enough to hear; every row can still be touched.
            .accessibilityHidden(!first)
            .offset(x: part.frame.minX, y: part.frame.minY + (title ? titleDrag : 0))
    }
}

/// Says why no words show, when an option needs lyrics this song doesn't have.
private struct LyricNote: View {
    @Environment(\.theme) private var theme
    @ObservedObject private var lyrics = LyricsStore.shared
    var body: some View {
        if !lyrics.loading, !lyrics.synced {
            Text("This song has no timed lyrics, so no words show for it.")
                .font(.caption).foregroundStyle(theme.dim)
                .accessibilityIdentifier("noTimedLyrics")
        }
    }
}

/// A row of colour swatches, then the colour wheel for any other colour.
struct SwatchRow: View {
    @Environment(\.theme) private var theme
    let label: String
    @Binding var hex: String

    static let swatches = ["#000000", "#121212", "#1E1E2A", "#FFFFFF", "#F2F2F2", "#F3E3C3", "#D9A066", "#B5532A", "#3B2418", "#1DB954", "#FF5500",
                           "#E91429", "#FF2D55", "#8B7CFF", "#0A84FF", "#FFD60A", "#30D158", "#8E8E93"]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 8) {
                // "Album colour": this part follows the song's cover.
                Button { hex = CoverRole.album } label: {
                    VStack(spacing: 5) {
                    Circle()
                        .fill(AngularGradient(colors: [.red, .orange, .yellow, .green, .blue, .purple, .red], center: .center))
                        .overlay(Image(systemName: "photo").font(.caption.weight(.bold)).foregroundStyle(.white))
                        .frame(width: 30, height: 30)
                        .overlay(Circle().strokeBorder(theme.text, lineWidth: hex == CoverRole.album ? 3 : 0).padding(-4))
                        .frame(height: 34)
                    Text("From cover").font(.system(size: 10, weight: .semibold)).foregroundStyle(theme.dim).fixedSize()
                    }
                }
                .buttonStyle(CleanTapStyle(pressedOpacity: 0.7))
                .accessibilityLabel("Album colour")
                .accessibilityAddTraits(hex == CoverRole.album ? .isSelected : [])
                .accessibilityIdentifier("album-\(label)")
                VStack(spacing: 5) {
                ColorPicker(label, selection: Binding(get: { ThemeSpec.color(hex) ?? .gray }, set: { hex = $0.hex }), supportsOpacity: false)
                    .labelsHidden()
                    .frame(width: 34, height: 34)
                    .accessibilityIdentifier("wheel-\(label)")
                Text("Any colour").font(.system(size: 10, weight: .semibold)).foregroundStyle(theme.dim).fixedSize().accessibilityHidden(true)
                }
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
    /// On or off by itself, rather than one of a row: shown by a tick.
    var flips = false
    @ViewBuilder let picture: () -> Picture
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                picture()
                    .frame(width: 56, height: 44)
                    .background(theme.tile, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(on && !flips ? theme.text : .clear, lineWidth: 2.5))
                    .overlay(alignment: .topTrailing) {
                        if flips {
                            Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(on ? theme.text : theme.dim)
                                .background(theme.tile, in: Circle()).offset(x: 4, y: -4)
                        }
                    }
                Text(label).font(.system(size: 10, weight: .semibold)).lineLimit(2).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true).frame(width: 66)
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
                DiscFace(style: .cd) { accent }.frame(width: 32, height: 32)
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
        case .metal:
            Image(systemName: "play.fill").font(.system(size: 13)).foregroundStyle(MetalFace.ink)
                .frame(width: 32, height: 32).background { MetalFace() }
        }
    }
}

/// A theme's seek bar, drawn small.
struct SeekPreview: View {
    let look: Theme

    var body: some View {
        switch look.seekBar {
        case .arc:
            ZStack {
                ArcShape(start: 150, sweep: 240).stroke(Color.white.opacity(0.25), lineWidth: 3)
                ArcShape(start: 150, sweep: 96).stroke(look.switchOn, lineWidth: 3)
            }
            .padding(3)
        case .line:
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.25)).frame(height: 3)
                GeometryReader { geo in
                    Capsule().fill(Color.white).frame(width: geo.size.width * 0.4, height: 3)
                }
                .frame(height: 3)
            }
        case .wave: WaveBars(bars: Demo.waveform, fraction: 0.4, accent: look.switchOn, loading: false)
        case .mirror:
            GeometryReader { geo in
                VStack(spacing: 1) {
                    WaveBars(bars: Demo.waveform, fraction: 0.4, accent: look.switchOn, loading: false, anchor: .bottom, count: 32)
                        .frame(height: geo.size.height * 0.62)
                    WaveBars(bars: Demo.waveform, fraction: 0.4, accent: look.switchOn, loading: false, anchor: .top, count: 32)
                        .opacity(0.45)
                }
            }
        case .blocks: Segments(count: 16, fraction: 0.4, accent: look.switchOn, round: false, loading: false).frame(height: 7)
        case .dots: Segments(count: 14, fraction: 0.4, accent: look.switchOn, round: true, loading: false).frame(height: 7)
        }
    }
}


