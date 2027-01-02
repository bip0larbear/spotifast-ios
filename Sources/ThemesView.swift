import SwiftUI
import UniformTypeIdentifiers

/// Settings > Themes: a little phone for every theme, drawn in its own
/// colours (home grid, mini player, tab bar), and a tap picks it.
struct ThemesView: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @AppStorage("theme") private var themeId = Theme.midnight.id
    /// Off until the new editor's judges grade it above 8.5.
    @AppStorage("newThemeEditor") private var newEditor = false
    @AppStorage(SideLook.key) private var sideLooks = false
    @AppStorage("appearance") private var appearance = Theme.Appearance.auto.rawValue
    @ObservedObject private var custom = CustomThemes.shared
    @State private var editing: ThemeEdit?
    @State private var adding = false
    @State private var coding: Coding?
    private struct Coding: Identifiable {
        let spec: ThemeSpec
        var id: String { spec.id }
    }
    @State private var deleting: Theme?
    @State private var renaming: Theme?
    @State private var newName = ""
    @State private var undoTask: Task<Void, Never>?

    /// Two columns on every iPhone, more on wider screens.
    private let columns = [GridItem(.adaptive(minimum: 150), spacing: 14, alignment: .top)]

    var body: some View {
        ScrollView {
            appearancePicker.padding(.horizontal, 16).padding(.top, 12)
            LazyVGrid(columns: columns, spacing: 18) {
                newTile
                ForEach(Theme.families(custom.themes), id: \.first!.id) { looks in
                    if looks.count > 1 { familyTile(looks, own: true) } else { tile(looks[0], own: true) }
                }
                ForEach(Theme.families(Theme.all), id: \.first!.id) { looks in
                    if looks.count > 1 { familyTile(looks, own: false) } else { tile(looks[0], own: false) }
                }
            }
            .padding(16)
            NavigationLink { ThemeGallery() } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("More themes").font(.subheadline.weight(.semibold)).foregroundStyle(theme.text)
                        Text("A gallery to pick from, and to send yours to.").font(.caption).foregroundStyle(theme.dim)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(theme.dim).accessibilityHidden(true)
                }
                .padding(14)
                .background(theme.tile, in: RoundedRectangle(cornerRadius: theme.tileRadius, style: .continuous))
            }
            .buttonStyle(CleanTapStyle(pressedOpacity: 1))
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("themeGallery")
            .padding(.horizontal, 16).padding(.bottom, 12)
            Toggle(isOn: $newEditor) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Try the new theme editor").font(.subheadline.weight(.semibold)).foregroundStyle(theme.text)
                    Text("Themes from a photo, more letters, and a cover you can move. Still being worked on.")
                        .font(.caption).foregroundStyle(theme.dim)
                }
            }
            .tint(theme.switchOn)
            .padding(14)
            .background(theme.tile, in: RoundedRectangle(cornerRadius: theme.tileRadius, style: .continuous))
            .padding(.horizontal, 16).padding(.bottom, 20)
            .accessibilityIdentifier("newThemeEditor")
        }
        .background(theme.background.ignoresSafeArea())
        .navigationTitle("Themes")
        .onChange(of: themeId) { _, id in AppIcon.follow(Theme.named(id)) }
        .navigationBarTitleDisplayMode(.inline)
        // A screen of its own, not a page in here: iOS would join the top
        // bars of the small screens it shows into this one's.
        .fullScreenCover(item: $editing) { edit in
            if newEditor { ThemeEditor(edit: edit).cleanTaps() } else { ClassicThemeEditor(edit: edit).cleanTaps() }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                BarIcon(systemName: "square.and.arrow.down", label: "Add a shared theme") { adding = true }
                    .accessibilityIdentifier("addSharedTheme")
            }
        }
        .overlay(alignment: .bottom) { undoBanner }
        .onChange(of: custom.recentlyRemoved?.spec.id) { _, id in
            undoTask?.cancel()
            guard id != nil else { return }
            undoTask = Task { @MainActor in
                try? await Task.sleep(for: .seconds(6))
                if !Task.isCancelled { withAnimation { custom.forgetRemoved() } }
            }
        }
        .asks("Delete \(deleting?.familyName ?? "theme")?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            if let item = deleting { Button("Delete theme", role: .destructive) { delete(item) } }
        } message: {
            Text("You can undo this for a few seconds.")
        }
        .alert("Rename theme", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }), presenting: renaming) { item in
            TextField("Name", text: $newName)
            Button("Rename") { custom.rename(item.id, to: newName) }
            Button("Cancel", role: .cancel) {}
        }
        .sheet(item: $coding) { ThemeCodeSheet(spec: $0.spec).cleanTaps() }
        .sheet(isPresented: $adding) {
            AddThemeView { spec in
                CustomThemes.shared.save(spec)
                themeId = spec.id
            }
        }
    }

    /// Opens the editor on a copy of the theme in use.
    private var newTile: some View {
        Button { editing = .new(from: Theme.current(themeId), both: Theme.named(themeId).family == themeId) } label: {
            VStack(alignment: .leading, spacing: 8) {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(theme.dim.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                    .frame(height: 220)
                    .overlay {
                        VStack(spacing: 8) {
                            Image(systemName: "plus").font(.title.weight(.semibold))
                            Text("New theme").font(.subheadline.weight(.semibold))
                        }
                        .foregroundStyle(theme.text)
                    }
                Text("Make your own").font(.subheadline.weight(.semibold)).foregroundStyle(theme.text)
                Text("Start from a photo of yours or any theme").font(.caption).foregroundStyle(theme.dim).lineLimit(2)
            }
        }
        .buttonStyle(CleanTapStyle(pressedOpacity: 1))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("New theme")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("newTheme")
    }

    /// Long-press and "…" actions. Built-in themes can only be copied.
    @ViewBuilder private func actions(_ item: Theme, own: Bool) -> some View {
        if own, let spec = custom.spec(item.id) {
            Button { afterMenu { editing = .own(spec) } } label: { Label("Edit", systemImage: "slider.horizontal.3") }
            Button { newName = item.familyName; renaming = item } label: { Label("Rename", systemImage: "pencil") }
        }
        Button {
            // Once the menu has gone: a new tile in the list while it closes
            // left the menu standing, and a page opened then is dropped.
            // "Make a copy to edit" opens the copy; Duplicate stays on the list.
            afterMenu {
                let copy = custom.duplicate(item)
                if !own { editing = .own(copy) }
                else { model.say("Made \(copy.name)", icon: "plus.square.on.square") }
            }
        } label: { Label(own ? "Duplicate" : "Make a copy to edit", systemImage: "plus.square.on.square") }
        if own {
            if let spec = custom.spec(item.id) {
                Button { afterMenu { coding = .init(spec: spec) } } label: { Label("Show a code to scan", systemImage: "qrcode") }
                    .accessibilityIdentifier("showThemeCode")
            }
            Button(role: .destructive) { deleting = item } label: { Label("Delete", systemImage: "trash") }
                .accessibilityIdentifier("deleteThemeAction")
        }
    }

    private func delete(_ item: Theme) {
        custom.remove(item.id)
        if themeId == ThemeSpec.kept(item.id) { themeId = Theme.midnight.id }
    }

    /// "Deleted X · Undo" for a few seconds after a theme is deleted, here or
    /// in the editor.
    @ViewBuilder private var undoBanner: some View {
        if let gone = custom.recentlyRemoved {
            HStack(spacing: 12) {
                Image(systemName: "trash").accessibilityHidden(true)
                Text("Deleted \(gone.spec.name)").lineLimit(1)
                Spacer(minLength: 8)
                Button("Undo") {
                    if let back = custom.undoRemove() { themeId = back.id }
                }
                .fontWeight(.bold)
                .lineLimit(1).fixedSize()
                .frame(minHeight: 44)
                .accessibilityIdentifier("undoDeleteTheme")
            }
            .font(.subheadline)
            .padding(.horizontal, 16)
            .background(.regularMaterial, in: Capsule())
            .padding(.horizontal, 16).padding(.bottom, 12)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("undoBanner")
        }
    }

    /// Light, dark, or as the phone is: for themes that have both looks.
    private var appearancePicker: some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker("Appearance", selection: $appearance) {
                ForEach(Theme.Appearance.allCases) { Text($0.label).tag($0.rawValue) }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("appearancePicker")
            Text("For themes with a light and a dark look. Auto follows your \(ThisDevice.name).")
                .font(.caption).foregroundStyle(theme.dim)
            if !ThisDevice.isPad {
                Toggle(isOn: $sideLooks) {
                    Text("More pages on its side").font(.subheadline).foregroundStyle(theme.text)
                }
                .tint(theme.switchOn).padding(.top, 8).accessibilityIdentifier("sideLooksSwitch")
                Text("Turn the phone while a song plays: Spotifast becomes a shelf of covers. Most themes already have a page of their own.")
                    .font(.caption).foregroundStyle(theme.dim)
            }
        }
    }

    /// One tile for a theme's light and dark looks: the picture split
    /// corner to corner, light on top, dark below.
    private func familyTile(_ looks: [Theme], own: Bool) -> some View {
        let family = looks[0].family ?? looks[0].id
        let shown = Theme.current(family, appearance: Theme.Appearance(rawValue: appearance) ?? .auto)
        let chosen = Theme.named(themeId).family == family
        let light = looks.first { $0.scheme == .light } ?? looks[0]
        let dark = looks.first { $0.scheme == .dark } ?? looks[looks.count - 1]
        return VStack(alignment: .leading, spacing: 8) {
            Button { withAnimation(.easeInOut(duration: 0.25)) { themeId = family } } label: {
                VStack(alignment: .leading, spacing: 8) {
                    ZStack {
                        ThemePreview(look: dark)
                        ThemePreview(look: light).mask(DiagonalHalf())
                    }
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(chosen ? theme.switchOn : theme.dim.opacity(0.3), lineWidth: chosen ? 3 : 1)
                    )
                    PagePicture(look: shown)
                    HStack(spacing: 6) {
                        Text(looks[0].familyName).font(.subheadline.weight(.semibold)).foregroundStyle(theme.text).lineLimit(1)
                        Image(systemName: "circle.lefthalf.filled").font(.caption).foregroundStyle(theme.dim)
                        if chosen { Image(systemName: "checkmark.circle.fill").accessibilityHidden(true).foregroundStyle(theme.switchOn) }
                    }
                    Text(shown.detail).font(.caption).foregroundStyle(theme.dim).lineLimit(2)
                }
            }
            .buttonStyle(CleanTapStyle(pressedOpacity: 1))
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(looks[0].familyName), light and dark. \(shown.detail)")
            .accessibilityAddTraits(chosen ? [.isButton, .isSelected] : .isButton)
            .accessibilityIdentifier("theme-\(family)")
            .pressMenu { actions(shown, own: own) }
            if own { ownButtons(shown) }
        }
    }

    private func tile(_ item: Theme, own: Bool) -> some View {
        let chosen = Theme.named(themeId).id == item.id
        return VStack(alignment: .leading, spacing: 8) {
            Button { withAnimation(.easeInOut(duration: 0.25)) { themeId = item.id } } label: {
                VStack(alignment: .leading, spacing: 8) {
                    ThemePreview(look: item)
                        .overlay(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .strokeBorder(chosen ? theme.switchOn : theme.dim.opacity(0.3), lineWidth: chosen ? 3 : 1)
                        )
                    PagePicture(look: item)
                    HStack(spacing: 6) {
                        Text(item.name).font(.subheadline.weight(.semibold)).foregroundStyle(theme.text).lineLimit(1)
                        if chosen { Image(systemName: "checkmark.circle.fill").accessibilityHidden(true).foregroundStyle(theme.switchOn) }
                    }
                    Text(item.detail).font(.caption).foregroundStyle(theme.dim).lineLimit(2)
                }
            }
            .buttonStyle(CleanTapStyle(pressedOpacity: 1))
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(item.name). \(item.detail)")
            .accessibilityAddTraits(chosen ? [.isButton, .isSelected] : .isButton)
            .accessibilityIdentifier("theme-\(item.id)")
            .pressMenu { actions(item, own: own) }
            if own { ownButtons(item) }
        }
    }

    /// Edit and "…" under one of the owner's own.
    @ViewBuilder private func ownButtons(_ item: Theme) -> some View {
        if let spec = custom.spec(item.id) {
            HStack(spacing: 8) {
                Button { editing = .own(spec) } label: {
                    Label("Edit", systemImage: "slider.horizontal.3")
                        .font(.caption.weight(.semibold))
                        .lineLimit(1).fixedSize()
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .frame(minHeight: 32)
                        .background(theme.tile, in: Capsule())
                        .foregroundStyle(theme.text)
                }
                .accessibilityLabel("Edit \(item.familyName)")
                .accessibilityIdentifier("edit-\(spec.id)")
                Menu { actions(item, own: true) } label: {
                    Image(systemName: "ellipsis")
                        .font(.caption.weight(.bold))
                        .frame(width: 32, height: 32)
                        .background(theme.tile, in: Circle())
                        .foregroundStyle(theme.text)
                }
                .accessibilityLabel("More for \(item.familyName)")
                .accessibilityIdentifier("more-\(spec.id)")
            }
        }
    }
}

/// Home and the bottom bar in one theme, very small: how its pages are laid out.
struct PagePicture: View {
    let look: Theme
    init(look: Theme) { self.look = look.clearCover ? look.followingCover(ThemePreview.hills, bright: ThemePreview.sun) : look }

    private var accent: Color { look.switchOn.opacity(0.85) }
    private func words(_ width: CGFloat, _ height: CGFloat = 4, dim: Bool = false) -> some View {
        Capsule().fill(dim ? look.dim.opacity(0.6) : look.text.opacity(0.85)).frame(width: width, height: height)
    }
    private func square(_ side: CGFloat, _ fill: Color? = nil) -> some View {
        RoundedRectangle(cornerRadius: min(3, look.tileRadius), style: .continuous).fill(fill ?? look.dim.opacity(0.45)).frame(width: side, height: side)
    }

    /// Each record in its own colour, whatever the theme's.
    private static let bands: [Color] = [UIColor(red: 0.24, green: 0.14, blue: 0.42, alpha: 1), UIColor(red: 0.06, green: 0.29, blue: 0.29, alpha: 1), UIColor(red: 0.62, green: 0.71, blue: 0.79, alpha: 1)]
        .map { Color(uiColor: CalmColours.plain($0)) }

    private static let discs: [Color] = [Color(red: 1, green: 0.62, blue: 0.5), Color(red: 0.94, green: 0.45, blue: 0.31), Color(red: 0.95, green: 0.9, blue: 0.82)]

    @ViewBuilder private var page: some View {
        switch look.home {
        case .tiles:
            VStack(spacing: 4) {
                ForEach(0..<3, id: \.self) { _ in
                    HStack(spacing: 4) {
                        ForEach(0..<2, id: \.self) { _ in
                            HStack(spacing: 5) { look.dim.opacity(0.45).frame(width: 14); words(26, 3); Spacer(minLength: 0) }
                                .frame(height: 14).background(look.tile).clipShape(RoundedRectangle(cornerRadius: min(4, look.tileRadius)))
                        }
                    }
                }
            }
        case .bands:
            VStack(spacing: 0) {
                ForEach(0..<3, id: \.self) { n in
                    HStack(spacing: 6) {
                        LinearGradient(colors: [Self.discs[n], Self.discs[n].opacity(0.35)], startPoint: .top, endPoint: .bottom)
                            .frame(width: n == 0 ? 24 : 15, height: n == 0 ? 24 : 15)
                        words(n == 0 ? 34 : 26, 3)
                        Spacer(minLength: 0)
                        Image(systemName: n == 0 ? "pause.circle.fill" : "play.fill").font(.system(size: n == 0 ? 11 : 6)).foregroundStyle(n == 0 ? accent : look.text)
                    }
                    .padding(.trailing, 6)
                    .background(Self.bands[n])
                }
            }
        case .now:
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .bottom, spacing: 6) {
                    LinearGradient(colors: [Self.discs[1], Self.discs[0].opacity(0.5)], startPoint: .top, endPoint: .bottom)
                        .frame(width: 30, height: 30).clipShape(RoundedRectangle(cornerRadius: min(3, look.coverRadius), style: .continuous))
                    VStack(alignment: .leading, spacing: 3) { words(34); words(22, 3, dim: true) }
                }
                HStack(spacing: 5) { ForEach(0..<5, id: \.self) { square(18, Self.bands[$0 % Self.bands.count]) } }
            }
            .fixedSize().frame(maxWidth: .infinity, alignment: .leading)
            .background(alignment: .topLeading) {
                if look.litRoom { Ellipse().fill(Self.discs[1].opacity(0.5)).frame(width: 130, height: 60).blur(radius: 18).offset(x: -14, y: -18) }
            }
        case .covers:
            HStack(alignment: .top, spacing: 7) {
                square(48, accent); square(48); square(48)
            }
            .fixedSize().frame(maxWidth: .infinity, alignment: .leading)
        case .feed:
            VStack(alignment: .leading, spacing: 4) {
                ForEach(0..<3, id: \.self) { n in
                    HStack(spacing: 7) {
                        square(14, n == 0 ? accent : nil)
                        VStack(alignment: .leading, spacing: 3) { words(56, 3); words(34, 3, dim: true) }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .list:
            VStack(spacing: 0) {
                ForEach(0..<5, id: \.self) { n in
                    HStack(spacing: 6) { square(6, n == 0 ? accent : nil); words(48, 3); Spacer(); words(10, 3, dim: true) }
                        .frame(height: 10.5).padding(.horizontal, 4)
                        .background(look.stripes && n % 2 == 1 ? look.tile : .clear)
                        .overlay(alignment: .bottom) { if look.rowLines { look.dim.opacity(0.4).frame(height: 0.5) } }
                }
            }
        }
    }

    @ViewBuilder private var bar: some View {
        let icons = HStack {
            ForEach(["house", "magnifyingglass", "books.vertical"], id: \.self) { name in
                Image(systemName: name + (look.outlineIcons || name == "magnifyingglass" ? "" : ".fill")).font(.system(size: 8))
                    .foregroundStyle(name == "house" ? (look.bar == .labels ? look.text : look.switchOn) : look.dim).frame(maxWidth: .infinity)
            }
        }
        switch look.bar {
        case .labels: icons.frame(height: 17)
        case .floating: icons.frame(height: 16).background(look.tile, in: Capsule()).padding(.horizontal, 16).padding(.bottom, 4)
        case .metal:
            icons.frame(height: 17).background(LinearGradient(colors: [look.tile.under(.white, 0.3), look.tile.under(.black, 0.2)], startPoint: .top, endPoint: .bottom))
        case .words:
            HStack(spacing: 0) {
                ForEach(0..<3, id: \.self) { n in
                    Capsule().fill(n == 0 ? look.background : look.text).frame(width: 20, height: 3)
                        .frame(maxWidth: .infinity, maxHeight: .infinity).background(n == 0 ? look.text : .clear)
                }
            }
            .frame(height: 14).overlay(alignment: .top) { look.text.frame(height: 1) }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            page.padding(.horizontal, 10).padding(.top, 9)
            Spacer(minLength: 3)
            bar
        }
        .frame(height: 84).frame(maxWidth: .infinity)
        // As tall as a phone, so a photo shows its top, not a strip of its middle.
        .background(alignment: .top) {
            GeometryReader { room in PageBackground().environment(\.theme, look).frame(height: room.size.width * PhoneShape.size.height / PhoneShape.size.width) }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(look.dim.opacity(0.3), lineWidth: 1) }
        .accessibilityHidden(true)
    }
}

/// A small Now Playing in one theme: its colours, type, layout, title spot,
/// seek bar and play button, drawn by the same options as the real screen.
struct ThemePreview: View {
    let look: Theme
    static let hills = UIColor(red: 0.3, green: 0.17, blue: 0.5, alpha: 1), sun = UIColor(red: 1, green: 0.85, blue: 0.48, alpha: 1)

    /// One whose point is the cover's colours is shown with a cover that has some.
    init(look: Theme) { self.look = look.clearCover ? look.followingCover(Self.hills, bright: Self.sun) : look }

    private var ink: Color { look.lightPlaying ? look.text : .white }
    private var titleInk: Color { look.titleTags ? .white : look.colouredTitle ? look.text : ink }

    /// A stand-in cover: the theme's own colours, so every tile differs.
    @ViewBuilder private var art: some View {
        if look.clearCover, !look.coverRoles.isEmpty {
            LinearGradient(colors: [Color(red: 0.2, green: 0.13, blue: 0.45), Color(red: 0.9, green: 0.38, blue: 0.5)], startPoint: .top, endPoint: .bottom)
                .overlay { GeometryReader { room in Circle().fill(Color(uiColor: Self.sun)).frame(width: room.size.width * 0.36).position(x: room.size.width / 2, y: room.size.height * 0.46) } }
                .overlay { GeometryReader { room in Ellipse().fill(Color(red: 0.24, green: 0.14, blue: 0.42)).frame(width: room.size.width * 1.5, height: room.size.height * 0.8).position(x: room.size.width * 0.35, y: room.size.height * 1.02) } }
                .clipped()
        } else { plainArt }
    }

    private var plainArt: some View {
        LinearGradient(colors: [look.switchOn.opacity(0.9), look.tile, look.background],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay(Image(systemName: "music.note").font(.system(size: 18, weight: .semibold)).foregroundStyle(.white.opacity(0.35)))
    }

    /// The titles' letters, tiny.
    private func small(_ size: CGFloat) -> Font {
        look.titleFace.uiFont(size).map { Font($0) } ?? .system(size: size, weight: .bold, design: look.fontDesign)
    }

    /// Bars standing for words, in the theme's type.
    private func words(_ width: CGFloat, _ height: CGFloat, _ opacity: Double) -> some View {
        Capsule().fill(ink.opacity(opacity)).frame(width: width, height: height)
    }

    private var title: some View {
        VStack(alignment: .leading, spacing: look.titleTags ? 3 : 3) {
            // Set big somewhere else on the page.
            if !look.noTitle {
                Text("Song title").font(small(11)).textCase(look.titleCase).foregroundStyle(titleInk)
                    .lineLimit(1).fixedSize().tagged(look.titleTags)
            }
            Text("Artist").font(look.artist(small: 9)).foregroundStyle(titleInk.opacity(0.75))
                .lineLimit(1).fixedSize().tagged(look.titleTags)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var playButton: some View {
        switch look.playButton {
        case .words: Text("PLAY").font(small(12)).foregroundStyle(look.switchOn).fixedSize().frame(height: 30)
        case .outline: Image(systemName: "play.fill").font(.system(size: 10)).foregroundStyle(ink).frame(width: 28, height: 28).overlay(Circle().strokeBorder(ink, lineWidth: 1.5))
        case .record: RecordFace(label: look.switchOn).frame(width: 32, height: 32).overlay(Image(systemName: "play.fill").font(.system(size: 7)).foregroundStyle(look.switchOn.ink(preferring: .white)))
        case .mark: MarkFace(colour: look.switchOn, flat: look.coverEdges).frame(width: 34, height: 34)
            .background { if look.visualizer == .ring { VisualizerPicture(style: .ring, look: look, side: 34 * VisualizerStyle.ringRoom) } }
        default: plainPlay
        }
    }

    private var plainPlay: some View {
        let square = look.playButton == .square, big = look.playButton == .bigRound || square
        let bare = look.playButton == .bare, metal = look.playButton == .metal
        return Image(systemName: "play.fill")
            .font(.system(size: big ? 11 : bare ? 15 : 9))
            .foregroundStyle(metal ? MetalFace.ink : big ? look.switchOn.ink(preferring: .white) : bare || look.glass ? ink : look.lightPlaying ? look.background : .black)
            .frame(width: big ? 30 : 24, height: big ? 30 : 24)
            .background { if metal { MetalFace() } else if square { RoundedRectangle(cornerRadius: min(look.coverRadius / 2, 9)).fill(look.switchOn) } else { Circle().fill(big ? look.switchOn : bare ? .clear : look.glass ? ink.opacity(0.25) : ink) } }
            .shadow(color: big && !square ? look.switchOn.opacity(0.5) : .clear, radius: 5)
    }

    var body: some View {
        // A small Now Playing, laid out by the same options as the real one.
        VStack(spacing: 6) {
            HStack {
                switch look.chrome {
                case .standard:
                    Image(systemName: "chevron.down"); Spacer(); words(36, 4, 0.6); Spacer(); Image(systemName: "ellipsis")
                case .uploadPage:
                    Spacer(); Image(systemName: "chevron.down").padding(3).background(.black.opacity(0.55), in: Circle())
                case .handset:
                    Spacer(); words(18, 3, 0.45); Spacer()
                }
            }
            .font(.system(size: 8, weight: .semibold)).foregroundStyle(ink.opacity(0.9))
            .padding(.top, 10)
            if look.titleSpot == .top { title }
            switch look.layout {
            case .classic where look.noCover:
                Spacer(minLength: 0)
            case .classic where look.coverPlace != nil:
                GeometryReader { room in
                    let place = (look.coverPlace ?? .small).frame(in: room.size)
                    art.frame(width: place.width, height: place.height)
                        .clipShape(RoundedRectangle(cornerRadius: min(look.coverRadius, 8), style: .continuous))
                        .modifier(CoverDress(theme: look))
                        .offset(x: place.minX, y: place.minY)
                }
            case .classic where look.coverEdges:
                // Up to the picture's own edges.
                Color.clear.overlay { art.padding(.horizontal, -10) }
            case .classic:
                art.aspectRatio(1, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: min(look.coverRadius, 8), style: .continuous))
                    .modifier(CoverDress(theme: look))
                    .overlay(alignment: .bottom) {
                        if look.reflection {
                            LinearGradient(colors: [look.tile.opacity(0.7), .clear], startPoint: .top, endPoint: .bottom).frame(height: 9).offset(y: 10)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, look.ruled ? 16 : 10).padding(.bottom, look.reflection ? 8 : 0)
            case .disc where look.coverPlace != nil:
                GeometryReader { room in
                    let place = (look.coverPlace ?? .small).frame(in: room.size)
                    DiscFace(style: look.discStyle) { art }.frame(width: place.width, height: place.height).offset(x: place.minX, y: place.minY)
                }
            case .disc:
                DiscFace(style: look.discStyle) { art }
                    .overlay {
                        if look.seekBar == .arc {
                            ZStack {
                                ArcShape(start: 150, sweep: 240).stroke(ink.opacity(0.25), lineWidth: 2)
                                ArcShape(start: 150, sweep: 96).stroke(look.switchOn, lineWidth: 2)
                            }
                            .padding(-5)
                        }
                    }
                    .padding(.horizontal, 22).padding(.vertical, 4)
            case .fullArt:
                Spacer(minLength: 0)
            }
            if look.display {
                VStack(spacing: 2) {
                    Text("Song title").font(small(10)).textCase(look.titleCase)
                    Text("Artist").font(look.artist(small: 8)).opacity(0.75)
                    Capsule().fill(DisplayFace.ink.opacity(0.25)).frame(height: 2)
                        .overlay(alignment: .leading) { Capsule().fill(DisplayFace.ink).frame(width: 30) }
                }
                .lineLimit(1).padding(5).frame(maxWidth: .infinity).modifier(DisplayFace())
            } else if look.titleSpot != .top {
                HStack {
                    title
                    Image(systemName: look.mark.symbol(false)).font(.system(size: 9)).foregroundStyle(ink)
                }
            }
            if !look.display, look.seekBar != .arc || look.layout != .disc {
                SeekPreview(look: look).frame(height: look.seekBar == .mirror ? 16 : 8)
            }
            HStack {
                if look.tapsArt {
                    Image(systemName: look.mark.symbol(false)); Spacer(); Image(systemName: "quote.bubble"); Spacer()
                    Image(systemName: "square.and.arrow.up"); Spacer(); Image(systemName: "list.bullet"); Spacer(); Image(systemName: "ellipsis")
                } else {
                if look.chrome != .handset || look.markRow || look.ruled { Image(systemName: "shuffle") }
                Spacer()
                if look.buttonsSide == .left { playButton; Spacer() }
                Image(systemName: "backward.fill")
                Spacer()
                if look.buttonsSide == .middle { playButton; Spacer() }
                Image(systemName: "forward.fill")
                Spacer()
                if look.buttonsSide == .right { playButton; Spacer() }
                if look.markRow, !look.ruled { Text("1×").fontWeight(.bold) } else if look.chrome != .handset || look.ruled { Image(systemName: "repeat") }
                }
            }
            .font(.system(size: 8, weight: .semibold)).foregroundStyle(ink)
            // The bars around the button need more.
            .padding(.bottom, look.visualizer == .ring ? 16 : look.ruled ? 2 : 10)
            if look.ruled {
                let scale = SpeedScale(presets: [0.8, 0.9, 1, 1.25, 1.5])
                Canvas { context, size in SpeedTicks(at: scale.place(1), ink: ink, scale: scale).draw(VisualizerMeter.still.levels, in: &context, size: size) }
                    .frame(height: 12)
                    .overlay(alignment: .leading) { GeometryReader { room in Capsule().fill(look.switchOn).frame(width: 2).offset(x: room.size.width * scale.place(1) - 1) } }
                HStack(spacing: 3) { ForEach(0..<5, id: \.self) { Capsule().fill($0 == 2 ? look.switchOn : ink.opacity(0.2)) } }
                    .frame(height: 6).padding(.top, 3).padding(.bottom, 9)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 220)
        // Its own theme's type, not the one in use.
        .fontDesign(nil)
        .overlay { LayerArt(look: look, place: .overPlayer) }
        .background { LayerArt(look: look, place: .behindPlayer) }
        .background {
            if look.litRoom && look.layout != .fullArt {
                look.background.overlay { art.frame(width: 190, height: 190).blur(radius: 34).saturation(1.5).opacity(0.5).offset(y: 24) }
            } else if look.calmPlayer && look.coverEdges {
                Color(uiColor: CalmColours.plain(look.playButton == .mark ? Self.hills : UIColor(look.switchOn)))
            } else if look.calmPlayer && look.layout != .fullArt {
                art.blur(radius: 30, opaque: true).saturation(0.6).overlay(LinearGradient(colors: [.black.opacity(0.3), .black.opacity(0.6)], startPoint: .top, endPoint: .bottom))
            } else if look.artBlur && look.layout != .fullArt {
                art.blur(radius: 14, opaque: true).overlay(Color.black.opacity(0.28))
            } else if look.layout == .fullArt {
                art.overlay(LinearGradient(colors: [.black.opacity(0.1), .black.opacity(0.7)], startPoint: .center, endPoint: .bottom))
            } else if let image = look.ownPicture {
                PhotoPeek(look: look, image: image, base: look.lightPlaying || look.scheme == .dark ? look.background : Color(white: 0.07))
            } else {
                LinearGradient(colors: look.fadeTo != nil && !look.tintsFromCover && (look.lightPlaying || look.scheme == .dark) ? [look.background, look.foot]
                               : look.lightPlaying ? [look.tile, look.foot] : [look.playerBase, look.scheme == .dark ? look.foot : Color(white: 0.07)],
                               startPoint: .top, endPoint: .init(x: 0.5, y: 0.8))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .environment(\.colorScheme, look.lightPlaying ? .light : .dark)
        .environment(\.playerInk, ink)
        .accessibilityHidden(true)
    }
}

/// Adds a theme someone shared: pasted text or a theme file. Shows it first,
/// and what was left out, before anything is added. Themes are plain text
/// read by `ThemeFile`, so they can only pick colours and the app's own parts.
struct AddThemeView: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    let add: (ThemeSpec) -> Void
    /// One picked in the gallery: there's nothing to paste or open.
    private let start: ThemeSpec?
    @State private var result: Result<ThemeFile.Result, ThemeFile.Problem>?
    @State private var high: CGFloat?
    @State private var picking = false
    /// Told how tall it is.
    private let measured: (CGFloat?) -> Void

    init(start: ThemeSpec? = nil, measured: @escaping (CGFloat?) -> Void = { _ in }, add: @escaping (ThemeSpec) -> Void) {
        self.start = start
        self.measured = measured
        self.add = add
        _result = State(initialValue: start.map { .success(ThemeFile.Result(spec: $0, ignored: [])) })
    }

    private var found: ThemeFile.Result? {
        if case .success(let r) = result { return r }
        return nil
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if start == nil {
                    Text("Paste a theme someone shared with you, or open a theme file. A theme is plain text: colors and the app's own parts, nothing else. A color.ini color scheme works too. The app checks every theme and leaves out anything it doesn't know, so a theme can't reach your account, files or music. Still, only add themes from people you trust.")
                        .font(.subheadline).foregroundStyle(theme.dim)
                    Text("Is it a code? Point your \(ThisDevice.name)’s Camera at it and tap the link.")
                        .font(.subheadline).foregroundStyle(theme.dim)
                    HStack(spacing: 12) {
                        PasteButton(payloadType: String.self) { strings in
                            let text = strings.first ?? ""
                            Task { @MainActor in result = ThemeFile.read(text) }
                        }
                        .labelStyle(.titleAndIcon)
                        .accessibilityIdentifier("pasteTheme")
                        Chip(title: "Open a file") { picking = true }
                            .accessibilityIdentifier("openThemeFile")
                    }
                    }
                    if let found, let look = found.spec.theme() {
                        HStack(alignment: .top, spacing: 14) {
                            // The real Now Playing in this theme, with your song.
                            PhonePreview(look: look.inCover(CoverTint.shared))
                                .aspectRatio(PhoneShape.size.width / PhoneShape.size.height, contentMode: .fit)
                                .frame(width: 170)
                                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                            VStack(alignment: .leading, spacing: 6) {
                                Text(found.spec.name).font(.headline).foregroundStyle(theme.text)
                                if let detail = found.spec.detail, start != nil {
                                    Text(detail).font(.subheadline).foregroundStyle(theme.text)
                                }
                                if start?.detail == nil {
                                    Text(found.spec.summary.isEmpty ? "Colors" : found.spec.summary)
                                        .font(.caption).foregroundStyle(theme.dim)
                                }
                                if found.schemes.count > 1 {
                                    Picker("Colors", selection: Binding(get: { found.spec.id }, set: { id in
                                        guard let pick = found.schemes.first(where: { $0.id == id }) else { return }
                                        result = .success(ThemeFile.Result(spec: pick, ignored: found.ignored, schemes: found.schemes))
                                    })) {
                                        ForEach(found.schemes, id: \.id) { Text($0.name).tag($0.id) }
                                    }
                                    .pickerStyle(.menu).tint(theme.text)
                                    .accessibilityIdentifier("themeSchemes")
                                }
                                if !found.ignored.isEmpty {
                                    Text("Left out: " + found.ignored.prefix(6).joined(separator: ", "))
                                        .font(.caption).foregroundStyle(theme.dim)
                                        .accessibilityIdentifier("themeLeftOut")
                                }
                            }
                        }
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("sharedThemePreview")
                    } else if case .failure(let problem) = result {
                        Text(problem.message).font(.subheadline).foregroundStyle(.red)
                            .accessibilityIdentifier("themeProblem")
                    }
                }
                // Full width, or with few words the page is narrower than its sheet.
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }
            .fitRoom($high)
            .background(theme.background.ignoresSafeArea())
            .navigationTitle(start?.name ?? "Add a shared theme")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { BarButton("Cancel") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    BarButton("Add", bold: true) {
                        if let found { add(found.spec); dismiss() }
                    }
                    .disabled(found == nil)
                    .accessibilityIdentifier("addTheme")
                }
            }
            .fileImporter(isPresented: $picking, allowedContentTypes: [.json, .plainText, .text] + [UTType(filenameExtension: "ini")].compactMap { $0 }) { picked in
                guard case .success(let url) = picked else { return }
                result = Self.readFile(url)
            }
        }
        .cleanTaps()
        .fitSheet(high, usual: [.large])
        .onChange(of: high, initial: true) { _, now in measured(now) }
    }

    /// Checks the size before reading any of it.
    static func readFile(_ url: URL) -> Result<ThemeFile.Result, ThemeFile.Problem> {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize else { return .failure(.notText) }
        guard size <= ColorIni.maxBytes else { return .failure(.tooBig) }
        guard let data = try? Data(contentsOf: url), data.count <= ColorIni.maxBytes,
              let text = String(data: data, encoding: .utf8) else { return .failure(.notText) }
        return ThemeFile.read(text)
    }
}


/// The top-left half of a rectangle, cut corner to corner.
struct DiagonalHalf: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}
