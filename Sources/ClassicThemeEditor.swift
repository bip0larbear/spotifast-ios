import PhotosUI
import SwiftUI

/// The theme editor everyone gets. The new one (ThemeEditor.swift) is a
/// switch at the foot of Themes, off until its judges grade it above 8.5
/// (docs/dev/THEME-EDITOR-GRADES.md). Then this file goes.
/// A big live Now Playing is the canvas; touch a part of it and its tools
/// open below.
struct ClassicThemeEditor: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @AppStorage("theme") private var themeId = Theme.midnight.id
    @State private var spec: ThemeSpec
    @State private var template: String?
    @State private var confirmDelete = false
    @State private var tool: ClassicTool
    @State private var history: [ThemeSpec] = []
    @State private var redo: [ThemeSpec] = []
    @State private var showMore = false
    /// The Start tray shows whole themes, or colours only.
    @State private var startColours = false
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

    private var look: Theme { (spec.theme() ?? theme).inCover(model.hasTrack ? cover : nil, sample: Sample.cover?.color) }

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
                    Text("Try it").font(.subheadline.weight(.bold)).fixedSize()
                        .padding(.horizontal, 11).frame(height: 40)
                        .background(look.switchOn, in: Capsule())
                        .foregroundStyle(look.switchOn.ink(preferring: .white))
                }
                .accessibilityLabel("Try this theme in the app")
                .accessibilityIdentifier("testTheme")
            }
            .padding(.horizontal, 16).padding(.top, 8)
            ClassicCanvas(look: look, screen: screen, selected: tool,
                         pick: { part in withAnimation(.easeOut(duration: 0.15)) { tool = part } },
                         moveTitle: { spot in change { $0.titleSpot = spot.rawValue } })
            .padding(.horizontal, 24).padding(.vertical, 8)
            .layoutPriority(1)
            toolBar
            ScrollView(.vertical, showsIndicators: false) { tray }
                .frame(height: 170)
                .frame(maxWidth: .infinity)
                .background(theme.tile.opacity(0.5))
        }
        .background(theme.background.ignoresSafeArea())
        .tint(theme.text)
        .preferredColorScheme(theme.scheme)
        .sheet(isPresented: $showMore) { moreSheet }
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
        Task {
            // Off the main thread: a photo can be 50 megapixels.
            guard let id = await Task.detached(priority: .userInitiated, operation: { OwnPicture.keep(data) }).value else {
                model.say("That picture couldn't be opened", icon: "exclamationmark.circle"); return
            }
            change { $0.picture = id }
            // Full-screen art hides it on Now Playing: show a page that has it.
            if screen == .nowPlaying, look.layout == .fullArt { screen = .home }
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
    private var titleBar: some View { Boxed { titleBarParts } }
    @ViewBuilder private var titleBarParts: some View {
        ZStack {
            Text(isNew ? "New theme" : "Edit theme").font(.headline).foregroundStyle(theme.text)
                .accessibilityAddTraits(.isHeader)
            HStack {
                BarIcon(systemName: "chevron.left", label: "Back") { dismiss() }
                    .fontWeight(.semibold).accessibilityIdentifier("BackButton")
                Spacer()
                BarButton("Save", bold: true) { save() }
                    .disabled(!hasName)
                    .accessibilityIdentifier("saveTheme")
            }
            .padding(.horizontal, 8)
        }
        .frame(height: 44)
    }

    private var topRow: some View { Boxed { topRowParts } }
    @ViewBuilder private var topRowParts: some View {
        HStack(spacing: 10) {
            TextField("Name", text: $spec.name)
                .font(.headline)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("themeName")
            icon("arrow.uturn.backward", "Undo", id: "editorUndo", enabled: !history.isEmpty) { undo() }
            icon("arrow.uturn.forward", "Redo", id: "editorRedo", enabled: !redo.isEmpty) { redoLast() }
            icon(spec.dark == false ? "sun.max.fill" : "moon.fill", spec.dark == false ? "Light look" : "Dark look",
                 id: "editorLightDark", enabled: true) { change { $0.turn() } }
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
                ClassicChip(on: (spec[keyPath: key] ?? Choice.allCases[0].rawValue) == choice.rawValue, label: choice.name, id: "\(id)-\(choice.rawValue)") {
                    Image(systemName: choice.symbol).font(.title3)
                } action: { screen = page; change { $0[keyPath: key] = choice.rawValue } }
            }
        }
    }

    /// Slides when it's wider than the phone; a plain row would push the whole page off both edges.
    private func sliding<Row: View>(@ViewBuilder _ row: () -> Row) -> some View {
        ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 8) { row() } }
    }

    private func extras<Row: View>(_ title: String, @ViewBuilder _ row: () -> Row) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(theme.dim).padding(.horizontal, 16)
            ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 8) { row() }.padding(.horizontal, 16) }
        }
    }

    private func pageToggle(_ label: String, _ symbol: String, id: String, _ key: WritableKeyPath<ThemeSpec, Bool?>, on page: CanvasScreen) -> some View {
        ClassicChip(on: spec[keyPath: key] == true, label: label, id: id) {
            Image(systemName: symbol).font(.title3)
        } action: { screen = page; change { $0[keyPath: key] = !($0[keyPath: key] ?? false) } }
    }

    /// An on/off option shown as a picture chip.
    private func toggle(_ label: String, _ symbol: String, id: String, _ key: WritableKeyPath<ThemeSpec, Bool?>) -> some View {
        ClassicChip(on: spec[keyPath: key] == true, label: label, id: id) {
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

    private var toolBar: some View { Boxed { toolBarParts } }
    @ViewBuilder private var toolBarParts: some View {
        HStack(spacing: 0) {
            ForEach(ClassicTool.allCases) { item in
                Button {
                    if item == .more { showMore = true } else { withAnimation(.easeOut(duration: 0.15)) { tool = item } }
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

    private var tray: some View { Boxed { trayParts } }
    @ViewBuilder private var trayParts: some View {
        switch tool {
        case .start:
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Chip(title: "Themes", on: !startColours) { startColours = false }.accessibilityIdentifier("start-themes")
                    Chip(title: "Colors", on: startColours) { startColours = true }.accessibilityIdentifier("start-colours")
                }
                .padding(.horizontal, 16)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        if startColours { ForEach(Palette.all.filter { !Palette.unproven.contains($0.name) }) { paletteChip($0) } }
                        else { ForEach(Theme.everything.filter { ThemeSpec.kept($0.id) != spec.id }) { templateChip($0) } }
                    }
                    .padding(.horizontal, 16).padding(.bottom, 8)
                }
                .id(startColours)
            }
            .padding(.top, 6)
        case .pages:
            VStack(alignment: .leading, spacing: 12) {
                choices("Home", HomeStyle.self, \.home, "home", on: .home)
                choices("Library", LibraryStyle.self, \.library, "library", on: .library)
                choices("Playlist and album pages", HeaderStyle.self, \.header, "header", on: .album)
                choices("Rows", RowStyle.self, \.rows, "rows", on: .library)
                extras("Row details") {
                    pageToggle("Lines", "rectangle.split.1x2", id: "rows-lines", \.rowLines, on: .album)
                    pageToggle("Stripes", "line.3.horizontal", id: "rows-stripes", \.stripes, on: .album)
                    pageToggle("Song lengths", "clock", id: "rows-lengths", \.songLengths, on: .album)
                    pageToggle("Bars on cover", "waveform", id: "rows-bars", \.coverBars, on: .home)
                }
                choices("Section titles", HeadingStyle.self, \.headings, "headings", on: .home)
                choices("Tabs over lists", TabsStyle.self, \.tabs, "tabs", on: .library)
                choices("Bottom bar", BarStyle.self, \.bar, "bar", on: .library)
                extras("Foot of the app") {
                    pageToggle("Round mini player", "capsule", id: "bar-pill", \.pillMini, on: .library)
                    pageToggle("Shrinks as you scroll", "arrow.down.right.and.arrow.up.left", id: "bar-folds", \.barFolds, on: .library)
                    if #available(iOS 18.0, *) { pageToggle("Player grows open", "arrow.up.left.and.arrow.down.right", id: "player-grows", \.playerGrows, on: .library) }
                    pageToggle("Queue in the player", "list.bullet.rectangle", id: "queue-inside", \.queueInside, on: .library)
                    pageToggle("Thin icons", "house", id: "bar-outline", \.outlineIcons, on: .library)
                }
            }
            .padding(.vertical, 12)
        case .background:
            VStack(alignment: .leading, spacing: 10) {
                ClassicSwatches(label: "Background", hex: binding(\.background))
                sliding {
                    ClassicChip(on: spec.coverTint == true, label: "Color from cover", id: "bg-cover") {
                        Image(systemName: "photo.fill").font(.title3)
                    } action: { change { $0.coverTint = !($0.coverTint ?? false) } }
                    if !spec.photoLeads {
                    ClassicChip(on: spec.artBlur == true, label: "Blurred art", id: "bg-blur") {
                        Image(systemName: "drop.halffull").font(.title3)
                    } action: { change { $0.artBlur = !($0.artBlur ?? false) } }
                    ClassicChip(on: spec.calmPlayer == true, label: "Calm", id: "bg-calm") {
                        Image(systemName: "circle.lefthalf.filled").font(.title3)
                    } action: { change { $0.calmPlayer = !($0.calmPlayer ?? false) } }
                    }
                    ClassicChip(on: spec.glass == true, label: "Glass", id: "bg-glass") {
                        Image(systemName: "square.on.square.dashed").font(.title3)
                    } action: { change { $0.glass = !($0.glass ?? false) } }
                    ClassicChip(on: spec.picture != nil, label: "Your picture", id: "bg-picture") {
                        Image(systemName: "photo.on.rectangle.angled").font(.title3)
                    } action: {
                        if let sample = Demo.picture { use(sample) } else { pickPicture = true }
                    }
                }
                if spec.picture != nil {
                    HStack(spacing: 10) {
                        Text("Fade").font(.subheadline).foregroundStyle(theme.dim)
                        Slider(value: Binding(get: { spec.pictureFade ?? OwnPicture.usualFade }, set: { new in change(merging: true) { $0.pictureFade = new } }), in: OwnPicture.fades)
                            .tint(look.switchOn)
                            .accessibilityLabel("Fade the picture").accessibilityIdentifier("pictureFade")
                        Button("Remove") { change { $0.picture = nil; $0.pictureFade = nil } }
                            .font(.subheadline.weight(.semibold)).foregroundStyle(theme.text).fixedSize()
                            .frame(minHeight: 44)
                            .accessibilityLabel("Remove the picture").accessibilityIdentifier("pictureRemove")
                    }
                    Text("The picture stays on this \(ThisDevice.word). Sharing the theme leaves it out.").font(.caption).foregroundStyle(theme.dim)
                }
            }
            .padding(16)
        case .cover:
            VStack(alignment: .leading, spacing: 12) {
                sliding {
                    ForEach(PlayerLayout.allCases) { layout in
                        ClassicChip(on: (spec.layout ?? "classic") == layout.rawValue, label: layout.name, id: "layout-\(layout.rawValue)") {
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
                ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 8) {
                    toggle("Tap to play", "hand.tap", id: "cover-tap", \.tapToPlay)
                    toggle("Art drifts", "arrow.up.left.and.arrow.down.right", id: "cover-drift", \.artDrift)
                    ClassicChip(on: spec.chrome == PlayerChrome.uploadPage.rawValue, label: "Card layout", id: "cover-card") {
                        Image(systemName: "rectangle.portrait.inset.filled").font(.title3)
                    } action: { change { $0.chrome = $0.chrome == PlayerChrome.uploadPage.rawValue ? PlayerChrome.standard.rawValue : PlayerChrome.uploadPage.rawValue } }
                    ClassicChip(on: spec.chrome == PlayerChrome.handset.rawValue, label: "Phone player", id: "cover-handset") {
                        Image(systemName: "iphone").font(.title3)
                    } action: { change { $0.chrome = $0.chrome == PlayerChrome.handset.rawValue ? PlayerChrome.standard.rawValue : PlayerChrome.handset.rawValue } }
                    toggle("Reflection", "square.bottomhalf.filled", id: "cover-reflection", \.reflection)
                    // Which disc spins; picking one shows the disc.
                    ForEach(DiscStyle.allCases) { style in
                        ClassicChip(on: look.layout == .disc && look.discStyle == style, label: style.name, id: "disc-\(style.rawValue)") {
                            DiscFace(style: style) { discArt }.frame(width: 36, height: 36)
                        } action: { change { $0.discStyle = style.rawValue; $0.layout = PlayerLayout.disc.rawValue } }
                    }
                } }
            }
            .padding(16)
        case .title:
            VStack(alignment: .leading, spacing: 10) {
                sliding {
                    ForEach([("default", Font.Design.default), ("rounded", .rounded), ("serif", .serif), ("monospaced", .monospaced)], id: \.0) { key, design in
                        ClassicChip(on: (spec.font ?? "default") == key, label: key.capitalized, id: "font-\(key)") {
                            Text("Aa").font(.system(size: 22, weight: .bold, design: design))
                        } action: { change { $0.font = key } }
                    }
                    ClassicChip(on: spec.titleSpot == TitleSpot.top.rawValue, label: "Title at the top", id: "title-top") {
                        Image(systemName: "arrow.up.to.line").font(.title3)
                    } action: { change { $0.titleSpot = $0.titleSpot == TitleSpot.top.rawValue ? TitleSpot.belowCover.rawValue : TitleSpot.top.rawValue } }
                }
                sliding {
                    toggle("Live lyric", "quote.bubble", id: "title-lyric", \.liveLyric)
                    toggle("Tags", "tag", id: "title-tags", \.titleTags)
                    toggle("Display", "rectangle.inset.filled", id: "title-display", \.display)
                    toggle("Scrolls", "arrow.left.and.right.text.vertical", id: "title-ticker", \.titleTicker)
                    toggle("Goes round", "arrow.2.squarepath", id: "title-laps", \.titleLaps)
                }
                if spec.liveLyric == true { LyricNote() }
                ClassicSwatches(label: "Text", hex: binding(\.text))
                extras("More letters") {
                    ForEach(TextLetters.all.filter { $0.width != nil }) { letters in
                        ClassicChip(on: spec.font == letters.id, label: letters.name, id: "font-\(letters.id)") {
                            Text("Aa").font(.system(size: 22, weight: .bold)).fontDesign(nil).fontWidth(letters.width)
                        } action: { change { $0.font = letters.id } }
                    }
                }
                .padding(.horizontal, -16)
                extras("Size of all words") {
                    ForEach(TextSize.allCases) { size in
                        ClassicChip(on: look.textSize == size, label: size.name, id: "text-\(size.rawValue)") {
                            Text("A").font(.system(size: size.sample, weight: .bold))
                        } action: { change { $0.textSize = size.rawValue } }
                    }
                }
                .padding(.horizontal, -16)
            }
            .padding(16)
        case .seek:
            VStack(alignment: .leading, spacing: 10) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(SeekBarStyle.allCases) { style in
                            ClassicChip(on: (spec.seekBar ?? "line") == style.rawValue, label: style.name, id: "seek-\(style.rawValue)") {
                                SeekPreview(look: look.with { $0.seekBar = style }).frame(width: 52)
                            } action: { change { $0.seekBar = style.rawValue } }
                        }
                    }
                }
                HStack(spacing: 8) {
                    toggle("Scrolling", "waveform.path", id: "seek-scroll", \.waveScroll)
                    toggle("Lyric lane", "text.line.first.and.arrowtriangle.forward", id: "seek-lane", \.waveBubbles)
                }
                if spec.waveBubbles == true { LyricNote() }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(VisualizerStyle.allCases) { style in
                            ClassicChip(on: look.visualizer == style, label: style == .none ? "No visualizer" : style.name, id: "visual-\(style.rawValue)") {
                                VisualizerPicture(style: style, look: look)
                            } action: { change { $0.visualizer = style == .none ? nil : style.rawValue; if style == .none { $0.miniVisualizer = nil } } }
                        }
                        if look.visualizer != .none { toggle("Mini player too", "rectangle.bottomthird.inset.filled", id: "visual-mini", \.miniVisualizer) }
                    }
                }
                ClassicSwatches(label: "Accent", hex: binding(\.accent))
            }
            .padding(16)
        case .buttons:
            VStack(alignment: .leading, spacing: 10) {
                sliding {
                    ForEach(PlayButtonStyle.first) { style in
                        ClassicChip(on: (spec.playButton ?? "white") == style.rawValue, label: style.name, id: "play-\(style.rawValue)") {
                            PlayPicture(style: style, accent: look.switchOn)
                        } action: { change { $0.playButton = style.rawValue } }
                    }
                }
                sliding {
                    toggle("Volume", "speaker.wave.2", id: "buttons-volume", \.volumeBar)
                    ClassicChip(on: spec.menus == MenuStyle.sheet.rawValue, label: "Big menus", id: "buttons-sheet") {
                        Image(systemName: "rectangle.bottomhalf.inset.filled").font(.title3)
                    } action: { change { $0.menus = $0.menus == MenuStyle.sheet.rawValue ? MenuStyle.native.rawValue : MenuStyle.sheet.rawValue } }
                }
                ClassicSwatches(label: "Dim text and icons", hex: binding(\.dim))
            }
            .padding(16)
        case .more:
            EmptyView()
        }
    }

    private var moreSheet: some View { Boxed { moreSheetParts } }
    @ViewBuilder private var moreSheetParts: some View {
        NavigationStack {
            Form {
                Section("Tiles and rows") {
                    ClassicSwatches(label: "Tile color", hex: binding(\.tile))
                }
                Section {
                    Toggle("Light and dark", isOn: Binding(get: { spec.other != nil }, set: { on in change { $0.twoLooks = on } }))
                        .accessibilityIdentifier("twoLooks")
                } footer: {
                    Text("One theme with two sets of colors. The app picks one as set at the top of Themes; Auto follows your \(ThisDevice.name). The sun and moon button turns to the other one, to color it.")
                }
                if !isNew {
                    Section {
                        ShareLink(item: ThemeFile.text(for: spec), subject: Text(spec.name),
                                  preview: SharePreview("\(spec.name) – a Spotifast theme")) {
                            Label("Share theme", systemImage: "square.and.arrow.up")
                        }
                        .accessibilityIdentifier("shareTheme")
                    } footer: {
                        Text("Only colors and parts. Never your account, music or anything about you.")
                    }
                    Section {
                        Button("Delete theme", role: .destructive) { confirmDelete = true }
                            .accessibilityIdentifier("deleteTheme")
                            .asks("Delete \(spec.name)?", isPresented: $confirmDelete) {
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
enum ClassicTool: String, CaseIterable, Identifiable {
    case start, pages, background, cover, title, seek, buttons, more
    var id: String { rawValue }

    /// The tools of a touched part. The preview names parts for the new
    /// editor, which has all colours in one tray; here each has its own.
    init(_ part: PreviewPart) {
        switch part.tool {
        case .start: self = .start
        case .pages: self = .pages
        case .background, .layers: self = .background
        case .cover: self = .cover
        case .title: self = .title
        case .seek: self = .seek
        case .buttons: self = .buttons
        case .colours: self = ColourPart(part: part.id) == .dim ? .buttons : .seek
        }
    }

    var title: String {
        switch self {
        case .start: "Start"
        case .pages: "Pages"
        case .background: "Backdrop"
        case .cover: "Cover"
        case .title: "Text"
        case .seek: "Timeline"
        case .buttons: "Buttons"
        case .more: "More"
        }
    }
    var icon: String {
        switch self {
        case .start: "wand.and.stars"
        case .pages: "rectangle.3.group"
        case .background: "paintbrush.fill"
        case .cover: "photo"
        case .title: "textformat"
        case .seek: "waveform"
        case .buttons: "play.circle"
        case .more: "ellipsis.circle"
        }
    }
    /// The part of the screen it changes, for VoiceOver.
    var partName: String {
        switch self {
        case .start: "Theme"
        case .pages: "Page layout"
        case .background: "Background"
        case .cover: "Cover"
        case .title: "Text"
        case .seek: "Timeline and accent"
        case .buttons: "Buttons"
        case .more: "More"
        }
    }
}

/// The canvas: the app's real screen in the theme being made, small, with
/// the song playing now. Each part can be touched to pick its tools; the
/// picked parts are outlined. On Now Playing the title can be dragged to the
/// top or back under the cover.
struct ClassicCanvas: View {
    let look: Theme
    let screen: CanvasScreen
    let selected: ClassicTool
    let pick: (ClassicTool) -> Void
    let moveTitle: (TitleSpot) -> Void
    @State private var parts: [PreviewPart] = []
    @State private var titleDrag: CGFloat = 0

    var body: some View {
        let phone = PhoneShape.size
        PhonePreview(look: look, screen: screen) { parts = $0.filter { $0.id != PreviewPart.coverRoom } }
            // Each screen is a new picture, not the last one changed.
            .id(screen)
            .overlay {
                GeometryReader { geo in
                    ZStack(alignment: .topLeading) {
                        Color.clear.contentShape(Rectangle()).onTapGesture { pick(.background) }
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
            .opacity(selected == ClassicTool(part) && ClassicTool(part) != .background ? 1 : 0)
            .contentShape(Rectangle())
            .frame(width: part.frame.width, height: part.frame.height)
            .onTapGesture { pick(ClassicTool(part)) }
            .gesture(DragGesture(minimumDistance: 8)
                .onChanged { titleDrag = $0.translation.height; pick(.title) }
                .onEnded { g in
                    // Drag far enough up or down to move the title there.
                    if g.translation.height < -height * 0.2 { moveTitle(.top) }
                    else if g.translation.height > height * 0.2 { moveTitle(.belowCover) }
                    withAnimation(.spring(duration: 0.3)) { titleDrag = 0 }
                }, including: title ? .all : .subviews)
            .accessibilityElement()
            .accessibilityLabel(ClassicTool(part).partName)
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
struct ClassicSwatches: View {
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
                .accessibilityLabel("Album color")
                .accessibilityAddTraits(hex == CoverRole.album ? .isSelected : [])
                .accessibilityIdentifier("album-\(label)")
                ColourWheel(label: label, hex: $hex)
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
struct ClassicChip<Picture: View>: View {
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
                // Two lines for every one, so a long name isn't cut and the row stays even.
                Text(label).font(.system(size: 10, weight: .semibold)).lineLimit(2).multilineTextAlignment(.center)
                    .minimumScaleFactor(0.9).frame(width: 62, height: 26, alignment: .top)
            }
            .foregroundStyle(theme.text)
        }
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier(id)
    }
}
