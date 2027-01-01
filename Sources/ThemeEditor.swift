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
        let used = Set(specs.flatMap(\.photos))
        Task.detached(priority: .background) { OwnPicture.tidy(keeping: used) }
    }

    var themes: [Theme] { specs.flatMap { $0.today().looks() } }

    /// By the theme's id, or that of one of its two looks.
    func spec(_ id: String) -> ThemeSpec? { specs.first { $0.id == ThemeSpec.kept(id) } }

    func save(_ new: ThemeSpec) {
        let spec = new.filled()
        if let i = specs.firstIndex(where: { $0.id == spec.id }) { specs[i] = spec } else { specs.append(spec) }
        store()
    }

    /// The theme just deleted and where it was, for Undo.
    @Published private(set) var recentlyRemoved: (spec: ThemeSpec, index: Int)?

    func remove(_ id: String) {
        guard let i = specs.firstIndex(where: { $0.id == ThemeSpec.kept(id) }) else { return }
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
            ?? ThemeSpec(from: look, id: id, name: look.name, both: true)
        copy.name = String((look.familyName + " copy").prefix(40))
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
    /// `both`: with its light and its dark look, when it has two.
    init(from look: Theme, id: String, name: String, both: Bool = false) {
        let font = TextLetters.of(look).id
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
        titleColoured = look.titleColoured
        titleLaps = look.titleLaps
        barFolds = look.barFolds
        playerGrows = look.playerGrows
        queueInside = look.queueInside
        calmPlayer = look.calmPlayer
        artistMiddle = look.artistMiddle
        homeArt = look.homeArt ? true : nil
        homeWash = look.homeWash ? true : nil
        coverEdges = look.coverEdges ? true : nil
        litRoom = look.litRoom ? true : nil
        speedLine = look.speedLine ? true : nil
        likeMark = look.likeMark?.rawValue
        menus = look.menus.rawValue
        chrome = look.chrome.rawValue
        liveLyric = look.liveLyric
        waveScroll = look.waveScroll
        visualizer = look.visualizer == .none ? nil : look.visualizer.rawValue
        miniVisualizer = look.miniVisualizer ? true : nil
        artDrift = look.artDrift
        picture = look.picture
        pictureFade = look.picture == nil ? nil : look.pictureFade
        if look.picture != nil { pictureX = look.pictureSpot.x; pictureY = look.pictureSpot.y; pictureZoom = look.pictureSpot.zoom }
        titleFace = look.titleFace.rawValue
        coverInk = look.coverInk == .natural ? nil : look.coverInk.rawValue
        sideLook = look.sideLook == .split ? nil : look.sideLook.rawValue
        coverTurn = look.coverTurn == 0 ? nil : look.coverTurn / Tilt.cover / 2 + 0.5
        titleTurn = look.titleTurn == 0 ? nil : look.titleTurn / Tilt.title / 2 + 0.5
        artistFace = look.artistFace == .same ? nil : look.artistFace.rawValue
        titleSize = look.titleSize.rawValue
        titleCaps = look.titleCaps
        grain = look.grain
        wear = look.wear
        fadeTo = look.fadeTo?.hex
        smallCover = look.smallCover
        if let own = look.coverOwn { coverScale = own.scale; coverX = own.x; coverY = own.y }
        noCover = look.noCover
        pictureLook = look.picture == nil ? nil : look.pictureLook.rawValue
        titleSide = look.titleSide.rawValue
        titleWraps = look.titleWraps
        lightPlayer = look.lightPlayer
        waveBubbles = look.waveBubbles
        tapToPlay = look.tapToPlay
        pillMini = look.pillMini
        songLengths = look.songLengths
        coverBars = look.coverBars
        stripes = look.stripes
        reflection = look.reflection
        pictureLit = look.picture == nil ? nil : look.pictureLit
        pictureForm = look.picture == nil || look.pictureForm == .full ? nil : look.pictureForm.rawValue
        noSeek = look.noSeek; quiet = look.quiet; noTitle = look.noTitle ? true : nil; buttonSize = look.buttonSize
        seekPlace = look.seekPlace; buttonsPlace = look.buttonsPlace
        buttonsSide = look.buttonsSide == .middle ? nil : look.buttonsSide.rawValue
        display = look.display
        volumeBar = look.volumeBar
        outlineIcons = look.outlineIcons
        oneShape = look.oneShape ? true : nil
        rowLines = look.rowLines
        for page in Self.pages { self[keyPath: page.spec] = look[keyPath: page.theme] }
        discStyle = look.discStyle.rawValue
        textSize = look.textSize.rawValue
        layers = look.layers.isEmpty ? nil : look.layers
        if both, let family = look.family, let twin = Theme.everything.first(where: { $0.family == family && $0.scheme != look.scheme }) {
            other = ThemeSpec(from: twin, id: id, name: name).look
        }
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
        if reflection == true, old.reflection != true { layout = PlayerLayout.classic.rawValue; noCover = false; smallCover = false; coverScale = nil }
        if artBlur == true, old.artBlur != true, layout == PlayerLayout.fullArt.rawValue { layout = PlayerLayout.classic.rawValue }
        if smallCover == true, old.smallCover != true { layout = PlayerLayout.classic.rawValue; noCover = false }
        if noCover == true, old.noCover != true { layout = PlayerLayout.classic.rawValue; smallCover = false; coverScale = nil }
        // A long title rolls past or goes on over more lines, not both.
        if titleWraps == true, old.titleWraps != true { titleTicker = false; titleLaps = false; display = false }
        if titleTicker == true, old.titleTicker != true { titleWraps = false; titleLaps = false }
        if titleLaps == true, old.titleLaps != true { titleWraps = false; titleTicker = false }
        if display == true, old.display != true { titleWraps = false }
        // Now Playing shows one of them.
        if picture != nil, old.picture != picture { artBlur = false; calmPlayer = false }
        if picture == nil, old.picture != nil { bringCoverBack() }
        // The card look keeps "…" in the row this takes away.
        if quiet == true, old.quiet != true, chrome == PlayerChrome.uploadPage.rawValue { chrome = PlayerChrome.standard.rawValue }
        else if quiet == true, chrome == PlayerChrome.uploadPage.rawValue { quiet = false }
        // The song's name set big takes the place of the usual one; without it the usual one is back.
        let big = layers?.contains { $0.kind == .title } == true
        if big, old.layers?.contains(where: { $0.kind == .title }) != true { noTitle = true; display = false }
        if !big || display == true { noTitle = nil }
        // Words sung over the wave, and the old display, are part of the timeline.
        if noSeek == true, old.noSeek != true { display = false; waveScroll = false; waveBubbles = false; if seekBar == SeekBarStyle.arc.rawValue { seekBar = SeekBarStyle.line.rawValue } }
        else if noSeek == true, old.noSeek == true, seekBar != old.seekBar || display == true || waveScroll == true || waveBubbles == true { noSeek = false }
        dropHidden()
    }

    /// Your photo is the picture on Now Playing, in the cover's stead: nothing
    /// drawn from the cover may lie over it, or the page is left empty.
    var photoLeads: Bool { picture != nil && (noCover == true || pictureLit == true) }

    /// Without the photo there'd be no picture at all, unless the song's name is set big.
    mutating func bringCoverBack() {
        if noCover == true, layers?.contains(where: { $0.kind == .title }) != true { noCover = false }
    }

    mutating func dropHidden() {
        if photoLeads { calmPlayer = false; artBlur = false }
        if layout != PlayerLayout.classic.rawValue {
            if smallCover == true { smallCover = false }
            if noCover == true { noCover = false }
            // A disc is only made smaller for the big title over it.
            if layout != PlayerLayout.disc.rawValue || layers?.contains(where: { $0.kind == .title }) != true { coverScale = nil }
        }
        if coverScale == nil { coverX = nil; coverY = nil }
        if waveScroll == true, seekBar != SeekBarStyle.mirror.rawValue { waveScroll = false }
        if waveBubbles == true, waveScroll != true { waveBubbles = false }
        if artDrift == true, layout != PlayerLayout.fullArt.rawValue { artDrift = false }
        if artBlur == true, layout == PlayerLayout.fullArt.rawValue { artBlur = false }
        if display == true, seekBar != SeekBarStyle.line.rawValue || titleSpot != TitleSpot.belowCover.rawValue { display = false }
        if reflection == true, layout != PlayerLayout.classic.rawValue || noCover == true || smallCover == true || coverScale != nil { reflection = false }
        if tapToPlay == true, layout != PlayerLayout.fullArt.rawValue || chrome != PlayerChrome.uploadPage.rawValue { tapToPlay = false }
        if seekBar == SeekBarStyle.arc.rawValue, layout != PlayerLayout.disc.rawValue { seekBar = SeekBarStyle.line.rawValue }
    }

    /// A second colour for the background, on and off. At first the main colour,
    /// sunk into the background, so it goes with the rest.
    var fades: Bool? {
        get { fadeTo != nil }
        set {
            guard newValue == true else { fadeTo = nil; return }
            let from = Self.color(background) ?? Color(white: 0.07), to = Self.color(accent) ?? .purple
            fadeTo = from.under(to, 0.45).hex
            // The cover's colour would hide it on Now Playing.
            coverTint = false
        }
    }

    /// A choice of two, as an on and an off.
    var bigMenus: Bool? {
        get { menus == MenuStyle.sheet.rawValue }
        set { menus = (newValue == true ? MenuStyle.sheet : .native).rawValue }
    }

    /// A short line under the name, from the parts chosen.
    var summary: String {
        let cover = layout != nil && layout != PlayerLayout.classic.rawValue ? PlayerLayout(rawValue: layout ?? "")?.name
            : noCover == true ? "no cover" : smallCover == true || (coverScale ?? 1) < 0.95 ? "small cover" : "big cover"
        let parts = [picture == nil ? nil : "Your photo", cover, layers?.isEmpty == false ? "stickers" : nil,
                     seekBar == nil || seekBar == SeekBarStyle.line.rawValue ? nil : SeekBarStyle(rawValue: seekBar ?? "")?.name.lowercased(), glass == true ? "glass" : nil]
        let all = parts.compactMap { $0 }.joined(separator: ", ")
        return all.prefix(1).uppercased() + all.dropFirst()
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
    static func new(from look: Theme, both: Bool = false) -> ThemeEdit {
        let id = "custom-" + UUID().uuidString.prefix(8).lowercased()
        return ThemeEdit(spec: ThemeSpec(from: look, id: id, name: "My theme", both: both), isNew: true)
    }

    /// One of the owner's own, opened on the look the app shows now.
    static func own(_ spec: ThemeSpec) -> ThemeEdit {
        var spec = spec
        if spec.other != nil, (Theme.current(spec.id).scheme == .dark) != (spec.dark ?? true) { spec.turn() }
        return ThemeEdit(spec: spec, isNew: false)
    }
}

/// Settings > Themes > New theme (or Edit). Made to be looked at, like a
/// paint program: a big live Now Playing is the canvas; touch a part of it
/// (background, cover, title, seek bar, buttons) and its tools open below:
/// named colours, pictures of each style, switches that say what they do.
/// Drag the title, or a smaller cover, to move it. Start puts your own photo
/// first, as finished themes to pick from (PhotoMoods.swift).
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
    @State private var photoColours: (dark: Palette, bright: Palette)?
    @State private var movePicture = false
    /// The photo being picked is for a cut-out, not for the backdrop.
    @State private var photoCuts = false
    /// The photo being picked is one more for another day.
    @State private var photoDay = false
    /// The simple step after a photo is picked, and how it ended: nil is Cancel, true is "Use this".
    @State private var photoStep = false
    @State private var photoKeeps: Bool?
    /// Options few people miss wait behind one row in each tray. Stays as you left it.
    @AppStorage("editorMoreOptions") private var moreOpen = false
    /// The mood just touched, lit while its picture is being printed.
    @State private var moodComing: String?
    @State private var layerAt: Int?
    @State private var layerTab = LayerTab.letters
    /// Looks whose letters, colours and so on can be tried in a tray, a part at a time.
    @State private var tries: [EditorTool: [ThemeSpec]] = [:]
    @AppStorage("triesMade") private var triesMade = 0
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

    /// The simple maker first; the full set of tools for those who ask, and then
    /// it opens on those. A theme touched before keeps its look: no first step.
    @AppStorage("easyThemeMaker") private var easy = true

    @State private var wears = 0
    /// The simple maker's last step.
    @State private var naming = false

    private var canvas: some View {
        EditorCanvas(look: look, screen: screen, selected: easy && (naming || tool != .layers) ? .start : tool,
                     pick: { part, id in
                         if part == .colours { colour = ColourPart(part: id); readyColours = false }
                         withAnimation(.easeOut(duration: 0.15)) { tool = part }
                     },
                     moveTitle: { spot, side in change { $0.titleSpot = spot.rawValue; $0.titleSide = side.rawValue } },
                     moveCover: { place in change { $0.coverScale = place.scale; $0.coverX = place.x; $0.coverY = place.y; $0.smallCover = false } },
                     moveRow: { seek, by in change { if seek { $0.seekPlace = Theme.place($0.seekPlace, moved: by) } else { $0.buttonsPlace = Theme.place($0.buttonsPlace, moved: by) } } },
                     movePlay: { side in change { $0.buttonsSide = side == .middle ? nil : side.rawValue } },
                     layerAt: tool == .layers && !(easy && naming) ? layerAt : nil,
                     pickLayer: { layerAt = $0; lastWasMerge = false },
                     moveLayer: { at, x, y in change(merging: true) { $0.layer(at) { $0.x = x; $0.y = y } } },
                     layerMoved: { lastWasMerge = false })
    }

    private var maker: some View {
        ThemeMaker(spec: spec, look: look, tool: $tool, name: $spec.name, naming: $naming, screen: $screen, sticker: $layerAt, photo: photoColours, canUndo: !history.isEmpty,
                   dress: { $0.theme()?.followingCover(model.hasTrack ? cover.color : Sample.cover?.color) },
                   apply: { wear($0) }, tint: { hex in change(merging: true) { $0.accent = hex } }, undo: { undo() }, pickPhoto: { pick(leading: true) }, addPhoto: { pickDay() },
                   allTools: { screen = .nowPlaying; naming = false; easy = false }, tryIt: { test.start() }, save: { save() }, close: { dismiss() }) { canvas }
    }

    /// A whole new spec under the same name. A photo is printed first, off the
    /// main thread, so the picture changes at once.
    private func wear(_ new: ThemeSpec) {
        screen = .nowPlaying
        let start = history.count, asked = wears + 1
        wears = asked
        guard new.picture != nil else { return change { let name = $0.name; $0 = new; $0.name = name } }
        Task {
            _ = await Task.detached(priority: .userInitiated) {
                if new.pictureForm == PhotoForm.cut.rawValue, let id = new.picture { _ = OwnPicture.who(id) }
                return new.theme()?.ownPicture
            }.value
            // Only the last one asked for, and not after an Undo.
            guard wears == asked, history.count == start else { return }
            change { let name = $0.name; $0 = new; $0.name = name }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if easy { Boxed { maker } } else {
            titleBar
            HStack(spacing: 10) {
                Picker("Screen", selection: $screen) {
                    ForEach(CanvasScreen.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("canvasScreen")
                Button { test.start() } label: {
                    Text("Try it").font(.subheadline.weight(.bold)).fixedSize()
                        .padding(.horizontal, 14).frame(height: 36)
                        .background(look.switchOn, in: Capsule())
                        .foregroundStyle(look.switchOn.ink(preferring: .white))
                }
                .accessibilityLabel("Try this theme in the app")
                .accessibilityIdentifier("testTheme")
            }
            .padding(.horizontal, 16).padding(.top, 4)
            HStack(spacing: 4) {
            VStack(spacing: 14) {
                icon("arrow.uturn.backward", "Undo", id: "editorUndo", enabled: !history.isEmpty) { undo() }
                icon("arrow.uturn.forward", "Redo", id: "editorRedo", enabled: !redo.isEmpty) { redoLast() }
            }
            canvas
            VStack(spacing: 14) {
                icon(spec.dark == false ? "sun.max.fill" : "moon.fill", spec.dark == false ? "Light" : "Dark",
                     id: "editorLightDark", enabled: true) { change { $0.turn(); if $0.dark == false { $0.lightPlayer = true } else if $0.other == nil { $0.lightPlayer = false } } }
                icon("arrow.up.left.and.arrow.down.right", "Full size", id: "editorFullSize", enabled: true) { showFull = true }
                icon("wand.and.stars", "Simple", id: "simpleMaker", enabled: true) { easy = true }
            }
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .layoutPriority(1)
            toolBar
            ScrollViewReader { reader in
                VStack(spacing: 0) {
                    if !jumps.isEmpty || !quick.isEmpty { jumpRow(reader) }
                    if tool == .start, template?.hasPrefix("look-") == true { nextRow }
                    ScrollView(.vertical, showsIndicators: false) { tray }
                        // Each tray opens at its top.
                        // So does Stickers when one is added: its own tools come first.
                        .id(tool == .layers ? "layers \(spec.layers?.count ?? 0)" : tool.rawValue)
                }
            }
                .frame(height: max(230, PhoneShape.size.height * 0.36))
                // Fades out at the foot: there's more below.
                .mask(LinearGradient(stops: [.init(color: .black, location: 0.9), .init(color: .black.opacity(0.25), location: 1)], startPoint: .top, endPoint: .bottom))
                .frame(maxWidth: .infinity)
                .background(theme.tile.opacity(0.5))
            }
        }
        // Typing the name must not push the top bar off the screen: the
        // keyboard lies over the tray, and whatever doesn't fit goes under it.
        .frame(maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea(.keyboard)
        .background(theme.background.ignoresSafeArea())
        .tint(theme.text)
        .preferredColorScheme(theme.scheme)
        .task(id: spec.picture) {
            guard let id = spec.picture else { photoColours = nil; return }
            photoColours = await Self.colours(of: id)
        }
        .fullScreenCover(isPresented: $movePicture) {
            if let id = spec.picture, let image = OwnPicture.image(id) {
                PictureMover(look: look, image: image) { spot, fade in
                    change { $0.pictureX = spot.x; $0.pictureY = spot.y; $0.pictureZoom = spot.zoom; $0.pictureFade = fade }
                }
            }
        }
        .fullScreenCover(isPresented: $photoStep, onDismiss: endPhoto) {
            if let id = spec.picture, let image = OwnPicture.image(id) {
                PhotoStep(spec: spec, image: image, colours: photoColours, goesOn: easy,
                          dress: { $0.followingCover(model.hasTrack ? cover.color : Sample.cover?.color) }) { new, keeps in
                    change { $0 = new }
                    photoKeeps = keeps
                }
                .cleanTaps()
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
        if photoCuts { return cutOut(data) }
        if photoDay { return addDay(data) }
        let leads = photoLeads
        Task {
            // Off the main thread: a photo can be 50 megapixels.
            guard let id = await Task.detached(priority: .userInitiated, operation: { OwnPicture.keep(data) }).value else {
                model.say("That picture couldn't be opened", icon: "exclamationmark.circle"); return
            }
            let colours = leads ? await Self.colours(of: id) : nil
            // A face or a pet stays in the picture, clear of the buttons.
            let subject = await Task.detached(priority: .userInitiated) { Demo.subject ?? OwnPicture.image(id)?.cgImage.flatMap { PhotoSubject.find($0) } }.value
            let spot = subject.flatMap { box in OwnPicture.image(id).map { PictureSpot(keeping: box, of: $0.size, in: PhoneShape.size) } }
            if leads { photoColours = colours }
            change {
                $0.picture = id
                $0.pictureX = spot?.x; $0.pictureY = spot?.y; $0.pictureZoom = spot?.zoom
                // Only a photo that leads keeps its light: elsewhere the words can be anywhere.
                $0.pictureLit = nil; $0.pictureForm = nil
                guard leads else { return }
                PhotoMood.all[0].paint(&$0, photo: colours?.dark, day: colours?.bright)
            }
            // Full-screen art hides it on Now Playing: show a page that has it.
            if leads {
                screen = .nowPlaying
                // iOS's own picker has to be gone by then.
                try? await Task.sleep(for: .seconds(0.6))
                photoKeeps = nil
                photoStep = true
            } else if screen == .nowPlaying, look.layout == .fullArt { screen = .home }
        }
    }

    private func pickDay() {
        photoCuts = false; photoDay = true
        if let sample = Demo.picture { use(sample) } else { pickPicture = true }
    }

    private func addDay(_ data: Data) {
        photoDay = false
        Task {
            guard let id = await Task.detached(priority: .userInitiated, operation: { OwnPicture.keep(data) }).value else {
                model.say("That picture couldn't be opened", icon: "exclamationmark.circle"); return
            }
            let subject = await Task.detached(priority: .userInitiated) { Demo.subject ?? OwnPicture.image(id)?.cgImage.flatMap { PhotoSubject.find($0) } }.value
            let spot = subject.flatMap { box in OwnPicture.image(id).map { PictureSpot(keeping: box, of: $0.size, in: PhoneShape.size) } }
            change { $0.otherPhotos = Array((($0.otherPhotos ?? []) + [DayPhoto(id: id, x: spot?.x, y: spot?.y, zoom: spot?.zoom)]).prefix(ThemeSpec.mostPhotos - 1)) }
        }
    }

    private func cutOut(_ data: Data) {
        Task {
            guard let cut = await Task.detached(priority: .userInitiated, operation: { OwnPicture.cutOut(data) }).value else {
                model.say("Nothing in it stands out enough. Try one with a clear subject.", icon: "exclamationmark.circle"); return
            }
            var layer = ThemeLayer.fresh(.cutout)
            layer.photo = cut.id; layer.tall = cut.tall
            layer.size = min(layer.size, ThemeLayer.clearOfTitle / cut.tall)
            add([layer])
        }
    }

    private func endPhoto() {
        switch photoKeeps {
        case nil: undo()
        // In the simple maker the next step is next, and Save a touch away.
        case true: if easy { tool = .colours } else { save() }
        default: break
        }
    }

    private static func colours(of id: String) async -> (dark: Palette, bright: Palette)? {
        await Task.detached(priority: .userInitiated) { OwnPicture.image(id)?.cgImage.flatMap(PhotoColours.palettes) }.value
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
        HStack(spacing: 8) {
            BarIcon(systemName: "chevron.left", label: "Back") { dismiss() }
                .fontWeight(.semibold).accessibilityIdentifier("BackButton")
            TextField("Name", text: $spec.name)
                .font(.headline).multilineTextAlignment(.center)
                .padding(.horizontal, 10).frame(height: 36)
                .background(theme.tile, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .submitLabel(.done)
                .accessibilityLabel("Theme name")
                .accessibilityIdentifier("themeName")
            if !isNew { moreMenu }
            BarButton("Save", bold: true) { save() }
                .disabled(!hasName)
                .accessibilityIdentifier("saveTheme")
        }
        .padding(.horizontal, 8)
        .frame(height: 44)
        .asks("Delete \(spec.name)?", isPresented: $confirmDelete) {
            Button("Delete theme", role: .destructive) { delete() }
        } message: {
            Text("You can undo this on the Themes page.")
        }
    }

    /// Share or delete a theme already saved.
    private var moreMenu: some View {
        Menu {
            Section("Shares colors and parts only, never your picture or account") {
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

    private var discArt: some View {
        LinearGradient(colors: [look.switchOn, look.tile], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// One page choice as a titled row of chips. Picking one shows the page
    /// it changes, so there is always something to see.
    private func choices<Choice: ScreenChoice>(_ title: String, _ kind: Choice.Type, _ key: WritableKeyPath<ThemeSpec, String?>,
                                               _ id: String, on page: CanvasScreen) -> some View {
        extras(title) {
            ForEach(Choice.allCases.filter { shows("\(id)-\($0.rawValue)", chosen: spec[keyPath: key] == $0.rawValue) }, id: \.self) { choice in
                PictureChip(on: (spec[keyPath: key] ?? Choice.allCases[0].rawValue) == choice.rawValue, label: choice.name, id: "\(id)-\(choice.rawValue)") {
                    if let rows = choice as? RowStyle { RowsPicture(style: rows) } else if let bar = choice as? BarStyle { BarPicture(style: bar, look: look).scaleEffect(0.82).frame(width: 46, height: 22) } else { Image(systemName: choice.symbol).font(.title3) }
                } action: { screen = page; change { $0[keyPath: key] = choice.rawValue } }
            }
        }
    }

    /// A titled group of choices, wrapping so none hides past the edge.
    private func extras<Row: View>(_ title: String, least: CGFloat = 62, @ViewBuilder _ row: () -> Row) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(theme.dim)
            WrapRow(least: least) { row() }
        }
        .padding(.horizontal, 16)
        .id("part-" + title)
    }

    /// A titled group of on/off options, each with what it does.
    private func switches<Row: View>(_ title: String, @ViewBuilder _ row: () -> Row) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(theme.dim).padding(.bottom, 2)
            row()
        }
        .padding(.horizontal, 16)
        .id("part-" + title)
    }

    /// The tray's lesser options, behind one row that says what they are.
    @ViewBuilder private func rare<Row: View>(_ what: String, on: [Bool] = [], @ViewBuilder _ row: () -> Row) -> some View {
        let lit = on.filter { $0 }.count
        Button { withAnimation(.easeOut(duration: 0.2)) { moreOpen.toggle() } } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(moreOpen ? "Fewer options" : "More options").font(.subheadline.weight(.semibold)).foregroundStyle(theme.text)
                    if !moreOpen { Text(lit > 0 ? "\(what). \(lit) on" : what).font(.caption).foregroundStyle(theme.dim).multilineTextAlignment(.leading) }
                }
                Spacer(minLength: 8)
                Image(systemName: moreOpen ? "chevron.up" : "chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(theme.dim).accessibilityHidden(true)
            }
            .padding(.horizontal, 14).frame(minHeight: 52)
            .background(theme.tile, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("moreOptions")
        .padding(.horizontal, 16)
        if moreOpen { row() }
    }

    /// One choice among others that few would miss; in sight when it's the one in use.
    private func shows(_ id: String, chosen: Bool) -> Bool { moreOpen || chosen || !["bar-metal", "play-metal"].contains(id) }

    /// An on/off option: the whole row flips it. `on`: the page it shows on.
    private func toggle(_ label: String, _ note: String, _ symbol: String, id: String, _ key: WritableKeyPath<ThemeSpec, Bool?>, on page: CanvasScreen? = nil) -> some View {
        switchRow(label, note, symbol, id: id, on: spec[keyPath: key] == true) {
            if let page { screen = page }
            change { $0[keyPath: key] = !($0[keyPath: key] ?? false) }
        }
    }

    private func switchRow(_ label: String, _ note: String, _ symbol: String, id: String, on: Bool, flip: @escaping () -> Void) -> some View {
        Button(action: flip) {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.body).frame(width: 26).foregroundStyle(theme.text)
                VStack(alignment: .leading, spacing: 1) {
                    Text(label).font(.subheadline.weight(.semibold)).foregroundStyle(theme.text)
                    Text(note).font(.caption).foregroundStyle(theme.dim).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 8)
                Toggle("", isOn: .constant(on)).labelsHidden().fixedSize().environment(\.theme, look).allowsHitTesting(false)
            }
            .frame(minHeight: 50).contentShape(Rectangle())
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label).accessibilityHint(note).accessibilityValue(on ? "On" : "Off")
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier(id)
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
        case .layers:
            screen = .nowPlaying
            if layerAt == nil, let layers = spec.layers, !layers.isEmpty { layerAt = layers.count - 1 }
        default: break
        }
    }

    /// Beside the picture, with its name under it.
    private func icon(_ name: String, _ label: String, id: String, enabled: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: name).font(.body.weight(.semibold))
                    .frame(width: 40, height: 40)
                    .background(theme.tile, in: Circle())
                Text(label).font(.system(size: 10, weight: .semibold)).lineLimit(1)
            }
            .frame(width: 54)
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
            ForEach(EditorTool.allCases) { item in
                Button {
                    open(item)
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: item.icon).accessibilityHidden(true).font(.system(size: 18, weight: .semibold))
                        Text(item.title).font(.system(size: 10, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 1)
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

    /// The long trays' parts by a short name, to go straight to one.
    private var jumps: [(name: String, part: String)] {
        switch tool {
        case .title: [("Place", "Where the song's title goes"), ("All text", "Letters everywhere else")]
        case .pages: [("Home", "Home"), ("Library", "Library"), ("Albums", "Playlist and album pages"), ("Rows", "Rows"), ("Bar", "Bottom bar")]
            + (moreOpen ? [("Titles", "Section titles"), ("Tabs", "Tabs over lists")] : [])
        case .layers: spec.layers?.isEmpty == false ? [] : [("Your photo, the title", "Out of your photo, or the song's own name"), ("Ready sets", "Start from a ready set"), ("Shapes", "Or add a shape, then drag it in the picture")]
        default: []
        }
    }

    /// Where to go from a finished look: always in sight, however far down it was picked.
    private var nextRow: some View {
        HStack(spacing: 8) {
            Text("Now change its").font(.caption.weight(.semibold)).foregroundStyle(theme.dim)
            ForEach([EditorTool.colours, .cover, .title], id: \.self) { next in
                Chip(title: next.title, on: false) { open(next) }.accessibilityIdentifier("next-\(next.rawValue)")
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16).frame(height: 48)
    }

    /// The title as big lettering is still the title: Text has its tools too.
    private var titleLayer: Int? { spec.layers?.firstIndex { $0.kind == .title } }
    private var quick: [QuickTool] {
        if tool == .title, let at = titleLayer { return QuickTool.all(for: .layers, look: look, layer: at) }
        return QuickTool.all(for: tool, look: look, layer: layerAt)
    }

    /// The touched part's own steps first, then the way to the rest of its tray.
    private func jumpRow(_ reader: ScrollViewProxy) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                if !quick.isEmpty {
                    QuickRow(tools: quick, works: { one in var next = spec; one.act(&next); return next != spec }) { one in
                        if tool != .layers { screen = .nowPlaying }
                        change { one.act(&$0) }
                        if one.id == "remove" { layerAt = spec.layers.map { min(layerAt ?? 0, $0.count - 1) } }
                    }
                    .padding(.trailing, 8)
                }
                ForEach(jumps, id: \.part) { jump in
                    Button { withAnimation(.easeInOut(duration: 0.25)) { reader.scrollTo("part-" + jump.part, anchor: .top) } } label: {
                        Text(jump.name).font(.caption.weight(.semibold)).foregroundStyle(theme.text)
                            .padding(.horizontal, 6).frame(height: 28)
                            .background(theme.tile, in: Capsule())
                            .frame(height: 40).contentShape(Rectangle())
                    }
                    .accessibilityLabel("Go to \(jump.name)")
                    .accessibilityIdentifier("jump-\(jump.name)")
                }
            }
            .padding(.horizontal, 16)
        }
        .frame(height: 44)
    }

    private var tray: some View { Boxed { trayParts } }
    @ViewBuilder private var trayParts: some View {
        switch tool {
        case .start:
            VStack(alignment: .leading, spacing: 14) {
                mixRow
                if spec.picture != nil {
                    // The photo itself first, then what it's dressed as.
                    pictureTools
                    extras("Your photo, in a mood", least: 74) { ForEach(PhotoMood.all) { moodChip($0) } }
                    pictureNote
                }
                extras("Or a finished look", least: 74) {
                    ForEach(StarterLook.all) { lookChip($0) }
                }
                extras("Or any theme", least: 74) {
                    ForEach(Theme.everything.filter { ThemeSpec.kept($0.id) != spec.id }) { templateChip($0) }
                }
                Text("Touch any part of the picture above to change that part.").font(.caption).foregroundStyle(theme.dim).padding(.horizontal, 16)
            }
            .padding(.vertical, 10)
        case .colours:
            VStack(alignment: .leading, spacing: 8) {
                tryRow
                HStack(spacing: 8) {
                    Chip(title: "One by one", on: !readyColours) { readyColours = false }.accessibilityIdentifier("colours-each")
                    Chip(title: "Ready sets", on: readyColours) { readyColours = true }.accessibilityIdentifier("colours-ready")
                }
                .padding(.horizontal, 16)
                if readyColours {
                    WrapRow(least: 66) {
                        if let photoColours { paletteChip(photoColours.dark); paletteChip(photoColours.bright) }
                        ForEach(Palette.friendly) { paletteChip($0) }
                    }
                    .padding(.horizontal, 16)
                } else {
                    HStack(spacing: 0) { ForEach(ColourPart.allCases) { colourChip($0) } }.padding(.horizontal, 10)
                    Text(colour.paints).font(.caption).foregroundStyle(theme.dim).padding(.horizontal, 16)
                        .accessibilityIdentifier("colourPaints")
                    SwatchRow(label: colour.name, hex: binding(colour.key)).padding(.horizontal, 16)
                        .id(colour)
                    if colour == .background {
                        switches("A second color") {
                            toggle("Fade into another color", "From the top of the screen to its foot", "square.bottomhalf.filled", id: "bg-fade", Self.fades)
                        }
                        if spec.fadeTo != nil {
                            SwatchRow(label: "Second color", hex: Binding(get: { spec.fadeTo ?? "" }, set: { new in change { $0.fadeTo = new } }), fromCover: false)
                                .padding(.horizontal, 16)
                        }
                    }
                    switches("From the music") {
                        toggle("Cover's color", "Now Playing takes the album's color", "photo.fill", id: "bg-cover", \.coverTint, on: .nowPlaying)
                    }
                    switches("Day and night") {
                        toggle("Light and dark", "Two sets of colors; the sun and moon turn to the other", "circle.lefthalf.filled", id: "twoLooks", \.twoLooks)
                    }
                }
            }
            .padding(.vertical, 8)
        case .pages:
            VStack(alignment: .leading, spacing: 12) {
                choices("Home", HomeStyle.self, \.home, "home", on: .home)
                if spec.picture != nil || spec.layers?.isEmpty == false {
                    switches("On top of Home") {
                        toggle(spec.picture != nil ? "Your photo" : "Your stickers", "Clear, with the lists under it", "photo.on.rectangle", id: "home-art", \.homeArt, on: .home)
                    }
                }
                switches("Home's color") {
                    toggle("From the cover", "The top of Home in the color of the song playing", "paintpalette", id: "home-wash", \.homeWash, on: .home)
                }
                choices("Library", LibraryStyle.self, \.library, "library", on: .library)
                choices("Playlist and album pages", HeaderStyle.self, \.header, "header", on: .album)
                switches("Artist pages") {
                    toggle("Name in the middle", "A tall picture and one big play button", "person.crop.square", id: "artist-middle", \.artistPage, on: .album)
                }
                choices("Rows", RowStyle.self, \.rows, "rows", on: .library)
                choices("Bottom bar", BarStyle.self, \.bar, "bar", on: .library)
                switches("How it moves") {
                    toggle("Bar shrinks", "Down a page, player and tabs become one small bar", "arrow.down.right.and.arrow.up.left", id: "bar-folds", \.barFolds, on: .library)
                    if #available(iOS 18.0, *) { toggle("Player grows open", "Out of the small player, and back into it", "arrow.up.left.and.arrow.down.right", id: "player-grows", \.playerGrows, on: .library) }
                    toggle("Queue in the player", "The list opens on the cover's colors, buttons stay", "list.bullet.rectangle", id: "queue-inside", \.queueInside, on: .library)
                }
                rare("Lines, stripes and marks on rows, section titles, tabs, icons",
                     on: [spec.rowLines, spec.stripes, spec.songLengths, spec.coverBars, spec.pillMini, spec.outlineIcons].map { $0 == true }) {
                switches("On rows") {
                    toggle("Lines", "A thin line between songs", "rectangle.split.1x2", id: "rows-lines", \.rowLines, on: .album)
                    toggle("Stripes", "Every other row a little lighter", "line.3.horizontal", id: "rows-stripes", \.stripes, on: .album)
                    toggle("Song lengths", "Minutes at the end of each row", "clock", id: "rows-lengths", \.songLengths, on: .album)
                    toggle("Playing mark on cover", "Moving bars on what's playing", "waveform", id: "rows-bars", \.coverBars, on: .home)
                }
                choices("Section titles", HeadingStyle.self, \.headings, "headings", on: .home)
                choices("Tabs over lists", TabsStyle.self, \.tabs, "tabs", on: .library)
                switches("Foot of the app") {
                    toggle("Round mini player", "The small player as a pill", "capsule", id: "bar-pill", \.pillMini, on: .library)
                    toggle("Thin icons", "Outlined, not filled in", "house", id: "bar-outline", \.outlineIcons, on: .library)
                }
                }
            }
            .padding(.vertical, 12)
        case .background:
            VStack(alignment: .leading, spacing: 12) {
                extras("A photo behind everything") {
                    PictureChip(on: spec.picture != nil, label: spec.picture == nil ? "Your photo" : "Another photo", id: "bg-picture") {
                        Image(systemName: "photo.on.rectangle.angled").font(.title3)
                    } action: { pick(leading: spec.picture == nil) }
                    if spec.picture != nil {
                        ForEach(PictureLook.allCases) { style in
                            PictureChip(on: look.pictureLook == style, label: style.name, id: "print-\(style.rawValue)") {
                                PrintPicture(look: look, style: style)
                            } action: { change { $0.pictureLook = style.rawValue } }
                        }
                    }
                }
                if spec.picture != nil { pictureTools }
                switches("On top of it") {
                    toggle("Worn paper", "From fine specks to scratches and folds", "circle.dotted", id: "bg-grain", \.grain)
                }
                if spec.grain == true {
                    slider("How worn", "New", "Old", id: "wearSlider", Grain.range, get: spec.wear ?? Grain.usual) { $1.wear = $0 }
                }
                switches("Bars and boxes") {
                    toggle("Frosted glass", "Bars and boxes you can see through", "square.on.square.dashed", id: "bg-glass", \.glass)
                }
                // Blur and calm paint over a photo that leads; then there's nothing to switch.
                if spec.dark == false || !spec.photoLeads {
                switches("Behind the song playing") {
                    if spec.dark == false {
                        toggle("Light player", "Now Playing as light as your pages", "sun.max", id: "bg-light", \.lightPlayer, on: .nowPlaying)
                    }
                    if !spec.photoLeads {
                    if (spec.layout ?? "classic") == "classic" {
                        toggle("Cover to the edges", "Fills the top of the screen, over one color of its own", "rectangle.tophalf.inset.filled", id: "bg-edges", \.coverEdges, on: .nowPlaying)
                    }
                    if spec.dark != false {
                        toggle("Lit by the cover", "A dark page in the cover's own light, and big lyrics", "light.max", id: "bg-lit", \.litRoom, on: .nowPlaying)
                    }
                    toggle("Blurred cover", "The album cover, big and out of focus", "drop.halffull", id: "bg-blur", \.artBlur, on: .nowPlaying)
                    toggle("Calm player", "Quiet cover colors, plain sliders, your headphones' name", "circle.lefthalf.filled", id: "bg-calm", \.calmPlayer, on: .nowPlaying)
                    }
                }
                }
            }
            .padding(.vertical, 12)
        case .layers: layersTray
        case .cover:
            VStack(alignment: .leading, spacing: 12) {
                tryRow
                extras("Layout") {
                    layoutChip("Big cover", "layout-classic", on: look.layout == .classic && !look.noCover && look.coverPlace == nil) {
                        LayoutPicture(layout: .classic, accent: look.switchOn)
                    } _: { $0.layout = PlayerLayout.classic.rawValue; $0.smallCover = false; $0.noCover = false; $0.coverScale = nil }
                    layoutChip("Small cover", "layout-small", on: look.layout == .classic && look.smallCover && look.coverOwn == nil) {
                        VStack(alignment: .leading, spacing: 3) {
                            Spacer(minLength: 0)
                            RoundedRectangle(cornerRadius: 2).fill(look.switchOn).frame(width: 12, height: 12)
                            Capsule().frame(width: 24, height: 3)
                        }
                        .padding(.bottom, 8)
                    } _: { $0.smallCover = true; $0.coverScale = nil }
                    layoutChip("Full screen", "layout-fullArt", on: look.layout == .fullArt) {
                        LayoutPicture(layout: .fullArt, accent: look.switchOn)
                    } _: { $0.layout = PlayerLayout.fullArt.rawValue }
                    layoutChip("No cover", "layout-none", on: look.layout == .classic && look.noCover) {
                        VStack(spacing: 3) { Capsule().frame(width: 30, height: 4); Capsule().frame(width: 18, height: 3) }
                    } _: { $0.noCover = true }
                    // Which disc spins; picking one shows the disc.
                    ForEach(DiscStyle.allCases) { style in
                        layoutChip(style.name, "disc-\(style.rawValue)", on: look.layout == .disc && look.discStyle == style) {
                            DiscFace(style: style) { discArt }.frame(width: 36, height: 36)
                        } _: { $0.discStyle = style.rawValue; $0.layout = PlayerLayout.disc.rawValue }
                    }
                }
                if look.layout == .classic, !look.noCover {
                    slider("Size", "Small", "Past the edges", id: "coverSize", CoverPlace.scales, get: look.coverPlace?.scale ?? 1) { new, spec in
                        let from = look.coverPlace ?? CoverPlace(scale: 1, x: 0.5, y: 0.5)
                        // Full width is the big cover again; past it, it runs off the sides.
                        if abs(new - 1) < 0.03 { spec.coverScale = nil } else { spec.coverScale = new; spec.coverX = from.x; spec.coverY = from.y }
                        spec.smallCover = false
                    }
                    if look.coverPlace != nil {
                        Text("Drag the cover in the picture above to move it.").font(.caption).foregroundStyle(theme.dim).padding(.horizontal, 16)
                    }
                }
                if look.layout == .classic, !look.noCover {
                    extras("Printed in") {
                        // White words would print it in black and white once more.
                        ForEach(CoverInk.allCases.filter { $0 != .words || look.coverInk == .words || look.text.colourful }) { ink in
                            PictureChip(on: look.coverInk == ink, label: ink.name, id: "ink-\(ink.rawValue)") {
                                discArt.frame(width: 30, height: 30).clipShape(RoundedRectangle(cornerRadius: 4))
                                    .modifier(CoverDress(theme: look.with { $0.coverInk = ink; $0.coverTurn = 0 }))
                            } action: { screen = .nowPlaying; change { $0.coverInk = ink == .natural ? nil : ink.rawValue } }
                        }
                    }
                }
                slider("Corners", "Square", "Round", id: "cornerSlider", 0...24, get: spec.radius ?? 6) { $1.radius = $0.rounded() }
                rare("Corners everywhere, reflection, tap to play", on: [spec.oneShape, spec.reflection, spec.artDrift, spec.tapToPlay].map { $0 == true }) {
                switches("Everywhere") {
                    toggle("Same corners everywhere", "The small player and the play buttons too", "square.on.square", id: "one-shape", \.oneShape, on: .album)
                }
                switches("Extras") {
                    toggle("Reflection", "The cover mirrored under itself", "square.bottomhalf.filled", id: "cover-reflection", \.reflection, on: .nowPlaying)
                    if look.layout == .fullArt { toggle("Slow zoom", "The full-screen cover drifts as it plays", "arrow.up.left.and.arrow.down.right", id: "cover-drift", \.artDrift, on: .nowPlaying) }
                    toggle("Tap cover to play", "The cover is the play button", "hand.tap", id: "cover-tap", \.tapToPlay, on: .nowPlaying)
                }
                }
            }
            .padding(.vertical, 12)
        case .title:
            VStack(alignment: .leading, spacing: 12) {
                tryRow
                extras("Letters of titles") {
                    ForEach(TitleFace.allCases) { face in
                        PictureChip(on: look.titleFace == face, label: face.name, id: "face-\(face.rawValue)") {
                            Text("Aa").font(face.uiFont(22).map { Font($0) } ?? .system(size: 22, weight: .bold, design: look.fontDesign)).lineLimit(1).fontDesign(nil)
                        } action: { change { $0.titleFace = face.rawValue; if let at = titleLayer { $0.layer(at) { $0.face = nil } } } }
                    }
                }
                extras("Size of titles") {
                    ForEach(TitleSize.allCases) { size in
                        PictureChip(on: look.titleSize == size && !look.noTitle, label: size.name, id: "size-\(size.rawValue)") {
                            Text("A").font(.system(size: 14 * size.scale, weight: .bold))
                        } action: {
                            // Few long titles fit on one line that big.
                            change { $0.titleSize = size.rawValue; if size != .regular, $0.titleTicker != true, $0.titleLaps != true, $0.display != true { $0.titleWraps = true } }
                        }
                    }
                    // As big as the page: a layer, so its tools are those of the stickers.
                    PictureChip(on: look.noTitle, label: "Whole page", id: "size-poster") {
                        LayerPicture(layer: ThemeLayer(shape: "title", colour: "text"), look: look)
                    } action: {
                        if let at = spec.layers?.firstIndex(where: { $0.kind == .title }) { layerAt = at }
                        else if (spec.layers?.count ?? 0) < ThemeLayer.most { add([.fresh(.title)]) } else { return }
                        withAnimation(.easeOut(duration: 0.15)) { tool = .layers }
                    }
                }
                bendChips("Bend the title", titleLayer)
                if let at = titleLayer, let layer = spec.layers?[at] {
                    blockTools(layer, at)
                    spacing(layer, at)
                }
                switches("How they're written") {
                    toggle("Capitals", "ALL IN BIG LETTERS", "textformat", id: "title-caps", \.titleCaps)
                    toggle("On more lines", "A long title goes on below, up to three lines", "text.append", id: "title-wraps", \.titleWraps, on: .nowPlaying)
                }
                extras("Where the song's title goes") {
                    ForEach(TitleSpot.allCases) { spot in
                        PictureChip(on: look.titleSpot == spot, label: spot.name, id: "title-\(spot.rawValue)") {
                            Image(systemName: spot.symbol).font(.title3)
                        } action: { screen = .nowPlaying; change { $0.titleSpot = spot.rawValue } }
                    }
                }
                extras("Which side") {
                    ForEach(TitleSide.allCases) { side in
                        PictureChip(on: look.titleSide == side, label: side.name, id: "side-\(side.rawValue)") {
                            Image(systemName: side.symbol).font(.title3)
                        } action: { screen = .nowPlaying; change { $0.titleSide = side.rawValue } }
                    }
                }
                extras("Letters everywhere else") {
                    ForEach(TextLetters.all) { letters in
                        PictureChip(on: TextLetters.of(look).id == letters.id, label: letters.name, id: "font-\(letters.id)") {
                            Text("Aa").font(.system(size: 22, weight: .bold, design: letters.design)).fontDesign(nil).fontWidth(letters.width)
                        } action: { change { $0.font = letters.id } }
                    }
                }
                switches("While it plays") {
                    toggle("Line being sung", "The words, as they're sung", "quote.bubble", id: "title-lyric", \.liveLyric, on: .nowPlaying)
                }
                if spec.liveLyric == true { LyricNote().padding(.horizontal, 16) }
                rare("The artist's own letters, size of all words, strips, a ticker, a pale screen",
                     on: [(spec.artistFace ?? "same") != "same", spec.titleTags == true, spec.titleTicker == true, spec.titleLaps == true, spec.display == true]) {
                extras("Letters of the artist's name") {
                    ForEach(TitleFace.allCases) { face in
                        PictureChip(on: look.artistFace == face, label: face.name, id: "artist-\(face.rawValue)") {
                            Text("Aa").font(face.uiFont(18).map { Font($0) } ?? .system(size: 18, design: look.fontDesign)).lineLimit(1).fontDesign(nil)
                        } action: { screen = .nowPlaying; change { $0.artistFace = face == .same ? nil : face.rawValue } }
                    }
                }
                extras("Size of all words") {
                    ForEach(TextSize.allCases) { size in
                        PictureChip(on: look.textSize == size, label: size.name, id: "text-\(size.rawValue)") {
                            Text("A").font(.system(size: size.sample, weight: .bold))
                        } action: { change { $0.textSize = size.rawValue } }
                    }
                }
                switches("Extras") {
                    toggle("On black strips", "Title and artist on black labels", "tag", id: "title-tags", \.titleTags, on: .nowPlaying)
                    toggle("Long ones go round", "Once round, a rest, and again", "arrow.2.squarepath", id: "title-laps", \.titleLaps, on: .nowPlaying)
                    toggle("Long ones roll past", "Without stopping, like a news ticker", "arrow.left.and.right", id: "title-ticker", \.titleTicker, on: .nowPlaying)
                    toggle("In a pale screen", "Like an old music player's display", "rectangle.inset.filled", id: "title-display", \.display, on: .nowPlaying)
                }
                }
            }
            .padding(.vertical, 12)
        case .seek:
            VStack(alignment: .leading, spacing: 12) {
                tryRow
                extras("How far the song is") {
                    ForEach(SeekBarStyle.allCases) { style in
                        PictureChip(on: (spec.seekBar ?? "line") == style.rawValue, label: style.name, id: "seek-\(style.rawValue)") {
                            SeekPreview(look: look.with { $0.seekBar = style }).frame(width: 52)
                        } action: { screen = .nowPlaying; change { $0.seekBar = style.rawValue } }
                    }
                }
                if [.wave, .mirror].contains(look.seekBar), spec.noSeek != true { switches("Waveform") {
                    toggle("Slides past", "The waveform moves, not the mark", "waveform.path", id: "seek-scroll", \.waveScroll, on: .nowPlaying)
                    toggle("Lyrics over it", "Words float over the waveform", "text.bubble", id: "seek-lane", \.waveBubbles, on: .nowPlaying)
                }
                }
                if spec.waveBubbles == true { LyricNote().padding(.horizontal, 16) }
                extras("Moves with the music") {
                    ForEach(VisualizerStyle.allCases) { style in
                        PictureChip(on: look.visualizer == style, label: style.name, id: "visual-\(style.rawValue)") {
                            VisualizerPicture(style: style, look: look)
                        } action: { screen = .nowPlaying; change { $0.visualizer = style == .none ? nil : style.rawValue; if style == .none { $0.miniVisualizer = nil } } }
                    }
                }
                if look.visualizer != .none {
                    switches("Visualizer") {
                        toggle("Mini player too", "Behind the small player", "rectangle.bottomthird.inset.filled", id: "visual-mini", \.miniVisualizer, on: .home)
                    }
                }
            }
            .padding(.vertical, 12)
        case .buttons:
            VStack(alignment: .leading, spacing: 12) {
                tryRow
                extras("Play button") {
                    ForEach(PlayButtonStyle.allCases.filter { shows("play-\($0.rawValue)", chosen: spec.playButton == $0.rawValue) }) { style in
                        PictureChip(on: (spec.playButton ?? "white") == style.rawValue, label: style.name, id: "play-\(style.rawValue)") {
                            PlayPicture(style: style, accent: look.switchOn, radius: look.coverRadius)
                        } action: { screen = .nowPlaying; change { $0.playButton = style.rawValue } }
                    }
                }
                extras("Like button") {
                    ForEach(LikeMark.allCases) { mark in
                        PictureChip(on: look.mark == mark, label: mark.name, id: "like-\(mark.rawValue)") {
                            Image(systemName: mark.symbol(true)).font(.title2).foregroundStyle(look.switchOn)
                        } action: { screen = .nowPlaying; change { $0.likeMark = mark.rawValue } }
                    }
                }
                extras("Where Play sits (or drag it in the picture)") {
                    ForEach(TitleSide.allCases) { side in
                        PictureChip(on: look.buttonsSide == side, label: side.name, id: "buttons-\(side.rawValue)") {
                            HStack(spacing: 4) {
                                if side == .left { Circle().frame(width: 18, height: 18) }
                                Image(systemName: "backward.fill"); if side == .middle { Circle().frame(width: 18, height: 18) }; Image(systemName: "forward.fill")
                                if side == .right { Circle().frame(width: 18, height: 18) }
                            }
                            .font(.system(size: 8))
                        } action: { screen = .nowPlaying; change { $0.buttonsSide = side == .middle ? nil : side.rawValue } }
                    }
                }
                extras("Buttons round the song") {
                    ForEach(PlayerChrome.allCases) { chrome in
                        PictureChip(on: look.chrome == chrome, label: chrome.name, id: "chrome-\(chrome.rawValue)") {
                            ChromePicture(chrome: chrome, look: look).scaleEffect(chrome == .uploadPage ? 1 : 0.7).frame(width: 46, height: 30)
                        } action: { screen = .nowPlaying; change { $0.chrome = chrome.rawValue } }
                    }
                }
                slider("Size of the buttons", "Small", "Big", id: "buttonSize", 0...1, get: spec.buttonSize ?? Theme.usualButtons) { v, s in s.buttonSize = v }
                switches("Under them") {
                    toggle("Speed ruler", "Drag it to change the speed; it moves with the music", "ruler", id: "buttons-speed", \.speedLine, on: .nowPlaying)
                    toggle("Only small icons", "Speed, words, device and queue in one row, nothing below", "ellipsis.rectangle", id: "buttons-quiet", \.quiet, on: .nowPlaying)
                }
                rare("Volume slider, big menus", on: [spec.volumeBar == true]) {
                switches("Extras") {
                    toggle("Volume", "A volume slider under the buttons", "speaker.wave.2", id: "buttons-volume", \.volumeBar, on: .nowPlaying)
                    toggle("Big menus", "“…” opens a sheet with big rows", "rectangle.bottomhalf.inset.filled", id: "buttons-sheet", Self.bigMenus)
                }
                }
            }
            .padding(.vertical, 12)
        }
    }

    /// An option kept as a name, switched on and off like the others.
    private static let fades: WritableKeyPath<ThemeSpec, Bool?> = \.fades
    private static let bigMenus: WritableKeyPath<ThemeSpec, Bool?> = \.bigMenus

    /// A choice of where the cover is, shown on Now Playing.
    private func layoutChip<Picture: View>(_ label: String, _ id: String, on: Bool, @ViewBuilder _ picture: @escaping () -> Picture,
                                           _ edit: @escaping (inout ThemeSpec) -> Void) -> some View {
        PictureChip(on: on, label: label, id: id, picture: picture) { screen = .nowPlaying; change(edit) }
    }

    /// A slider with its name and what each end means.
    private func slider(_ title: String, _ low: String, _ high: String, id: String, _ range: ClosedRange<Double>, get: Double,
                        _ set: @escaping (Double, inout ThemeSpec) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(theme.dim)
            HStack(spacing: 10) {
                Text(low).font(.caption).foregroundStyle(theme.dim)
                Slider(value: Binding(get: { get }, set: { new in change(merging: true) { set(new, &$0) } }), in: range)
                    .tint(look.switchOn).accessibilityLabel(title).accessibilityIdentifier(id)
                Text(high).font(.caption).foregroundStyle(theme.dim)
            }
        }
        .padding(.horizontal, 16)
    }

    /// Your photo as a finished theme.
    private func moodChip(_ mood: PhotoMood) -> some View {
        var own = spec
        mood.paint(&own, photo: photoColours?.dark, day: photoColours?.bright)
        let chosen = own == spec
        return Button {
            let after = own.theme()
            moodComing = mood.id
            Task {
                // Printed first, off the main thread, so the picture changes at once.
                _ = await Task.detached(priority: .userInitiated) { after?.ownPicture }.value
                // Another was touched meanwhile: that one counts.
                guard moodComing == mood.id else { return }
                moodComing = nil
                change { mood.paint(&$0, photo: photoColours?.dark, day: photoColours?.bright) }
            }
        } label: {
            VStack(spacing: 6) {
                MoodPicture(look: own.theme() ?? look).frame(width: 72, height: 110)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(chosen ? look.switchOn : theme.dim.opacity(0.3), lineWidth: chosen ? 3 : 1))
                Text(mood.name).font(.caption2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8).foregroundStyle(theme.text)
            }
        }
        .accessibilityLabel(mood.name).accessibilityAddTraits(chosen ? .isSelected : [])
        .accessibilityIdentifier("mood-\(mood.id)")
    }

    private func pick(leading: Bool, cutting: Bool = false) {
        photoLeads = leading; photoCuts = cutting; photoDay = false
        if let sample = Demo.picture { use(sample) } else { pickPicture = true }
    }

    /// Your photo as the whole idea of the theme: behind it, with colours to
    /// match and the cover out of its way.
    /// A whole new look at every tap; what's lit stays as it is.
    private var mixRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                photoCard
                startButton("Surprise me", "A new look with every tap", "dice.fill") { look.switchOn } _: { Haptics.tick(); mixIt() }
                    .foregroundStyle(look.switchOn.ink(preferring: .white))
                    .accessibilityIdentifier("editorMix")
            }
            if !recentMixes.isEmpty {
                WrapRow(least: 58) { ForEach(recentMixes, id: \.n) { recentChip($0.n, $0.spec) } }
                Text("Keep these in the next mix").font(.caption.weight(.semibold)).foregroundStyle(theme.dim)
                WrapRow(least: 96) {
                    ForEach(MixKeep.allCases) { part in
                        let on = mixKeep.contains(part)
                        Button { if on { mixKeep.remove(part) } else { mixKeep.insert(part) } } label: {
                            Label(part.name, systemImage: on ? "lock.fill" : "lock.open").font(.caption.weight(.semibold)).lineLimit(1)
                                .frame(maxWidth: .infinity, minHeight: 36)
                                .background(on ? theme.text : theme.tile, in: Capsule())
                                .foregroundStyle(on ? theme.background : theme.text)
                        }
                        .accessibilityLabel("Keep my \(part.name.lowercased())").accessibilityAddTraits(on ? .isSelected : [])
                        .accessibilityIdentifier("mixKeep-\(part.rawValue)")
                    }
                }
            }
        }
        .padding(.horizontal, 16)
    }

    /// One of the two ways to begin, side by side and as big as each other.
    private func startButton<Fill: ShapeStyle>(_ title: String, _ note: String, _ symbol: String, _ fill: () -> Fill, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            VStack(alignment: .leading, spacing: 3) {
                Image(systemName: symbol).font(.title3.weight(.semibold))
                Text(title).font(.subheadline.weight(.bold))
                Text(note).font(.caption2.weight(.medium)).opacity(0.9).lineLimit(1).minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 66, alignment: .leading)
            .background(fill(), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    private func mixIt() {
        mixesMade += 1
        let n = mixesMade, new = NewMix.of(spec, n, keep: mixKeep, photo: photoColours?.dark, day: photoColours?.bright)
        screen = .nowPlaying
        guard spec.picture != nil else { change { $0 = new }; return keepMix(n) }
        let after = new.theme()
        Task {
            // Printed first, off the main thread, so the picture changes at once.
            _ = await Task.detached(priority: .userInitiated) { after?.ownPicture }.value
            guard mixesMade == n else { return }
            change { $0 = NewMix.of($0, n, keep: mixKeep, photo: photoColours?.dark, day: photoColours?.bright) }
            keepMix(n)
        }
    }

    /// The part of a mix a tray is about. A photo's place isn't a cover's.
    private var tryPart: MixKeep? {
        switch tool {
        case .colours: .colours
        case .cover: spec.picture == nil ? .cover : nil
        case .title: .letters
        case .seek: .timeline
        case .buttons: .buttons
        default: nil
        }
    }

    /// This theme with one part of another look, and nothing else changed.
    private func wearing(_ part: MixKeep, of donor: ThemeSpec) -> ThemeSpec {
        spec.wearing(part, of: donor)
    }

    private func findTries(_ part: MixKeep) {
        tries[tool] = NewMix.ideas(part, for: spec, 4, photo: photoColours?.dark, day: photoColours?.bright, seed: &triesMade)
    }

    /// Four ideas for this tray's part, on your own theme.
    @ViewBuilder private var tryRow: some View {
        if let part = tryPart {
            VStack(alignment: .leading, spacing: 6) {
                Text("Try other \(part == .cover ? "covers" : part == .timeline ? "timelines" : part.name.lowercased())").font(.caption.weight(.semibold)).foregroundStyle(theme.dim)
                HStack(spacing: 8) {
                    ForEach(Array((tries[tool] ?? []).enumerated()), id: \.offset) { i, donor in Boxed { tryChip(i, part, wearing(part, of: donor)) } }
                    Button { Haptics.tick(); findTries(part) } label: {
                        VStack(spacing: 4) {
                            Image(systemName: "dice.fill").font(.title3)
                            Text("More").font(.system(size: 10, weight: .semibold))
                        }
                        .foregroundStyle(theme.text).frame(maxWidth: .infinity, minHeight: 78)
                        .background(theme.tile, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .accessibilityLabel("Other ideas").accessibilityIdentifier("tryMore")
                }
                .frame(height: 78)
            }
            .padding(.horizontal, 16)
            .onAppear { if tries[tool] == nil { findTries(part) } }
            .id(tool)
        }
    }

    private func tryChip(_ i: Int, _ part: MixKeep, _ made: ThemeSpec) -> some View {
        let look = (made.theme() ?? look).followingCover(model.hasTrack ? cover.color : Sample.cover?.color), chosen = made == spec
        return Button {
            screen = .nowPlaying
            guard made.picture != nil, part == .colours else { return change { $0 = made } }
            let before = spec
            Task {
                // Printed first, off the main thread, so the picture changes at once.
                _ = await Task.detached(priority: .userInitiated) { made.theme()?.ownPicture }.value
                if spec == before { change { $0 = made } }
            }
        } label: {
            Group {
                if made.picture != nil { MoodPicture(look: look) }
                else if part == .colours || part == .cover { ThemePreview(look: look).frame(width: 144, height: 220).scaleEffect(0.44) }
                else if part == .letters {
                    // The letters alone: whole, four of these look the same.
                    Text("Song title").font(look.titleFace.uiFont(20).map { Font($0) } ?? .system(size: 20, weight: .bold, design: look.fontDesign))
                        .fontDesign(nil).textCase(look.titleCaps ? .uppercase : nil).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.5)
                        .foregroundStyle(look.text).padding(4)
                }
                // Close up on the timeline, from where it starts, and on the buttons.
                else { ThemePreview(look: look).frame(width: 144, height: 220).scaleEffect(0.62).offset(x: part == .timeline ? 13 : 0, y: -30) }
            }
            .frame(minWidth: 0, maxWidth: .infinity).frame(height: 78)
            .background(look.background).contentShape(Rectangle())
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(chosen ? theme.text : theme.dim.opacity(0.3), lineWidth: chosen ? 3 : 1))
        }
        .accessibilityLabel("Idea \(i + 1) for the \(part.name.lowercased())").accessibilityAddTraits(chosen ? .isSelected : [])
        .accessibilityIdentifier("try-\(i)")
    }

    private func keepMix(_ n: Int) { recentMixes = Array(([(n, spec)] + recentMixes).prefix(5)) }

    /// The last few, to go back to the best of them.
    private func recentChip(_ n: Int, _ mix: ThemeSpec) -> some View {
        let look = (mix.theme() ?? look).followingCover(model.hasTrack ? cover.color : Sample.cover?.color)
        let chosen = spec == mix
        return Button { screen = .nowPlaying; change { let name = $0.name; $0 = mix; $0.name = name } } label: {
            VStack(spacing: 5) {
                Group {
                    if mix.picture != nil { MoodPicture(look: look) }
                    else { ThemePreview(look: look).frame(width: 144, height: 220).scaleEffect(0.39).frame(width: 56, height: 86) }
                }
                .frame(width: 56, height: 86)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(chosen ? theme.text : theme.dim.opacity(0.3), lineWidth: chosen ? 3 : 1))
            }
        }
        .accessibilityLabel("Mix \(n)").accessibilityAddTraits(chosen ? .isSelected : [])
        .accessibilityIdentifier("recentMix-\(n)")
    }

    private var photoCard: some View { Boxed { photoCardParts } }
    @ViewBuilder private var photoCardParts: some View {
        startButton(spec.picture == nil ? "Your photo" : "Another photo", "You, a pet, a place", "photo.badge.plus") {
            LinearGradient(colors: [Color(red: 0.93, green: 0.45, blue: 0.3), Color(red: 0.66, green: 0.2, blue: 0.45), Color(red: 0.25, green: 0.13, blue: 0.4)], startPoint: .topLeading, endPoint: .bottomTrailing)
        } _: { pick(leading: true) }
        .foregroundStyle(.white)
        .accessibilityHint("Makes a theme from a photo: behind every page, with colors to match")
        .accessibilityIdentifier("start-photo")
    }

    // MARK: Layers

    private var layersTray: some View { Boxed { layersTrayParts } }
    @ViewBuilder private var layersTrayParts: some View {
        let layers = spec.layers ?? []
        VStack(alignment: .leading, spacing: 12) {
            if !layers.isEmpty {
                extras("On your theme") {
                    ForEach(Array(layers.enumerated()), id: \.offset) { i, layer in
                        PictureChip(on: layerAt == i, label: name(of: layer, at: i), id: "layer-\(i)") {
                            LayerPicture(layer: layer, look: look)
                        } action: { layerAt = i }
                    }
                }
            }
            if let at = layerAt, layers.indices.contains(at) { layerTools(layers[at], at) }
            if layers.count < ThemeLayer.most {
                extras("Out of your photo, or the song's own name") {
                    PictureChip(on: false, label: "Cut-out", id: "add-cutout") {
                        Image(systemName: "person.crop.rectangle.badge.plus").font(.title3)
                    } action: { pick(leading: false, cutting: true) }
                    ForEach([LayerShape.title, .artist, .words]) { addChip($0) }
                }
                if layers.isEmpty { layerSets("Start from a ready set") }
                extras(layers.isEmpty ? "Or add a shape, then drag it in the picture" : "Add another") {
                    ForEach(LayerShape.allCases.filter { !ThemeLayer.written.contains($0) }) { addChip($0) }
                }
            } else {
                Text("That's all \(ThemeLayer.most) a theme can have. Remove one to add another.").font(.caption).foregroundStyle(theme.dim).padding(.horizontal, 16)
            }
            if !layers.isEmpty { layerSets("Or a ready set in place of these") }
        }
        .padding(.vertical, 12)
    }

    private func addChip(_ shape: LayerShape) -> some View {
        PictureChip(on: false, label: shape.name, id: "add-\(shape.rawValue)") {
            LayerPicture(layer: ThemeLayer(shape: shape.rawValue, words: "Aa"), look: look)
        } action: { add([.fresh(shape)]) }
    }

    private func layerSets(_ title: String) -> some View {
        extras(title, least: 74) {
            ForEach(LayerSet.all) { set in
                PictureChip(on: set.isOn(spec), label: set.name, id: "layers-\(set.id)") {
                    // On its own paper, as it comes out.
                    let paper = dressed(in: set)
                    ZStack { ForEach(Array(set.layers.enumerated()), id: \.offset) { _, layer in SetPicture(layer: layer, look: paper) } }
                        .background(paper.background).clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                } action: { screen = .nowPlaying; change { $0 = set.on($0.withoutStickers, from: $0) }; layerAt = set.layers.count - 1 }
            }
        }
    }

    private func dressed(in set: LayerSet) -> Theme {
        var made = spec
        made.layers = set.layers
        set.dress(&made)
        return made.theme() ?? look
    }

    /// Three rings are Ring 1, 2 and 3.
    private func name(of layer: ThemeLayer, at: Int) -> String {
        if layer.kind == .words { return layer.words ?? "Words" }
        let same = (spec.layers ?? []).indices.filter { spec.layers?[$0].kind == layer.kind }
        return same.count > 1 ? "\(layer.kind.name) \((same.firstIndex(of: at) ?? 0) + 1)" : layer.kind.name
    }

    /// The title's bends. Straight it can be the usual title; bent it's a lettering on the page.
    private func bendChips(_ title: String, _ at: Int?) -> some View {
        let bent = at.flatMap { spec.layers?[$0].bent } ?? .straight
        return extras(title) {
            ForEach(LetterBend.allCases) { bend in
                PictureChip(on: bent == bend, label: bend.name, id: "bend-\(bend.rawValue)") {
                    LetterBlock(text: "SONG", face: .poster, layer: ThemeLayer(shape: "title", bend: bend.rawValue, lead: 1), paint: theme.text).padding(4)
                } action: {
                    let new = bend == .straight ? nil : bend.rawValue
                    if let at { change { $0.layer(at) { $0.bend = new } } }
                    else if new != nil, (spec.layers?.count ?? 0) < ThemeLayer.most {
                        var layer = ThemeLayer.fresh(.title)
                        layer.bend = new
                        add([layer])
                    }
                }
            }
        }
    }

    @ViewBuilder private func blockTools(_ layer: ThemeLayer, _ at: Int) -> some View {
        switches("Their look") {
            layerSwitch("3D block", "The letters stand off the page", "square.3.layers.3d", id: "layerStack", at, \.stack)
            layerSwitch("Outline", "Only the edges of the letters", "a.circle", id: "layerOutline", at, \.outline)
        }
        if layer.stack == true {
            VStack(alignment: .leading, spacing: 8) {
                Text("The side of the 3D block").font(.caption.weight(.semibold)).foregroundStyle(theme.dim)
                HStack(spacing: 8) {
                    Chip(title: "To the right", on: layer.leftward != true) { change { $0.layer(at) { $0.leftward = nil } } }.accessibilityIdentifier("blockRight")
                    Chip(title: "To the left", on: layer.leftward == true) { change { $0.layer(at) { $0.leftward = true } } }.accessibilityIdentifier("blockLeft")
                }
                SwatchRow(label: "Side", hex: Binding(get: { layer.side ?? LetterBlock.shade(look.colour(of: layer)).hex }, set: { new in change { $0.layer(at) { $0.side = new } } }), fromCover: false)
            }
            .padding(.horizontal, 16)
        }
    }

    @ViewBuilder private func spacing(_ layer: ThemeLayer, _ at: Int) -> some View {
        slider("Between letters", "Tight", "Wide", id: "layerSpread", ThemeLayer.spreads, get: layer.spread ?? 0) { v, s in s.layer(at) { $0.spread = abs(v) < 0.01 ? nil : v } }
        slider("Between lines", "Tight", "Wide", id: "layerLead", ThemeLayer.leads, get: layer.lead ?? 1) { v, s in s.layer(at) { $0.lead = abs(v - 1) < 0.02 ? nil : v } }
    }

    /// What can be changed about a layer, a part at a time, so nothing is a long way down.
    private enum LayerTab: String, CaseIterable, Identifiable {
        case letters, shape, size, colour, more
        var id: String { rawValue }
        var name: String { switch self { case .letters: "Letters"; case .shape: "Bend, 3D"; case .size: "Size, turn"; case .colour: "Color"; case .more: "More" } }
        static func all(for layer: ThemeLayer) -> [LayerTab] {
            allCases.filter { $0 == .letters ? ThemeLayer.written.contains(layer.kind) : $0 == .shape ? ThemeLayer.sung.contains(layer.kind) : true }
        }
    }

    @ViewBuilder private func layerTools(_ layer: ThemeLayer, _ at: Int) -> some View {
        let tabs = LayerTab.all(for: layer), tab = tabs.contains(layerTab) ? layerTab : tabs[0]
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(tabs) { one in
                    Chip(title: one.name, on: tab == one) { layerTab = one }
                        .accessibilityAddTraits(tab == one ? .isSelected : []).accessibilityIdentifier("layerTab-\(one.rawValue)")
                }
            }
            .padding(.horizontal, 16)
        }
        switch tab {
        case .letters:
            if layer.kind == .words { TextField("What it says", text: Binding(get: { layer.words ?? "" }, set: { new in
                change(merging: true) { $0.layer(at) { $0.words = String(new.prefix(ThemeLayer.longest)) } }
            }))
            .font(.headline).padding(.horizontal, 12).frame(height: 40)
            .background(theme.tile, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .submitLabel(.done).padding(.horizontal, 16)
            .accessibilityIdentifier("layerWords") }
            extras("Their letters") {
                ForEach(TitleFace.allCases) { face in
                    PictureChip(on: (layer.face ?? TitleFace.same.rawValue) == face.rawValue, label: face == .same ? "Same as titles" : face.name, id: "layerFace-\(face.rawValue)") {
                        Text("Aa").font((face == .same ? look.titleFace : face).uiFont(22).map { Font($0) } ?? .system(size: 22, weight: .black)).lineLimit(1).fontDesign(nil)
                    } action: { change { $0.layer(at) { $0.face = face == .same ? nil : face.rawValue } } }
                }
            }
            if ThemeLayer.sung.contains(layer.kind) { spacing(layer, at) }
        case .shape:
            bendChips("Bend them", at)
            blockTools(layer, at)
        case .size:
            slider(layer.kind == .frame ? "Thickness" : "Size, exactly", "Small", "Big", id: "layerSize", ThemeLayer.sizes, get: layer.size) { v, s in s.layer(at) { $0.size = v } }
            if ThemeLayer.stretched.contains(layer.kind) {
                slider("Height", "Short", "Tall", id: "layerTall", ThemeLayer.heights, get: Double(layer.tallness)) { v, s in s.layer(at) { $0.tall = v } }
            }
            if layer.kind != .frame {
                slider("Turn", "Left", "Right", id: "layerTurn", ThemeLayer.turns, get: layer.turn) { v, s in
                    // Straight is easy to hit.
                    s.layer(at) { $0.turn = abs(v) < 4 ? 0 : v }
                }
            }
        case .colour:
            if layer.kind != .cutout || layer.mono == true { VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    ForEach([ColourPart.accent, .text, .tile, .background]) { part in
                        Chip(title: part.name, on: layer.colour == part.rawValue) { change { $0.layer(at) { $0.colour = part.rawValue } } }
                            .accessibilityIdentifier("layerColour-\(part.rawValue)")
                    }
                }
                SwatchRow(label: "Layer", hex: Binding(get: { look.colour(of: layer).hex }, set: { new in change { $0.layer(at) { $0.colour = new } } }), fromCover: false)
            }
            .padding(.horizontal, 16) }
            if layer.kind == .cutout { switches("Ink") { layerSwitch("One color", "Printed in one ink, not as the photo", "circle.lefthalf.filled", id: "layerMono", at, \.mono) } }
            slider("Strength", "Faint", "Solid", id: "layerStrength", ThemeLayer.strengths, get: layer.strength) { v, s in s.layer(at) { $0.strength = v } }
        case .more:
            switches("On the page") {
                layerSwitch("Overprint", "Mixes with what's under it, like ink", "square.on.square.intersection.dashed", id: "layerInk", at, \.ink)
                if layer.kind != .frame { layerSwitch("White edge", "Like a sticker, with a soft shadow", "seal", id: "layerEdge", at, \.edge) }
                layerSwitch("On top", "Over the cover and the buttons, which still work", "square.3.layers.3d.top.filled", id: "layerFront", at, \.front)
                if layer.kind == .title {
                    toggle("Instead of the usual title", "The title isn't also under the cover", "character.textbox", id: "no-title", \.noTitle, on: .nowPlaying)
                }
                if !ThemeLayer.sung.contains(layer.kind) { layerSwitch("On every page", "Behind Home, Library and albums too", "rectangle.stack", id: "layerPages", at, \.pages) }
            }
        }
        HStack(spacing: 18) {
            Button("Forward") { reorder(at, to: at + 1) }.disabled(at + 1 >= (spec.layers ?? []).count).accessibilityIdentifier("layerUp")
            Button("Back") { reorder(at, to: at - 1) }.disabled(at == 0).accessibilityIdentifier("layerDown")
            Button("Copy") { add([layer], beside: true) }.disabled((spec.layers ?? []).count >= ThemeLayer.most).accessibilityIdentifier("layerCopy")
            Button("Remove") {
                change { $0.layers?.remove(at: at); if $0.layers?.isEmpty == true { $0.layers = nil } }
                layerAt = spec.layers.map { min(at, $0.count - 1) }
            }
            .accessibilityIdentifier("layerRemove")
        }
        .font(.subheadline.weight(.semibold)).foregroundStyle(theme.text).frame(minHeight: 44).padding(.horizontal, 16)
    }

    private func layerSwitch(_ label: String, _ note: String, _ symbol: String, id: String, _ at: Int, _ key: WritableKeyPath<ThemeLayer, Bool?>) -> some View {
        let on = spec.layers?[at][keyPath: key] == true
        return switchRow(label, note, symbol, id: id, on: on) { change { $0.layer(at) { $0[keyPath: key] = on ? nil : true } } }
    }

    private func add(_ new: [ThemeLayer], beside: Bool = false) {
        screen = .nowPlaying
        change { spec in
            let added = new.map { layer -> ThemeLayer in
                var l = layer
                if beside { l.x += l.x > 0.8 ? -0.12 : 0.12; l.y += 0.06 }
                return l.tidy()
            }
            spec.layers = (spec.layers ?? []) + added
        }
        layerAt = (spec.layers ?? []).count - 1
    }

    private func reorder(_ from: Int, to: Int) {
        guard let all = spec.layers, all.indices.contains(to), all.indices.contains(from) else { return }
        change { $0.layers?.swapAt(from, to) }
        layerAt = to
    }

    private var pictureNote: some View {
        Text("The picture stays on this \(ThisDevice.word). Sharing the theme leaves it out.").font(.caption).foregroundStyle(theme.dim).padding(.horizontal, 16)
    }
    private var pictureTools: some View { Boxed { pictureToolsParts } }
    @ViewBuilder private var pictureToolsParts: some View {
        VStack(alignment: .leading, spacing: 4) {
            slider(look.scheme == .dark ? "Darker" : "Paler", "Clear photo", look.scheme == .dark ? "Dark" : "Pale", id: "pictureFade", OwnPicture.fades,
                   get: spec.pictureFade ?? OwnPicture.usualFade) { $1.pictureFade = $0 }
                .padding(.horizontal, -16)
            HStack(spacing: 18) {
                Button("Move and zoom") { movePicture = true }.accessibilityIdentifier("pictureMove")
                Button(look.noCover ? "Show the cover" : "Hide the cover") {
                    screen = .nowPlaying
                    change { $0.noCover = !look.noCover; if look.noCover { $0.smallCover = true } }
                }
                .accessibilityIdentifier("pictureHidesCover")
                Button("Remove") { change { $0.dropPhoto() } }
                    .accessibilityLabel("Remove the picture").accessibilityIdentifier("pictureRemove")
            }
            .font(.subheadline.weight(.semibold)).foregroundStyle(theme.text).frame(minHeight: 44)
            Text("Shape of your photo").font(.caption.weight(.semibold)).foregroundStyle(theme.dim)
            WrapRow(least: 62) {
                ForEach(PhotoForm.allCases) { form in
                    PictureChip(on: look.pictureForm == form, label: form.name, id: "form-\(form.rawValue)") {
                        MoodPicture(look: look.with { $0.pictureForm = form; $0.layers = [] })
                    } action: { screen = .nowPlaying; change { $0.pictureForm = form == .full ? nil : form.rawValue; if form != .full { $0.noCover = true; $0.smallCover = false } } }
                }
            }
            let others = spec.otherPhotos ?? []
            Text(others.isEmpty ? "Another photo every day" : "\(others.count + 1) photos, another one every day").font(.caption.weight(.semibold)).foregroundStyle(theme.dim)
            WrapRow(least: 62) {
                if others.count + 1 < ThemeSpec.mostPhotos {
                    PictureChip(on: false, label: "Add a photo", id: "photoAddDay") {
                        Image(systemName: "photo.badge.plus").font(.title3)
                    } action: { pickDay() }
                }
                ForEach(Array(others.enumerated()), id: \.offset) { i, photo in
                    PictureChip(on: false, label: "Show this one", id: "photoDay-\(i)") {
                        MoodPicture(look: look.with { $0.picture = photo.id; $0.pictureSpot = PictureSpot(x: photo.x, y: photo.y, zoom: photo.zoom); $0.layers = [] })
                    } action: { change { $0.lead(with: i) } }
                }
            }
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
        .accessibilityLabel("\(part.name) color").accessibilityHint(part.paints)
        .accessibilityAddTraits(colour == part ? .isSelected : [])
        .accessibilityIdentifier("colour-\(part.rawValue)")
    }

    /// Five colours at once; the theme's shapes and layout stay.
    private func paletteChip(_ palette: Palette) -> some View {
        var own = spec
        palette.paint(&own)
        own.lightPlayer = !palette.dark
        let chosen = own == spec
        func paint(_ hex: String) -> Color { ThemeSpec.color(hex) ?? .gray }
        return Button { change { palette.paint(&$0); $0.lightPlayer = !palette.dark } } label: {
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
        startChip(item, name: item.name, id: item.id) { ThemeSpec(from: item, id: $0.id, name: $0.name) }
    }

    private func lookChip(_ item: StarterLook) -> some View {
        startChip(item.spec(id: item.id, name: item.name).theme() ?? .midnight, name: item.name, id: "look-" + item.id) {
            screen = .nowPlaying
            return item.spec(id: $0.id, name: $0.name)
        }
    }

    private func startChip(_ item: Theme, name: String, id: String, _ made: @escaping (ThemeSpec) -> ThemeSpec) -> some View {
        let chosen = template == id
        return Button {
            change {
                $0 = made($0)
                $0.dropHidden()
            }
            template = id
        } label: {
            VStack(spacing: 6) {
                // Drawn at its own size, then made small, so nothing is cut off.
                ThemePreview(look: item)
                    .frame(width: 144, height: 220)
                    .scaleEffect(0.5).frame(width: 72, height: 110)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(chosen ? look.switchOn : theme.dim.opacity(0.3), lineWidth: chosen ? 3 : 1))
                Text(name).font(.caption2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75).frame(width: 78)
                    .foregroundStyle(theme.text)
            }
        }
        .accessibilityLabel(name)
        .accessibilityIdentifier("template-\(id)")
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
    @State private var mixKeep: Set<MixKeep> = []
    @State private var recentMixes: [(n: Int, spec: ThemeSpec)] = []
    /// Goes on from the last time, so the first one is new too.
    @AppStorage("mixesMade") private var mixesMade = 0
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
    case start, colours, pages, background, layers, cover, title, seek, buttons
    var id: String { rawValue }
    var title: String {
        switch self {
        case .layers: "Stickers"
        case .start: "Start"
        case .pages: "Pages"
        case .colours: "Colors"
        case .background: "Backdrop"
        case .cover: "Cover"
        case .title: "Text"
        case .seek: "Timeline"
        case .buttons: "Buttons"
        }
    }
    var icon: String {
        switch self {
        case .layers: "square.3.layers.3d"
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
        case .layers: "Layer"
        case .start: "Theme"
        case .pages: "Page layout"
        case .colours: "Color"
        case .background: "Background"
        case .cover: "Cover"
        case .title: "Text"
        case .seek: "Timeline"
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
    let moveTitle: (TitleSpot, TitleSide) -> Void
    let moveCover: (CoverPlace) -> Void
    /// The timeline or the buttons, by a share of the screen's height.
    let moveRow: (_ seek: Bool, _ by: CGFloat) -> Void
    /// Play to a side of its row.
    let movePlay: (TitleSide) -> Void
    /// The layer being worked on; nil while another tray is open.
    var layerAt: Int?
    var pickLayer: (Int) -> Void = { _ in }
    var moveLayer: (Int, Double, Double) -> Void = { _, _, _ in }
    var layerMoved: () -> Void = {}
    /// The layer under the finger, and where it was.
    @State private var carried: (at: Int, x: Double, y: Double)?
    @State private var parts: [PreviewPart] = []
    @State private var held: PreviewPart?
    @State private var drag: CGSize = .zero

    var body: some View {
        let phone = PhoneShape.size
        PhonePreview(look: look, screen: screen) { parts = $0 }
            // Each screen is a new picture, not the last one changed.
            .id(screen)
            .overlay {
                GeometryReader { geo in partsLayer(geo.size) }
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

    private var shown: [PreviewPart] { parts.filter { $0.id != PreviewPart.coverRoom } }

    private func partsLayer(_ size: CGSize) -> some View {
        let shown = self.shown
        return ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(Array(shown.enumerated()), id: \.offset) { i, part in
                touchable(part, first: shown.firstIndex { $0.id == part.id } == i)
            }
            if let at = layerAt, look.layers.indices.contains(at), seen(look.layers[at]) { outline(look.layers[at], at, size) }
        }
        .contentShape(Rectangle())
        .onTapGesture(coordinateSpace: .named("canvas")) { at in
            if selected == .layers, let layer = touched(at, size) { return pickLayer(layer) }
            let part = PreviewPart.at(at, in: shown)
            pick(part?.tool ?? .background, part?.id ?? "")
        }
        .coordinateSpace(name: "canvas")
        // One for the whole picture, so it lives on while parts are redrawn.
        .simultaneousGesture(moving(in: size))
    }

    private func moving(in size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .named("canvas"))
            .onChanged { g in
                if selected == .layers {
                    if carried == nil {
                        // The one under the finger, or the one being worked on from anywhere.
                        guard let at = touched(g.startLocation, size) ?? layerAt, look.layers.indices.contains(at), seen(look.layers[at]) else { return }
                        carried = (at, look.layers[at].x, look.layers[at].y)
                        pickLayer(at)
                    }
                    guard let c = carried else { return }
                    return moveLayer(c.at, c.x + Double(g.translation.width / size.width), c.y + Double(g.translation.height / size.height))
                }
                if held == nil {
                    // The smallest part under the finger, if it can go anywhere.
                    guard let part = shown.last(where: { $0.frame.contains(g.startLocation) }), moves(part) else { return }
                    // The timeline only goes up and down: a swipe along it is no drag.
                    if part.id == "canvas-seek", abs(g.translation.width) > abs(g.translation.height) { return }
                    held = part
                    pick(part.tool, part.id)
                }
                drag = g.translation
            }
            .onEnded { g in
                if carried != nil { carried = nil; return layerMoved() }
                if let held { drop(held, by: g.translation, in: size) }
                held = nil; drag = .zero
            }
    }

    private func seen(_ layer: ThemeLayer) -> Bool { screen == .nowPlaying || layer.pages == true }

    private func touched(_ point: CGPoint, _ size: CGSize) -> Int? {
        let here = look.layers.indices.filter { seen(look.layers[$0]) }
        return ThemeLayer.at(point, in: here.map { look.layers[$0] }, screen: size).map { here[$0] }
    }

    private func outline(_ layer: ThemeLayer, _ at: Int, _ size: CGSize) -> some View {
        let box = layer.outline(in: size)
        return RoundedRectangle(cornerRadius: 4, style: .continuous)
            .strokeBorder(.white, style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
            .shadow(color: .black.opacity(0.7), radius: 1)
            .frame(width: box.width, height: box.height)
            .rotationEffect(.degrees(layer.fits(in: size) ? layer.turn : 0))
            .offset(x: box.minX, y: box.minY)
            .accessibilityElement()
            .accessibilityLabel(layer.kind.name).accessibilityHint("Drag to move it")
            .accessibilityIdentifier("canvas-layer")
            // Without dragging: a step at a time.
            .accessibilityAction(named: "Move left") { nudge(at, -0.05, 0) }
            .accessibilityAction(named: "Move right") { nudge(at, 0.05, 0) }
            .accessibilityAction(named: "Move up") { nudge(at, 0, -0.05) }
            .accessibilityAction(named: "Move down") { nudge(at, 0, 0.05) }
    }

    private func nudge(_ at: Int, _ x: Double, _ y: Double) {
        moveLayer(at, look.layers[at].x + x, look.layers[at].y + y)
        layerMoved()
    }

    /// Where a part lies after a drag: the title goes over, on or under the
    /// cover, and to a side; a cover made smaller goes anywhere in its space.
    private func drop(_ part: PreviewPart, by move: CGSize, in size: CGSize) {
        if part.id == "canvas-cover" {
            guard let place = look.coverPlace else { return }
            let room = parts.first { $0.id == PreviewPart.coverRoom }?.frame ?? CGRect(origin: .zero, size: CGSize(width: size.width * 0.87, height: size.height * 0.5))
            return moveCover(place.moved(by: move, in: room.size))
        }
        // Sideways it's Play that moves, along its row.
        if part.id == "canvas-buttons", abs(move.width) > abs(move.height), abs(move.width) > size.width * 0.12 {
            let all = TitleSide.allCases, now = all.firstIndex(of: look.buttonsSide) ?? 1
            return movePlay(all[min(max(now + (move.width > 0 ? 1 : -1) * (abs(move.width) > size.width * 0.5 ? 2 : 1), 0), all.count - 1)])
        }
        if part.id == "canvas-seek" || part.id == "canvas-buttons" { return moveRow(part.id == "canvas-seek", move.height / size.height) }
        var spot = look.titleSpot, side = look.titleSide
        let y = part.frame.midY + move.height
        if abs(move.height) > size.height * 0.08 {
            let cover = parts.first { $0.id == "canvas-cover" }?.frame
            if y < size.height * 0.2 { spot = .top }
            else if let cover, y > cover.minY, y < cover.maxY { spot = .onCover }
            else { spot = .belowCover }
        }
        if abs(move.width) > size.width * 0.15 {
            let all = TitleSide.allCases, now = all.firstIndex(of: side) ?? 0
            let steps = abs(move.width) > size.width * 0.4 ? 2 : 1
            side = all[min(max(now + (move.width > 0 ? steps : -steps), 0), all.count - 1)]
        }
        if spot != look.titleSpot || side != look.titleSide { moveTitle(spot, side) }
    }

    private func moves(_ part: PreviewPart) -> Bool {
        part.id == "canvas-title" || part.id == "canvas-cover" && look.coverPlace != nil
            || screen == .nowPlaying && !look.tapsArt && (part.id == "canvas-buttons" || part.id == "canvas-seek" && !look.display)
    }

    private func touchable(_ part: PreviewPart, first: Bool) -> some View {
        let shift = held?.id == part.id ? drag : .zero
        return RoundedRectangle(cornerRadius: 6, style: .continuous)
            .strokeBorder(look.switchOn, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
            .opacity(selected == part.tool && part.tool != .background ? 1 : 0)
            .contentShape(Rectangle())
            .frame(width: part.frame.width, height: part.frame.height)
            .accessibilityElement()
            .accessibilityAction { pick(part.tool, part.id) }
            .accessibilityLabel(part.tool.partName)
            .accessibilityAddTraits(.isButton)
            .accessibilityHint(moves(part) ? "Drag to move it" : "")
            .accessibilityIdentifier(part.id)
            // One of each is enough to hear; every row can still be touched.
            .accessibilityHidden(!first)
            // These two only go up and down.
            .offset(x: part.frame.minX + (part.id == "canvas-seek" || part.id == "canvas-buttons" ? 0 : shift.width), y: part.frame.minY + shift.height)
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
    /// Whether it can follow the cover.
    var fromCover = true

    static let swatches = ["#000000", "#121212", "#1E1E2A", "#FFFFFF", "#F2F2F2", "#F3E3C3", "#D9A066", "#B5532A", "#3B2418", "#1DB954", "#FF5500",
                           "#E91429", "#FF2D55", "#8B7CFF", "#0A84FF", "#FFD60A", "#30D158", "#8E8E93"]

    var body: some View {
        WrapRow(least: 52) {
                // "Album colour": this part follows the song's cover.
                if fromCover { Button { hex = CoverRole.album } label: {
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
                .accessibilityLabel("Album color")
                .accessibilityAddTraits(hex == CoverRole.album ? .isSelected : [])
                .accessibilityIdentifier("album-\(label)") }
                VStack(spacing: 5) {
                ColourWheel(label: label, hex: $hex)
                Text("Any color").font(.system(size: 10, weight: .semibold)).foregroundStyle(theme.dim).fixedSize().accessibilityHidden(true)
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
                Text(label).font(.system(size: 10, weight: .semibold)).lineLimit(2).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity)
            }
            .foregroundStyle(theme.text)
        }
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier(id)
    }
}

/// One layer, filling a chip, whatever its size on the theme.
private struct LayerPicture: View {
    @Environment(\.theme) private var theme
    let layer: ThemeLayer
    let look: Theme
    var body: some View {
        if layer.kind == .frame {
            RoundedRectangle(cornerRadius: 5).strokeBorder(look.colour(of: layer), lineWidth: 4).frame(width: 22, height: 34)
        } else {
            LayerView(layer: chip, look: look, screen: CGSize(width: 56, height: 44)).frame(width: 56, height: 44)
                .background(behind, in: RoundedRectangle(cornerRadius: 6))
        }
    }
    /// The theme being made can be light in a dark app, or the other way round:
    /// a layer that would vanish on the button gets something to stand on.
    private var behind: Color {
        let paint = look.colour(of: layer)
        guard paint.contrast(with: theme.tile) < 2 else { return .clear }
        return paint.contrast(with: .white) > paint.contrast(with: .black) ? Color(white: 0.92) : Color(white: 0.08)
    }
    private var chip: ThemeLayer {
        var l = layer
        l.x = 0.5; l.y = 0.5; l.strength = 1
        l.size = Double(min(45, 33 / l.tallness) / 56)
        return l
    }
}

/// A layer of a ready set, where it goes on a very small screen.
private struct SetPicture: View {
    let layer: ThemeLayer
    let look: Theme
    var body: some View {
        LayerView(layer: layer, look: look, screen: CGSize(width: 30, height: 44)).frame(width: 30, height: 44).clipped()
    }
}

/// Three rows, as close together as the style puts them.
private struct RowsPicture: View {
    let style: RowStyle
    var body: some View {
        VStack(alignment: .leading, spacing: style == .roomy ? 6 : style == .compact ? 1.5 : 3) {
            ForEach(0..<(style == .roomy ? 2 : style == .compact ? 5 : 3), id: \.self) { _ in
                HStack(spacing: 3) {
                    RoundedRectangle(cornerRadius: 1.5).frame(width: style == .roomy ? 13 : style == .compact ? 5 : 9, height: style == .roomy ? 13 : style == .compact ? 5 : 9)
                    Capsule().frame(width: 20, height: style == .compact ? 2 : 3)
                }
            }
        }
    }
}

/// Your picture in one of the ways it can be printed.
private struct PrintPicture: View {
    let look: Theme
    let style: PictureLook
    @State private var image: UIImage?
    var body: some View {
        ZStack { if let image { PictureFill(image: image).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous)) } }
            .task(id: "\(look.picture ?? "") \(look.background.hex) \(look.switchOn.hex)") {
                guard let id = look.picture else { return }
                let style = self.style, dark = look.background, light = look.switchOn
                image = await Task.detached(priority: .userInitiated) { OwnPicture.small(id, look: style, dark: dark, light: light) }.value
            }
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

/// The foot of the app in each style, small.
private struct BarPicture: View {
    let style: BarStyle
    let look: Theme
    var body: some View {
        let on = look.switchOn
        HStack(spacing: style == .words ? 3 : 7) {
            if style == .words {
                Text("Aa").padding(.horizontal, 3).foregroundStyle(look.background).background(look.text)
                Text("Aa"); Text("Aa")
            } else {
                Image(systemName: "house.fill").foregroundStyle(on)
                Image(systemName: "magnifyingglass"); Image(systemName: "books.vertical.fill")
            }
        }
        .font(.system(size: style == .words ? 9 : 10, weight: .bold))
        .foregroundStyle(style == .metal ? MetalFace.ink : look.text)
        .frame(width: 54, height: 22)
        .background {
            switch style {
            case .metal: RoundedRectangle(cornerRadius: 3).fill(LinearGradient(colors: [Color(white: 0.92), Color(white: 0.62)], startPoint: .top, endPoint: .bottom))
            case .floating: Capsule().fill(look.text.opacity(0.18))
            case .labels, .words: Rectangle().fill(look.text.opacity(0.1))
            }
        }
    }
}

/// Which buttons stand round the song, small.
private struct ChromePicture: View {
    let chrome: PlayerChrome
    let look: Theme
    var body: some View {
        switch chrome {
        case .standard:
            VStack(spacing: 4) {
                HStack(spacing: 4) { Image(systemName: "shuffle"); Image(systemName: "backward.fill"); Image(systemName: "play.fill").font(.system(size: 12)); Image(systemName: "forward.fill"); Image(systemName: "repeat") }
                HStack(spacing: 14) { Capsule().frame(width: 12, height: 3); Capsule().frame(width: 12, height: 3) }
            }
            .font(.system(size: 7, weight: .bold))
        case .uploadPage:
            RoundedRectangle(cornerRadius: 8).fill(LinearGradient(colors: [look.switchOn, look.tile], startPoint: .top, endPoint: .bottom)).frame(width: 30, height: 26)
                .overlay(alignment: .topLeading) { Capsule().fill(.black).frame(width: 14, height: 4).padding(4) }
                .overlay(alignment: .bottom) { Capsule().fill(.white).frame(width: 20, height: 2).padding(4) }
        case .handset:
            HStack(spacing: 5) { Image(systemName: "backward.fill"); Image(systemName: "play.fill").font(.system(size: 18)); Image(systemName: "forward.fill") }
                .font(.system(size: 12, weight: .bold))
        }
    }
}

/// A tiny drawing of a play button style.
struct PlayPicture: View {
    let style: PlayButtonStyle
    let accent: Color
    var radius: CGFloat = 6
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
        case .outline:
            Image(systemName: "play.fill").font(.system(size: 13)).frame(width: 32, height: 32).overlay(Circle().strokeBorder(lineWidth: 2))
        case .words:
            Text("PLAY").font(.system(size: 14, weight: .black)).foregroundStyle(accent)
        case .record:
            RecordFace(label: accent).frame(width: 36, height: 36)
        case .mark:
            MarkFace(colour: accent).frame(width: 34, height: 34)
        case .square:
            Image(systemName: "play.fill").font(.system(size: 13)).foregroundStyle(accent.ink(preferring: .white))
                .frame(width: 32, height: 32).background(accent, in: RoundedRectangle(cornerRadius: min(radius / 2, 10), style: .continuous))
        }
    }
}

/// A theme's seek bar, drawn small.
struct SeekPreview: View {
    let look: Theme
    var ink: Color = .white

    var body: some View {
        switch look.seekBar {
        case .arc:
            ZStack {
                ArcShape(start: 150, sweep: 240).stroke(ink.opacity(0.25), lineWidth: 3)
                ArcShape(start: 150, sweep: 96).stroke(look.switchOn, lineWidth: 3)
            }
            .padding(3)
        case .line:
            ZStack(alignment: .leading) {
                Capsule().fill(ink.opacity(0.25)).frame(height: 3)
                GeometryReader { geo in
                    Capsule().fill(look.playButton == .mark ? look.switchOn : ink).frame(width: geo.size.width * 0.4, height: 3)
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
        case .dots: Segments(count: 6, fraction: 0.4, accent: look.switchOn, round: true, loading: false).frame(height: 7)
        }
    }
}


