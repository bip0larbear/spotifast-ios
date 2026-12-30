import SwiftUI

/// Making a theme one easy choice at a time: a question, a big phone that
/// changes at a touch, and big pictures to pick from. Everything finer is
/// behind All tools, the full editor on the same theme.
struct ThemeMaker<Phone: View>: View {
    @Environment(\.theme) private var theme
    let spec: ThemeSpec
    let look: Theme
    /// The step: the tool whose part it is. The last one is `naming`.
    @Binding var tool: EditorTool
    @Binding var name: String
    @Binding var naming: Bool
    /// The page the phone shows, to look round before saving.
    @Binding var screen: CanvasScreen
    /// The sticker last touched on the phone.
    @Binding var sticker: Int?
    let photo: (dark: Palette, bright: Palette)?
    let canUndo: Bool
    /// Dressed for the song that plays, as the phone shows it.
    let dress: (ThemeSpec) -> Theme?
    let apply: (ThemeSpec) -> Void
    /// The main colour, while it's being picked.
    let tint: (String) -> Void
    let undo: () -> Void
    let pickPhoto: () -> Void
    /// One more photo, to take turns with yours.
    let addPhoto: () -> Void
    let allTools: () -> Void
    let tryIt: () -> Void
    let save: () -> Void
    let close: () -> Void
    @ViewBuilder let phone: () -> Phone

    @State private var tinting = false
    /// Words of your own: being written, and the sticker they're for (nil: a new one).
    @State private var writing = false
    @State private var words = ""
    @State private var wordsAt: Int?
    /// The theme as each step found it, and as it left it.
    @State private var before: [EditorTool: ThemeSpec] = [:]
    @State private var left: [EditorTool: ThemeSpec] = [:]
    @AppStorage("triesMade") private var made = 0

    private var steps: [EditorTool] { EditorTool.easy(photo: spec.picture != nil) }
    private var at: Int { steps.firstIndex(of: tool) ?? 0 }
    private var ready: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        VStack(spacing: 0) {
            top
            HStack(spacing: 4) {
                side("arrow.uturn.backward", "Undo", id: "makerUndo", enabled: canUndo, undo)
                phone()
                side("slider.horizontal.3", "All tools", id: "allTools", enabled: true, allTools)
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .layoutPriority(1)
            strip
            Boxed { tray }
                .frame(height: max(216, PhoneShape.size.height * 0.31))
                .frame(maxWidth: .infinity)
                .background(theme.tile.opacity(0.5))
            foot
        }
        .onAppear { if !steps.contains(tool) { tool = .colours }; arrive() }
        .onChange(of: spec) { _, now in left[tool] = now }
        .onChange(of: tool) { _, now in
            naming = false
            // A part touched in the phone that has no step of its own.
            if !steps.contains(now) { tool = .colours } else { arrive() }
        }
        .onChange(of: naming) { _, on in if !on { screen = .nowPlaying } }
        .alert("Your words", isPresented: $writing) {
            TextField("A name, a joke, anything", text: $words).accessibilityIdentifier("makerWordsField")
            Button("Cancel", role: .cancel) {}
            Button("Done", action: putWords)
        }
        .sheet(isPresented: $tinting) {
            ColourPage(title: "Main colour", hex: Binding(get: { look.switchOn.hex }, set: tint)).ignoresSafeArea().presentationDetents([.medium, .large])
        }
    }

    private var question: String {
        tool == .layers && spec.layers?.isEmpty == false ? "Drag them on the phone" : tool.question(photo: spec.picture != nil)
    }

    private var top: some View {
        HStack(spacing: 8) {
            BarIcon(systemName: "chevron.left", label: "Close", action: close).fontWeight(.semibold).accessibilityIdentifier("BackButton")
            Group {
                if naming {
                    TextField("Give it a name", text: $name)
                        .padding(.horizontal, 10).frame(height: 40)
                        .background(theme.tile, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .submitLabel(.done)
                        .accessibilityLabel("Theme name").accessibilityIdentifier("themeName")
                } else {
                    Text(question).accessibilityAddTraits(.isHeader).accessibilityIdentifier("makerQuestion").contentTransition(.opacity)
                }
            }
            .font(.title3.weight(.bold)).multilineTextAlignment(.center).lineLimit(1).minimumScaleFactor(0.7)
            .foregroundStyle(theme.text).frame(maxWidth: .infinity)
            Color.clear.frame(width: 44, height: 44)
        }
        .padding(.horizontal, 8).frame(height: 50)
    }

    private func side(_ symbol: String, _ label: String, id: String, enabled: Bool, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            VStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 16, weight: .semibold)).frame(width: 40, height: 40).background(theme.tile, in: Circle())
                Text(label).font(.system(size: 10, weight: .semibold)).fixedSize()
            }
            .foregroundStyle(theme.text).opacity(enabled ? 1 : 0.35).frame(width: 56).contentShape(Rectangle())
        }
        .disabled(!enabled).accessibilityIdentifier(id)
    }

    /// Where you are, and a way to any other step.
    private var strip: some View {
        HStack(spacing: 0) {
            ForEach(Array(steps.enumerated()), id: \.element) { i, step in
                stepButton(step.icon, step.easyName(photo: spec.picture != nil), on: !naming && step == tool, past: naming || i < at, id: "step-\(step.rawValue)") { go(step) }
            }
            stepButton("checkmark", "Save", on: naming, past: false, id: "step-save") { naming = true }
        }
        .padding(.horizontal, 6).padding(.bottom, 4)
    }

    private func stepButton(_ symbol: String, _ label: String, on: Bool, past: Bool, id: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            VStack(spacing: 3) {
                Image(systemName: symbol).font(.system(size: 13, weight: .bold)).frame(width: 30, height: 30)
                    .background(on ? look.switchOn : theme.tile, in: Circle())
                    .foregroundStyle(on ? look.switchOn.ink(preferring: .white) : past ? theme.text : theme.dim)
                Text(label).font(.system(size: 10, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
                    .foregroundStyle(on ? theme.text : theme.dim)
            }
            .frame(maxWidth: .infinity, minHeight: 48).contentShape(Rectangle())
        }
        .accessibilityLabel(label).accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier(id)
    }

    private var foot: some View {
        HStack(spacing: 10) {
            if naming || at > 0 {
                big("Back", nil, theme.tile, theme.text, id: "makerBack") { if naming { naming = false } else { go(steps[at - 1]) } }
                    .frame(width: naming ? nil : 74)
            }
            if naming {
                big("Save", "checkmark", look.switchOn, look.switchOn.ink(preferring: .white), id: "saveTheme", save).disabled(!ready).opacity(ready ? 1 : 0.4)
            } else {
                big("Surprise me", "dice.fill", theme.tile, theme.text, id: "makerSurprise", surprise)
                big("Next", nil, look.switchOn, look.switchOn.ink(preferring: .white), id: "makerNext") {
                    if at + 1 < steps.count { go(steps[at + 1]) } else { naming = true }
                }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .background(theme.tile.opacity(0.5).ignoresSafeArea(edges: .bottom))
    }

    private func big(_ title: String, _ symbol: String?, _ fill: Color, _ ink: Color, id: String, _ act: @escaping () -> Void) -> some View {
        Button { Haptics.tick(); act() } label: {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol).accessibilityHidden(true) }
                Text(title).lineLimit(1).minimumScaleFactor(0.75)
            }
            .font(.subheadline.weight(.bold)).foregroundStyle(ink)
            .padding(.horizontal, 8).frame(maxWidth: .infinity, minHeight: 46).background(fill, in: Capsule())
        }
        .accessibilityIdentifier(id)
    }

    // MARK: The pictures

    @ViewBuilder private var tray: some View {
        if naming {
            VStack(spacing: 12) {
                Picker("Page", selection: $screen) { ForEach(CanvasScreen.allCases) { Text($0.title).tag($0) } }
                    .pickerStyle(.segmented).accessibilityIdentifier("makerPages")
                Text(spec.picture == nil ? "Name it at the top, or keep this name." : spec.homeArt == true ? "Your photo is on top of Home, too." : "Your photo is softly behind every page.").font(.subheadline).foregroundStyle(theme.dim).lineLimit(1).minimumScaleFactor(0.7)
                big("Try it in the app first", "play.fill", theme.tile, theme.text, id: "testTheme", tryIt).frame(maxWidth: 280)
                if spec.layers?.contains(where: { !ThemeLayer.sung.contains($0.kind) }) == true {
                    Toggle("Stickers on every page", isOn: Binding(get: { spec.stickersEverywhere }, set: { on in
                        // The page you look at stays, to see them come and go.
                        let page = screen
                        var new = spec
                        new.stickersEverywhere = on
                        apply(new)
                        screen = page
                    }))
                    .font(.subheadline.weight(.semibold)).foregroundStyle(theme.text)
                    // Our switch takes its color from the theme, not from a tint.
                    .environment(\.theme, look).accessibilityIdentifier("stickersEverywhere")
                } else {
                    Text("You can change it any time from Themes.").font(.caption).foregroundStyle(theme.dim)
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 12).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(spacing: 0) {
            tools
            ScrollView(.vertical, showsIndicators: false) {
                // The five shapes of a photo side by side: the last two were below the edge.
                WrapRow(least: shapes ? 58 : 100, gap: shapes ? 8 : 10, line: 12) { choices }.padding(.horizontal, 16).padding(.vertical, 12)
            }
            .id(tool)
            }
        }
    }

    /// Finer touches for this step's part, always in the same place.
    @ViewBuilder private var tools: some View {
        switch tool {
        case .layers: stickerRow
        case .title: letterRow
        case .cover where spec.picture != nil: dayRow
        case .cover where spec.sizesCover: coverRow
        default: EmptyView()
        }
    }

    /// Up to seven photos that take turns, one a day.
    private var dayRow: some View {
        let count = 1 + (spec.otherPhotos?.count ?? 0)
        return HStack(spacing: 8) {
            Text(count == 1 ? "A new photo every day?" : "\(count) photos, a new one every day").foregroundStyle(theme.text).lineLimit(1).minimumScaleFactor(0.7)
                .accessibilityIdentifier("makerDays")
            Spacer(minLength: 4)
            if count < ThemeSpec.mostPhotos { capsule("Add photo", "plus", on: false, id: "makerAddPhoto", addPhoto) }
        }
        .font(.subheadline.weight(.semibold)).padding(.horizontal, 16).frame(height: 46)
    }

    private var coverRow: some View {
        HStack(spacing: 4) {
            Text("Size of the cover").foregroundStyle(theme.text)
            Spacer(minLength: 4)
            tweak("minus", "Smaller cover", id: "coverSmaller") { $0.sizeCover(by: 1 / 1.15) }
            tweak("plus", "Bigger cover", id: "coverBigger") { $0.sizeCover(by: 1.15) }
        }
        .font(.subheadline.weight(.semibold)).padding(.horizontal, 16).frame(height: 46)
    }

    /// Size, and with no photo behind, the bends.
    private var letterRow: some View {
        HStack(spacing: 4) {
            tweak("textformat.size.smaller", "Smaller letters", id: "lettersSmaller") { $0.sizeTitle(up: false) }
            tweak("textformat.size.larger", "Bigger letters", id: "lettersBigger") { $0.sizeTitle(up: true) }
            if spec.picture == nil {
                    HStack(spacing: 4) {
                        ForEach(LetterBend.allCases) { bend in
                            chip(bend.name, nil, on: spec.titleBend == bend && !spec.titleRaised, id: "makerBend-\(bend.rawValue)") { apply(spec.bending(bend, from: before[.title] ?? spec)) }
                            if bend == .straight {
                                chip("3D", nil, on: spec.titleRaised, id: "makerRaised") { apply(spec.bending(.straight, raised: true, from: before[.title] ?? spec)) }
                            }
                        }
                    }
                    .padding(.trailing, 12)
            } else { Spacer(minLength: 0) }
        }
        .padding(.leading, 12).frame(height: 46)
    }

    private func capsule(_ label: String, _ symbol: String?, on: Bool, id: String, _ act: @escaping () -> Void) -> some View {
        Button { Haptics.tick(); act() } label: {
            HStack(spacing: 5) {
                if let symbol { Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).accessibilityHidden(true) }
                Text(label).font(.subheadline.weight(.semibold)).lineLimit(1).fixedSize()
            }
            .foregroundStyle(on ? theme.background : theme.text)
            .padding(.horizontal, 12).frame(height: 34).background(on ? theme.text : theme.tile, in: Capsule())
            .frame(height: 44).contentShape(Rectangle())
        }
        .accessibilityLabel(label).accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier(id)
    }

    /// One of a row that all fit side by side: nothing is hidden past the edge.
    private func chip(_ label: String, _ symbol: String?, on: Bool, id: String, _ act: @escaping () -> Void) -> some View {
        Button { Haptics.tick(); act() } label: {
            VStack(spacing: 2) {
                if let symbol { Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).frame(height: 17).accessibilityHidden(true) }
                Text(label).font(.system(size: symbol == nil ? 13 : 11, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundStyle(on ? theme.background : theme.text)
            .padding(.horizontal, 3).frame(maxWidth: .infinity).frame(height: symbol == nil ? 36 : 42)
            .background(on ? theme.text : theme.tile, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .frame(height: 44).contentShape(Rectangle())
        }
        .accessibilityLabel(label).accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier(id)
    }

    /// For the sticker you touched; before that, single ones to put on.
    @ViewBuilder private var stickerRow: some View {
        HStack(spacing: 4) {
            if let at = sticker, let one = spec.layers.flatMap({ $0.indices.contains(at) ? $0[at] : nil }) {
                Text(one.kind.name).font(.subheadline.weight(.semibold)).foregroundStyle(theme.text).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 4)
                if one.kind == .words {
                    Button { write(at) } label: { round("pencil") }.accessibilityLabel("Change the words").accessibilityIdentifier("stickerWrite")
                }
                tweak("minus", "Smaller", id: "stickerSmaller") { $0.layer(at) { $0.size = max(0.06, $0.size / 1.15) } }
                tweak("plus", "Bigger", id: "stickerBigger") { $0.layer(at) { $0.size = min(1.6, $0.size * 1.15) } }
                tweak("rotate.right", "Turn", id: "stickerTurn") { $0.layer(at) { $0.turn += 15 } }
                tweak("trash", "Remove", id: "stickerRemove") { $0.layers?.remove(at: at); if $0.layers?.isEmpty == true { $0.layers = nil } }
                Button { sticker = nil } label: { Text("Done").font(.subheadline.weight(.bold)).foregroundStyle(theme.text).padding(.leading, 6).frame(height: 44).contentShape(Rectangle()) }
                    .accessibilityHint("Back to the stickers to add").accessibilityIdentifier("stickerDone")
            } else {
                    HStack(spacing: 6) {
                        chip("Words", "character.cursor.ibeam", on: false, id: "makerWords") { write(nil) }
                            .disabled((spec.layers?.count ?? 0) >= ThemeLayer.most)
                        ForEach(PhotoExtra.allCases) { extra in
                            let on = extra.isOn(spec)
                            chip(extra.name, extra.symbol, on: on, id: "makerExtra-\(extra.rawValue)") {
                                var new = spec
                                extra.put(!on, &new)
                                new.settle(from: spec)
                                apply(new)
                            }
                            .disabled(!on && !extra.fits(spec))
                        }
                    }
            }
        }
        .padding(.horizontal, 16).frame(height: 46).frame(maxWidth: .infinity)
    }

    private func round(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.system(size: 14, weight: .bold)).foregroundStyle(theme.text)
            .frame(width: 34, height: 34).background(theme.tile, in: Circle()).frame(width: 44, height: 44).contentShape(Rectangle())
    }

    private func write(_ at: Int?) {
        wordsAt = at
        words = at.flatMap { spec.layers?[$0].words } ?? ""
        writing = true
    }

    private func putWords() {
        guard let (new, at) = spec.saying(words, at: wordsAt) else { return }
        apply(new)
        sticker = at
    }

    private func tweak(_ symbol: String, _ label: String, id: String, _ make: @escaping (inout ThemeSpec) -> Void) -> some View {
        Button {
            var new = spec
            make(&new)
            new.settle(from: spec)
            if (new.layers?.count ?? 0) < (spec.layers?.count ?? 0) { sticker = nil }
            apply(new)
        } label: {
            round(symbol)
        }
        .accessibilityLabel(label).accessibilityIdentifier(id)
    }

    @ViewBuilder private var choices: some View {
        switch tool {
        case .start:
            Button(action: pickPhoto) {
                tile(spec.picture == nil ? "Your photo" : "Another photo", chosen: false, high: tall) {
                    VStack(spacing: 6) {
                        Image(systemName: "photo.badge.plus").font(.title)
                        Text("You, a pet, a place").font(.system(size: 10, weight: .semibold)).multilineTextAlignment(.center)
                    }
                    .foregroundStyle(.white).padding(6).frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(LinearGradient(colors: [Color(red: 0.93, green: 0.45, blue: 0.3), Color(red: 0.66, green: 0.2, blue: 0.45), Color(red: 0.25, green: 0.13, blue: 0.4)],
                                               startPoint: .topLeading, endPoint: .bottomTrailing))
                }
            }
            .accessibilityLabel(spec.picture == nil ? "Your photo" : "Another photo").accessibilityIdentifier("start-photo")
            ForEach(StarterLook.all) { item in whole(item.spec(id: spec.id, name: spec.name), item.name, id: "look-\(item.id)") }
            // No photo of your own at hand: these come with the app.
            ForEach(PackedPhoto.themes, id: \.id) { item in whole(item.called(spec.name, id: spec.id), item.name, id: "photo-\(item.id)") }
            ForEach(Theme.everything.filter { ThemeSpec.kept($0.id) != spec.id }) { item in whole(ThemeSpec(from: item, id: spec.id, name: spec.name), item.name, id: item.id) }
        case .colours:
            ForEach(photo.map { [$0.dark, $0.bright] } ?? []) { colours($0) }
            Button { tinting = true } label: {
                tile("Your own", chosen: false) {
                    AngularGradient(colors: [.red, .yellow, .green, .cyan, .blue, .purple, .red], center: .center)
                        .overlay { Circle().fill(look.switchOn).frame(width: 44, height: 44).overlay(Circle().strokeBorder(.white, lineWidth: 3)) }
                }
            }
            .accessibilityLabel("Your own main colour").accessibilityHint("Opens every colour").accessibilityIdentifier("ownColour")
            ForEach(Palette.friendly) { colours($0) }
        case .layers:
            // With only a lamp, "None" with the lamp's own button says the same.
            if before[tool]?.layers?.contains(where: { $0.kind != .glow }) == true { choice("As it was", id: "as-it-was", before[tool] ?? spec, high: low) { ThemePreview(look: $0) } }
            choice("None", id: "extra-none", bare, high: low) { ThemePreview(look: $0) }
            ForEach(LayerSet.all) { set in choice(set.name, id: "extra-\(set.id)", wearing(set), high: low, on: set.isOn(spec)) { ThemePreview(look: $0) } }
        default:
            // Something finer than these, from a finished look or All tools.
            if let part = tool.part, let old = before[tool], let was = dress(old), !options.contains(where: { $0.shows(was) }) {
                option("As it was", id: "as-it-was", spec.wearing(part, of: old), on: tool.mark(look) == tool.mark(was))
            }
            ForEach(options) { item in option(item.name, id: item.id, item.on(spec), on: item.shows(look)) }
        }
    }

    private func tile<Picture: View>(_ label: String?, chosen: Bool, high: CGFloat = 104, @ViewBuilder _ picture: () -> Picture) -> some View {
        VStack(spacing: 5) {
            picture()
                .frame(minWidth: 0, maxWidth: .infinity).frame(height: high).contentShape(Rectangle())
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(chosen ? theme.text : theme.dim.opacity(0.25), lineWidth: chosen ? 4 : 1))
            if let label { Text(label).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75).foregroundStyle(theme.text) }
        }
    }

    private var shapes: Bool { tool == .cover && spec.picture != nil }
    private var tall: CGFloat { 150 }
    /// Under a row of tools, so the names below still show.
    private var low: CGFloat { 122 }

    /// A theme's own picture, big enough to tell what it is.
    private func choice<Picture: View>(_ label: String, id: String, _ new: ThemeSpec, high: CGFloat = 150, on: Bool = false, @ViewBuilder _ picture: @escaping (Theme) -> Picture) -> some View {
        // A set is still the one worn with a sticker of it dragged elsewhere.
        let chosen = on || new == spec, worn = dress(new) ?? look
        return Button { sticker = nil; apply(new) } label: {
            // All of it: the letters at the top are often the best part.
            tile(label, chosen: chosen, high: high) {
                Boxed { picture(worn).frame(width: 144, height: 220).scaleEffect(high / 220).frame(height: high) }
                    .frame(maxWidth: .infinity).background(worn.background)
            }
        }
        .accessibilityLabel(label).accessibilityAddTraits(chosen ? .isSelected : []).accessibilityIdentifier(id)
    }

    private func whole(_ new: ThemeSpec, _ label: String, id: String) -> some View {
        var tidy = new
        tidy.dropHidden()
        tidy.settle(from: spec)
        return choice(label, id: "template-\(id)", tidy) { ThemePreview(look: $0) }
    }

    private func colours(_ palette: Palette) -> some View {
        var new = spec
        palette.paint(&new)
        new.lightPlayer = !palette.dark
        // The song's name in the colour the picture of it shows.
        new.titleColoured = true
        new.settle(from: spec)
        let chosen = new == spec
        func paint(_ hex: String) -> Color { ThemeSpec.color(hex) ?? .gray }
        return Button { apply(new) } label: {
            tile(palette.plain, chosen: chosen) {
                VStack(spacing: 10) {
                    Text("Song").font(.title3.weight(.bold)).foregroundStyle(paint(palette.text))
                    HStack(spacing: 8) {
                        Circle().fill(paint(palette.tile)).frame(width: 20, height: 20)
                        Image(systemName: "play.fill").font(.footnote).foregroundStyle(paint(palette.accent).ink(preferring: .white))
                            .frame(width: 36, height: 36).background(paint(palette.accent), in: Circle())
                        Circle().fill(paint(palette.dim)).frame(width: 20, height: 20)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity).background(paint(palette.background))
            }
        }
        .accessibilityLabel(palette.plain).accessibilityAddTraits(chosen ? .isSelected : []).accessibilityIdentifier("palette-\(palette.id)")
    }

    private var options: [MakerOption] { MakerOption.of(tool, disc: look.layout == .disc, photo: spec.picture != nil) }

    /// The part alone, close up, in your own colours.
    private func option(_ label: String, id: String, _ new: ThemeSpec, on chosen: Bool) -> some View {
        let worn = dress(new) ?? look
        return Button { if !chosen { apply(new) } } label: {
            tile(label, chosen: chosen) {
                Boxed { MakerPicture(tool: tool, look: worn) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity).background(worn.background)
            }
        }
        .accessibilityLabel(label).accessibilityAddTraits(chosen ? .isSelected : []).accessibilityIdentifier(id)
    }

    /// Without any sticker, from the theme as this step found it: some sets
    /// bring colours or take the cover away, and those go with them.
    private var bare: ThemeSpec {
        var new = before[.layers] ?? spec
        new.takeOffStickers()
        new.settle(from: spec)
        return new
    }

    private func wearing(_ set: LayerSet) -> ThemeSpec {
        // The one you wear shows what you did with it.
        set.isOn(spec) ? spec : set.on(bare, from: spec)
    }

    // MARK: Going on

    private func go(_ step: EditorTool) {
        naming = false
        withAnimation(.easeOut(duration: 0.2)) { tool = step }
    }

    /// Back at a step with nothing else changed, its first picture stays.
    private func arrive() {
        if before[tool] == nil || left[tool] != spec { before[tool] = spec }
    }

    /// This step's part by chance; on the first step, a whole look.
    private func surprise() {
        switch tool {
        case .start:
            made += 1
            apply(NewMix.of(spec, made, keep: [], photo: photo?.dark, day: photo?.bright))
        case .colours:
            guard let palette = Palette.all.filter({ $0.background != spec.background }).randomElement() else { return }
            var new = spec
            palette.paint(&new)
            new.lightPlayer = !palette.dark
            new.titleColoured = true
            apply(new)
        case .layers:
            if let set = LayerSet.all.filter({ $0.layers != spec.layers }).randomElement() { apply(wearing(set)) }
        default:
            if let item = options.filter({ !$0.shows(look) }).randomElement() { apply(item.on(spec)) }
        }
    }
}

/// One named choice for a part.
struct MakerOption: Identifiable {
    let id: String, name: String
    let shows: (Theme) -> Bool
    let make: (inout ThemeSpec) -> Void

    func on(_ spec: ThemeSpec) -> ThemeSpec {
        var new = spec
        make(&new)
        new.settle(from: spec)
        return new
    }

    static func of(_ tool: EditorTool, disc: Bool, photo: Bool = false) -> [MakerOption] {
        switch tool {
        case .cover where photo:
            PhotoForm.allCases.map { form in
                MakerOption(id: "shape-\(form.rawValue)", name: form.name, shows: { $0.pictureForm == form }) {
                    $0.pictureForm = form == .full ? nil : form.rawValue
                    if form != .full { $0.noCover = true; $0.smallCover = false }
                }
            }
        case .cover:
            [cover("big", "Big square") { _ in },
             cover("full", "Full screen") { $0.layout = PlayerLayout.fullArt.rawValue },
             cover("vinyl", "Record") { $0.layout = PlayerLayout.disc.rawValue; $0.discStyle = DiscStyle.vinyl.rawValue },
             cover("cd", "CD") { $0.layout = PlayerLayout.disc.rawValue; $0.discStyle = DiscStyle.cd.rawValue },
             cover("tilted", "Tilted") { $0.coverScale = 0.84; $0.coverX = 0.5; $0.coverY = 0.5; $0.coverTurn = 0.25 },
             cover("small", "Small") { $0.coverScale = 0.56; $0.coverX = 0.5; $0.coverY = 0.5 },
             cover("mono", "Black and white") { $0.coverInk = CoverInk.mono.rawValue },
             cover("none", "No cover") { $0.noCover = true }]
        case .title:
            TitleFace.allCases.map { face in
                MakerOption(id: "face-\(face.rawValue)", name: face == .same ? "Plain" : face.name, shows: { $0.titleFace == face }) { spec in
                    spec.titleFace = face.rawValue
                    if let at = spec.layers?.firstIndex(where: { $0.kind == .title }) { spec.layer(at) { $0.face = face.rawValue } }
                }
            }
        case .seek:
            // The one round the disc needs a disc.
            SeekBarStyle.allCases.filter { $0 != .arc || disc }.map { bar in
                MakerOption(id: "seek-\(bar.rawValue)", name: bar.name, shows: { $0.seekBar == bar && !$0.noSeek && !$0.waveScroll && !$0.display }) {
                    $0.seekBar = bar.rawValue; $0.noSeek = false; $0.waveScroll = false; $0.waveBubbles = false; $0.display = false
                }
            }
        case .buttons:
            PlayButtonStyle.allCases.filter { $0 != .metal }.map { play in
                MakerOption(id: "play-\(play.rawValue)", name: play.name, shows: { $0.playButton == play }) { $0.playButton = play.rawValue }
            }
        default: []
        }
    }

    /// Each starts from a plain big cover, so none keeps a bit of the last one.
    private static func cover(_ id: String, _ name: String, _ make: @escaping (inout ThemeSpec) -> Void) -> MakerOption {
        func whole(_ spec: inout ThemeSpec) {
            // A title set as a sticker lies where the cover comes back.
            // Only that one goes: the other stickers are still yours.
            if id != "none", spec.layers?.contains(where: { $0.kind == .title }) == true {
                spec.layers?.removeAll { $0.kind == .title }
                if spec.layers?.isEmpty == true { spec.layers = nil }
            }
            // A title that leaned with the cover stands straight with it.
            if spec.coverTurn != nil { spec.titleTurn = nil }
            spec.layout = PlayerLayout.classic.rawValue
            spec.noCover = false; spec.smallCover = false
            spec.coverScale = nil; spec.coverX = nil; spec.coverY = nil; spec.coverTurn = nil; spec.coverInk = nil
            make(&spec)
        }
        return MakerOption(id: "cover-\(id)", name: name, shows: { look in
            var spec = ThemeSpec(from: look, id: "", name: "")
            whole(&spec)
            spec.dropHidden()
            return spec.theme().map { EditorTool.cover.mark($0) == EditorTool.cover.mark(look) } ?? false
        }, make: whole)
    }
}

/// A part drawn large enough to tell from the others.
struct MakerPicture: View {
    let tool: EditorTool
    let look: Theme

    var body: some View {
        switch tool {
        case .cover where look.picture != nil:
            MoodPicture(look: look.with { $0.layers = [] }).frame(minWidth: 0, maxWidth: 78).frame(height: 104)
        case .title:
            Text("Song title").font(look.titleFace.uiFont(27).map { Font($0) } ?? .system(size: 27, weight: .bold, design: look.fontDesign))
                .fontDesign(nil).textCase(look.titleCaps ? .uppercase : nil).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.5)
                .foregroundStyle(look.text).padding(6)
        case .seek:
            SeekPreview(look: look, ink: look.text)
                .frame(width: look.seekBar == .arc ? 72 : 84, height: look.seekBar == .arc ? 72 : 40)
                .opacity(look.noSeek ? 0 : 1)
        case .buttons:
            HStack(spacing: 9) {
                Image(systemName: "backward.fill").font(.system(size: 11))
                Group {
                    if look.playButton == .white, look.scheme == .light {
                        Image(systemName: "play.fill").font(.system(size: 12)).foregroundStyle(look.background).frame(width: 28, height: 28).background(look.text, in: Circle())
                    } else {
                        PlayPicture(style: look.playButton, accent: look.switchOn, radius: look.coverRadius)
                    }
                }
                .scaleEffect(1.25).frame(width: 46)
                Image(systemName: "forward.fill").font(.system(size: 11))
            }
            .foregroundStyle(look.text)
        default: cover
        }
    }

    /// The same little sunset on each, so only the shape differs.
    private var art: some View {
        LinearGradient(colors: [Color(red: 0.25, green: 0.16, blue: 0.5), Color(red: 0.95, green: 0.42, blue: 0.42)], startPoint: .top, endPoint: .bottom)
            .overlay(GeometryReader { room in
                Circle().fill(Color(red: 1, green: 0.84, blue: 0.45)).frame(width: room.size.width * 0.44).position(x: room.size.width / 2, y: room.size.height * 0.6)
            })
            .saturation(look.coverInk == .natural ? 1 : 0)
    }

    private var lines: some View {
        VStack(spacing: 4) {
            Capsule().frame(width: 44, height: 5)
            Capsule().frame(width: 28, height: 4).opacity(0.5)
        }
    }

    @ViewBuilder private var cover: some View {
        if look.layout == .fullArt {
            art.overlay(alignment: .bottom) { lines.foregroundStyle(.white).padding(.bottom, 12) }
        } else {
            VStack(spacing: 9) {
                Group {
                    if look.layout == .disc {
                        DiscFace(style: look.discStyle) { art }.frame(width: 68, height: 68)
                    } else if look.noCover {
                        Color.clear
                    } else {
                        let side = 68 * min(look.coverOwn?.scale ?? (look.smallCover ? 0.5 : 1), 1.05)
                        art.frame(width: side, height: side)
                            .clipShape(RoundedRectangle(cornerRadius: min(look.coverRadius / 3, 10), style: .continuous))
                            .rotationEffect(.degrees(look.coverTurn))
                    }
                }
                .frame(width: 72, height: 68)
                lines.foregroundStyle(look.text)
            }
        }
    }
}

extension EditorTool {
    /// What there is to see of this part, to tell two looks apart by it.
    func mark(_ look: Theme) -> String {
        switch self {
        case .cover: "\(look.layout) \(look.layout == .disc ? look.discStyle.rawValue : "") \(look.noCover) \(look.smallCover) \(look.coverOwn.map { "\($0.scale) \($0.x) \($0.y)" } ?? "") \(Int(look.coverTurn.rounded())) \(look.coverInk)"
        case .title: look.titleFace.rawValue
        case .seek: "\(look.seekBar) \(look.noSeek) \(look.waveScroll) \(look.display)"
        case .buttons: look.playButton.rawValue
        default: ""
        }
    }

    /// The simple maker's steps, in order. With a photo, its shape stands where the cover would.
    static func easy(photo: Bool) -> [EditorTool] {
        [.start, .colours, .cover, .title, .layers, .seek, .buttons]
    }

    func question(photo: Bool) -> String {
        switch self {
        case .colours: "Which colours?"
        case .cover: photo ? "Which shape for your photo?" : "Which cover?"
        case .title: "Which letters?"
        case .layers: "Add some stickers?"
        case .seek: "Which timeline?"
        case .buttons: "Which buttons?"
        default: photo ? "Keep your photo?" : "Pick a look to start"
        }
    }

    func easyName(photo: Bool) -> String { switch self { case .start: "Look"; case .title: "Letters"; case .cover: photo ? "Shape" : title; default: title } }

    /// The part of a theme it tries others of.
    var part: MixKeep? { switch self { case .cover: .cover; case .title: .letters; case .seek: .timeline; case .buttons: .buttons; default: nil } }
}

extension ThemeSpec {
    /// The same theme as another of yours.
    func called(_ name: String, id: String) -> ThemeSpec {
        var new = self
        new.id = id; new.name = name; new.detail = nil
        return new
    }

    /// Whether every sticker shows behind Home, Library and albums too. The song's own name stays on Now Playing.
    var stickersEverywhere: Bool {
        get { let all = (layers ?? []).filter { !ThemeLayer.sung.contains($0.kind) }; return !all.isEmpty && all.allSatisfy { $0.pages == true } }
        set { layers = layers?.map { var one = $0; if !ThemeLayer.sung.contains(one.kind) { one.pages = newValue ? true : nil }; return one } }
    }

    /// Whether the cover is a square that can be made bigger or smaller.
    var sizesCover: Bool { picture == nil && noCover != true && (layout ?? PlayerLayout.classic.rawValue) == PlayerLayout.classic.rawValue }

    mutating func sizeCover(by times: Double) {
        let now = coverScale ?? (smallCover == true ? CoverPlace.small.scale : 1)
        let new = min(max(now * times, CoverPlace.scales.lowerBound), CoverPlace.scales.upperBound)
        if smallCover == true { coverX = CoverPlace.small.x; coverY = CoverPlace.small.y; smallCover = false }
        if abs(new - 1) < 0.03, coverTurn == nil { coverScale = nil; coverX = nil; coverY = nil }
        else { coverScale = new; coverX = coverX ?? 0.5; coverY = coverY ?? 0.5 }
    }

    private var titleLayer: Int? { layers?.firstIndex { $0.kind == .title } }
    var titleBend: LetterBend { titleLayer.flatMap { layers?[$0].bend }.flatMap { LetterBend(rawValue: $0) } ?? .straight }

    mutating func sizeTitle(up: Bool) {
        if let at = titleLayer { return layer(at) { $0.size = min(1.6, max(0.2, up ? $0.size * 1.12 : $0.size / 1.12)) } }
        let all = TitleSize.allCases, now = titleSize.flatMap { TitleSize(rawValue: $0) }.flatMap { all.firstIndex(of: $0) } ?? 0
        let new = all[min(max(now + (up ? 1 : -1), 0), all.count - 1)]
        titleSize = new.rawValue
        if new != .regular, titleTicker != true, titleLaps != true, display != true { titleWraps = true }
    }

    /// Without stickers. A title you bent stays; one that came with a set stood
    /// where the cover goes, and leaves with it.
    mutating func takeOffStickers() {
        let title = layers?.filter { $0.kind == .title } ?? []
        if title.isEmpty || LayerSet.all.contains(where: { [now = self] in $0.titled && $0.isOn(now) }) {
            if !title.isEmpty { noCover = false }
            layers = nil; noTitle = nil
        } else { layers = title }
    }

    var withoutStickers: ThemeSpec { var bare = self; bare.takeOffStickers(); return bare }

    /// Whether the title is big, straight letters standing off the page.
    var titleRaised: Bool { titleBend == .straight && titleLayer.flatMap { layers?[$0].stack } == true }

    /// With words of your own as a sticker: a new one on top, or the one at `at`
    /// changed. Nil with nothing written, or no room for one more.
    func saying(_ text: String, at: Int?) -> (ThemeSpec, Int)? {
        let said = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(ThemeLayer.longest))
        var new = self, place = layers?.count ?? 0
        guard !said.isEmpty else { return nil }
        if let at {
            guard let all = layers, all.indices.contains(at), all[at].kind == .words else { return nil }
            place = at
            new.layer(at) { $0.words = said }
        } else {
            guard place < ThemeLayer.most else { return nil }
            var one = ThemeLayer.fresh(.words)
            one.words = said
            new.layers = (layers ?? []) + [one.tidy()]
        }
        new.settle(from: self)
        return (new, place)
    }

    /// Where the cover goes under a bent title.
    static let underTitle = CoverPlace(scale: 0.5, x: 0.5, y: 1)

    /// The title bent, or `raised`: big 3D letters. A bent one is big and stands over the cover, which gets smaller;
    /// straight again, both are back as `start` had them.
    func bending(_ bend: LetterBend, raised: Bool = false, from start: ThemeSpec) -> ThemeSpec {
        var new = self
        if let at = titleLayer {
            if bend == .straight, !raised, start.titleLayer == nil {
                new.layers?.remove(at: at)
                if new.layers?.isEmpty == true { new.layers = nil }
                new.noTitle = start.noTitle
                MixKeep.cover.carry(from: start, to: &new)
                MixKeep.timeline.carry(from: start, to: &new)
                new.dropHidden()
                return new
            }
            // A bent title keeps the depth the theme came with, not the one tried here.
            let deep = bend == .straight ? nil : start.titleLayer.flatMap { start.layers?[$0].stack }
            new.layer(at) { $0.bend = bend == .straight ? nil : bend.rawValue; $0.stack = raised ? true : deep }
        } else if bend != .straight || raised, (layers?.count ?? 0) < ThemeLayer.most {
            var one = ThemeLayer.fresh(.title)
            one.bend = bend == .straight ? nil : bend.rawValue; one.stack = raised ? true : nil; one.face = titleFace
            // The cover makes room under it, and only a theme without one has none.
            // A full-screen cover needs none: the title lies over it. A record stays a record.
            let covered = noCover != true && layout != PlayerLayout.fullArt.rawValue
            one.tall = covered ? 0.36 : 0.6
            if covered { one.y = 0.205 }
            new.layers = (layers ?? []) + [one.tidy()]
            new.noTitle = true; new.smallCover = false
            if covered {
                new.reflection = false
                // The timeline round a disc would be too small for a finger.
                if new.layout == PlayerLayout.disc.rawValue, new.seekBar == SeekBarStyle.arc.rawValue { new.seekBar = SeekBarStyle.line.rawValue }
                new.coverScale = Self.underTitle.scale; new.coverX = Self.underTitle.x; new.coverY = Self.underTitle.y; new.coverTurn = nil
            }
        }
        new.settle(from: self)
        return new
    }

    /// This theme with one part of another look, and nothing else changed.
    func wearing(_ part: MixKeep, of donor: ThemeSpec) -> ThemeSpec {
        var new = self
        part.carry(from: donor, to: &new)
        if part == .colours { new.other = other }
        if part == .letters, let at = layers?.firstIndex(where: { $0.kind == .title }) { new.layer(at) { $0.face = donor.titleFace } }
        if new.seekBar == SeekBarStyle.arc.rawValue, new.layout != PlayerLayout.disc.rawValue { new.seekBar = seekBar }
        new.settle(from: self)
        return new
    }
}

extension NewMix {
    /// Looks whose one part differs from yours and from each other's.
    static func ideas(_ part: MixKeep, for spec: ThemeSpec, _ count: Int, photo: Palette?, day: Palette?, seed: inout Int) -> [ThemeSpec] {
        var found: [ThemeSpec] = [], seen = [spec]
        for _ in 0..<(count * 10) where found.count < count {
            seed += 1
            let donor = NewMix.of(spec, seed, keep: [], photo: photo, day: day), made = spec.wearing(part, of: donor)
            guard !seen.contains(made) else { continue }
            // Without a cover they all look the same.
            if part == .cover, made.noCover == true, seen.contains(where: { $0.noCover == true }) { continue }
            seen.append(made); found.append(donor)
        }
        return found
    }
}
