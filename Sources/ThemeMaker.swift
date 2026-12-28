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
    let photo: (dark: Palette, bright: Palette)?
    let canUndo: Bool
    /// Dressed for the song that plays, as the phone shows it.
    let dress: (ThemeSpec) -> Theme?
    let apply: (ThemeSpec) -> Void
    let undo: () -> Void
    let pickPhoto: () -> Void
    let allTools: () -> Void
    let tryIt: () -> Void
    let save: () -> Void
    let close: () -> Void
    @ViewBuilder let phone: () -> Phone

    @State private var naming = false
    /// Each step's part as it was, so the way back is the first picture.
    @State private var before: [EditorTool: ThemeSpec] = [:]
    @State private var ideas: [EditorTool: [ThemeSpec]] = [:]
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
        .onAppear { if !steps.contains(tool) { tool = tool == .cover ? .start : .colours }; arrive() }
        .onChange(of: tool) { _, now in
            naming = false
            // A part touched in the phone that has no step of its own.
            if !steps.contains(now) { tool = now == .cover ? .start : .colours } else { arrive() }
        }
    }

    private var question: String { tool.question(photo: spec.picture != nil) }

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
                stepButton(step.icon, step.easyName, on: !naming && step == tool, past: naming || i < at, id: "step-\(step.rawValue)") { go(step) }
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
            VStack(spacing: 14) {
                Text("That's your theme. Type its name at the top, or keep this one.").font(.subheadline).foregroundStyle(theme.dim).multilineTextAlignment(.center)
                big("Try it in the app first", "play.fill", theme.tile, theme.text, id: "testTheme", tryIt).frame(maxWidth: 280)
                Text("You can change it any time from Themes.").font(.caption).foregroundStyle(theme.dim)
            }
            .padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView(.vertical, showsIndicators: false) {
                WrapRow(least: 100, gap: 10, line: 12) { choices }.padding(.horizontal, 16).padding(.vertical, 12)
            }
            .id(tool)
        }
    }

    @ViewBuilder private var choices: some View {
        switch tool {
        case .start:
            Button(action: pickPhoto) {
                tile(spec.picture == nil ? "Your photo" : "Another photo", chosen: false) {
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
            ForEach(Theme.everything.filter { ThemeSpec.kept($0.id) != spec.id }) { item in whole(ThemeSpec(from: item, id: spec.id, name: spec.name), item.name, id: item.id) }
        case .colours:
            ForEach((photo.map { [$0.dark, $0.bright] } ?? []) + Palette.all) { colours($0) }
        case .layers:
            choice("None", id: "extra-none", bare) { ThemePreview(look: $0) }
            ForEach(LayerSet.all) { set in choice(set.name, id: "extra-\(set.id)", wearing(set)) { ThemePreview(look: $0) } }
        default:
            if let part = tool.part {
                if let old = before[tool] { idea(part, old, "As it was", id: "idea-old") }
                ForEach(Array((ideas[tool] ?? []).enumerated()), id: \.offset) { i, donor in idea(part, donor, nil, id: "idea-\(i)") }
            }
        }
    }

    private func tile<Picture: View>(_ label: String?, chosen: Bool, @ViewBuilder _ picture: () -> Picture) -> some View {
        VStack(spacing: 5) {
            picture()
                .frame(minWidth: 0, maxWidth: .infinity).frame(height: 104).contentShape(Rectangle())
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(chosen ? theme.text : theme.dim.opacity(0.25), lineWidth: chosen ? 4 : 1))
            if let label { Text(label).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75).foregroundStyle(theme.text) }
        }
    }

    /// A theme's own picture, big enough to tell what it is.
    private func choice<Picture: View>(_ label: String, id: String, _ new: ThemeSpec, @ViewBuilder _ picture: @escaping (Theme) -> Picture) -> some View {
        let chosen = new == spec, worn = dress(new) ?? look
        return Button { apply(new) } label: {
            tile(label, chosen: chosen) {
                Boxed { picture(worn).frame(width: 144, height: 220).scaleEffect(0.72).frame(height: 104, alignment: .center) }.background(worn.background)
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
        new.settle(from: spec)
        let chosen = new == spec
        func paint(_ hex: String) -> Color { ThemeSpec.color(hex) ?? .gray }
        return Button { apply(new) } label: {
            tile(palette.name, chosen: chosen) {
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
        .accessibilityLabel(palette.name).accessibilityAddTraits(chosen ? .isSelected : []).accessibilityIdentifier("palette-\(palette.id)")
    }

    /// The part alone, close up, on your own theme.
    private func idea(_ part: MixKeep, _ donor: ThemeSpec, _ label: String?, id: String) -> some View {
        let new = spec.wearing(part, of: donor), chosen = new == spec, worn = dress(new) ?? look
        return Button { apply(new) } label: {
            tile(nil, chosen: chosen) {
                Boxed {
                    switch part {
                    case .letters:
                        Text("Song title").font(worn.titleFace.uiFont(27).map { Font($0) } ?? .system(size: 27, weight: .bold, design: worn.fontDesign))
                            .fontDesign(nil).textCase(worn.titleCaps ? .uppercase : nil).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.5)
                            .foregroundStyle(worn.text).padding(6)
                    case .cover: ThemePreview(look: worn).frame(width: 144, height: 220).scaleEffect(0.72).frame(height: 104, alignment: .center).offset(y: 14)
                    // Down to where the timeline and the buttons are.
                    default: ThemePreview(look: worn).frame(width: 144, height: 220).scaleEffect(0.8).frame(height: 104, alignment: .center).offset(y: -38)
                    }
                }
                .background(worn.background)
            }
        }
        .accessibilityLabel(label ?? "\(part.name), another one").accessibilityAddTraits(chosen ? .isSelected : []).accessibilityIdentifier(id)
    }

    private var bare: ThemeSpec {
        var new = spec
        new.layers = nil; new.noTitle = nil
        new.settle(from: spec)
        return new
    }

    private func wearing(_ set: LayerSet) -> ThemeSpec {
        var new = spec
        new.layers = set.layers
        set.dress(&new)
        new.settle(from: spec)
        return new
    }

    // MARK: Going on

    private func go(_ step: EditorTool) {
        naming = false
        withAnimation(.easeOut(duration: 0.2)) { tool = step }
    }

    private func arrive() {
        guard tool.part != nil else { return }
        if before[tool] == nil { before[tool] = spec }
        if ideas[tool] == nil { find() }
    }

    private func find() {
        guard let part = tool.part else { return }
        ideas[tool] = NewMix.ideas(part, for: spec, 8, photo: photo?.dark, day: photo?.bright, seed: &made)
    }

    /// This step's part by chance; on the first step, a whole look.
    private func surprise() {
        switch tool {
        case .start:
            made += 1
            before = [:]; ideas = [:]
            apply(NewMix.of(spec, made, keep: [], photo: photo?.dark, day: photo?.bright))
        case .colours:
            guard let palette = Palette.all.filter({ $0.background != spec.background }).randomElement() else { return }
            var new = spec
            palette.paint(&new)
            new.lightPlayer = !palette.dark
            apply(new)
        case .layers:
            if let set = LayerSet.all.filter({ $0.layers != spec.layers }).randomElement() { apply(wearing(set)) }
        default:
            guard let part = tool.part else { return }
            find()
            if let first = ideas[tool]?.first { apply(spec.wearing(part, of: first)) }
        }
    }
}

extension EditorTool {
    /// The simple maker's steps, in order. A photo stands where the cover would.
    static func easy(photo: Bool) -> [EditorTool] {
        photo ? [.start, .colours, .title, .layers, .seek, .buttons] : [.start, .colours, .cover, .title, .layers, .seek, .buttons]
    }

    func question(photo: Bool) -> String {
        switch self {
        case .colours: "Which colours?"
        case .cover: "Which cover?"
        case .title: "Which letters?"
        case .layers: "Add something fun?"
        case .seek: "Which timeline?"
        case .buttons: "Which buttons?"
        default: photo ? "Keep your photo?" : "Pick a look to start"
        }
    }

    var easyName: String { switch self { case .start: "Look"; case .title: "Letters"; case .layers: "Extras"; default: title } }

    /// The part of a theme it tries others of.
    var part: MixKeep? { switch self { case .cover: .cover; case .title: .letters; case .seek: .timeline; case .buttons: .buttons; default: nil } }
}

extension ThemeSpec {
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
