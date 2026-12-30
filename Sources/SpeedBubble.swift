import SwiftUI

/// The speed's number, wherever it stands: a tap opens a small bubble on it,
/// not a page. Everything else about the sound is behind its "More".
struct SpeedOpener<Face: View>: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @Binding var open: Bool
    /// The small player's is on the page under Now Playing.
    var id = "speedButton"
    /// Opens the whole page (`SpeedSheet`).
    let more: () -> Void
    @ViewBuilder let face: () -> Face
    /// How far down the screen the number stands: the bubble opens over it, and
    /// under it only where there is no room above. iOS squeezes it otherwise.
    @State private var high = false
    private var room: CGFloat { 215 }

    var body: some View {
        Button { Haptics.tick(); open = true } label: {
            // Lit while its bubble is open: it says the speed being picked.
            face().shadow(color: .white.opacity(open ? 0.55 : 0), radius: 8).animation(.easeInOut(duration: 0.2), value: open)
                .background(GeometryReader { geo in
                    Color.clear.onChange(of: geo.frame(in: .global).minY < room, initial: true) { _, now in high = now }
                })
        }
        .buttonStyle(CleanTapStyle(pressedOpacity: 1))
        .accessibilityLabel("Speed \(SpeedChoice.text(model.speed))×").accessibilityIdentifier(id)
        .popover(isPresented: $open, arrowEdge: high ? .top : .bottom) {
            SpeedBubble {
                open = false
                // iOS opens nothing new while this is still closing.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: more)
            }
            .environment(\.theme, theme)
            .lettered(theme)
            .presentationCompactAdaptation(.popover)
            .modifier(SpeedGround(colour: SpeedLook(theme).ground(tint: model.tint)))
            .preferredColorScheme(theme.scheme)
        }
    }
}

enum SpeedChoice {
    static let least = 0.25, most = 2.0, step = 0.05
    /// Between two lines of the dial.
    static let gap: CGFloat = 8

    /// A song sounds different at every step; talk is only sped up.
    static func usual(talk: Bool) -> [Double] { talk ? [0.8, 1, 1.25, 1.5, 1.75, 2] : [0.8, 0.9, 1, 1.1, 1.25, 1.5] }

    /// The most in the bubble's row.
    static let room = 8

    /// The bubble's one row: the presets you saved, first ones first, and as
    /// many usual speeds as fill it up to six. 1× is always there: the way back.
    static func row(_ presets: [SpeedPreset], talk: Bool) -> [Spot] {
        var row: [Spot] = []
        for preset in presets where preset.speed >= least && preset.speed <= most && !(talk && preset.reverb) {
            let spot = Spot(speed: preset.speed, reverb: preset.reverb, preset: preset)
            if !row.contains(where: { $0.sounds(like: spot) }) { row.append(spot) }
        }
        let one = Spot(speed: 1, reverb: false, preset: nil)
        if let at = row.firstIndex(where: { $0.sounds(like: one) }) { row.insert(row.remove(at: at), at: 0) } else { row.insert(one, at: 0) }
        row = Array(row.prefix(room))
        // Those used most stay longest.
        for speed in talk ? [1.5, 1.25, 2, 1.75, 0.8] : [1.25, 0.8, 1.1, 0.9, 1.5] where row.count < 6 {
            let spot = Spot(speed: speed, reverb: false, preset: nil)
            if !row.contains(where: { $0.sounds(like: spot) }) { row.append(spot) }
        }
        return row.sorted { ($0.speed, $0.reverb ? 1 : 0) < ($1.speed, $1.reverb ? 1 : 0) }
    }

    /// The one that plays: the same sound, or else the same speed.
    static func picked(_ row: [Spot], speed: Double, reverb: Bool) -> Spot? {
        row.first { same($0.speed, speed) && $0.reverb == reverb } ?? row.first { same($0.speed, speed) && !$0.reverb }
    }

    /// Speeds put in the row before it held presets, as presets.
    static func moved(from store: UserDefaults, into presets: [SpeedPreset]) -> [SpeedPreset] {
        var all = presets
        for (key, talk) in [("speedSpots", false), ("speedSpotsTalk", true)] {
            for speed in store.array(forKey: key) as? [Double] ?? [] where speed >= least && speed <= most {
                guard !usual(talk: talk).contains(where: { same($0, speed) }), !all.contains(where: { same($0.speed, speed) && !$0.reverb }) else { continue }
                all.append(SpeedPreset(name: name(speed, reverb: false), speed: speed, reverb: false))
            }
            store.removeObject(forKey: key)
        }
        return all
    }

    /// Named by what it is, without typing: "1.25× + reverb".
    static func name(_ speed: Double, reverb: Bool) -> String { text(speed) + "×" + (reverb ? " + reverb" : "") }
    static func same(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 0.001 }

    /// 1, 1.1, 1.25.
    static func text(_ speed: Double) -> String {
        String(format: "%.2f", speed).replacingOccurrences(of: #"\.?0+$"#, with: "", options: .regularExpression)
    }

    /// Where the dial stands after a drag: to the left is faster, as the lines go by.
    static func dragged(from speed: Double, by width: CGFloat) -> Double {
        min(most, max(least, speed - Double(width / gap) * step))
    }
    static func nearest(_ speed: Double) -> Double { min(most, max(least, (speed / step).rounded() * step)) }
}

/// One place in the bubble's row.
struct Spot: Identifiable, Equatable {
    let speed: Double, reverb: Bool
    /// Yours; none is one of the usual speeds.
    let preset: SpeedPreset?
    var id: String { SpeedChoice.text(speed) + (reverb ? "-reverb" : "") }
    func sounds(like other: Spot) -> Bool { SpeedChoice.same(speed, other.speed) && reverb == other.reverb }
}

/// The bubble in the theme's manner: its colours, the shape of its buttons, and
/// a dial drawn like its song position.
struct SpeedLook {
    enum Lines { case thin, blocks, beads, wave, arc }
    let theme: Theme
    init(_ theme: Theme) { self.theme = theme }

    /// Glass stays iOS's own, on which only the words are coloured.
    private var clear: Bool { theme.glass || theme.calmPlayer }
    func ground(tint: Color?) -> Color? {
        clear ? nil : (theme.scheme == .dark && theme.tintsFromCover ? tint : nil) ?? (theme.scheme == .dark ? theme.tile : theme.background)
    }
    var ink: Color { theme.scheme == .dark ? .white : theme.text }
    var metal: Bool { theme.playButton == .metal }
    var picked: Color { theme.calmPlayer ? .white.opacity(0.8) : theme.switchOn }
    var onPicked: Color { theme.calmPlayer ? .black.opacity(0.7) : theme.switchOn.ink(preferring: .black) }
    func shape(_ side: CGFloat) -> AnyShape {
        theme.playButton == .square || theme.oneShape || theme.coverRadius <= 4 ? AnyShape(theme.block(side)) : AnyShape(Circle())
    }
    var lines: Lines {
        if theme.layout == .disc { return .arc }
        switch theme.seekBar {
        case .mirror, .wave: return .wave
        case .blocks: return .blocks
        case .dots: return .beads
        default: return .thin
        }
    }
}

/// The colour of the whole bubble, its point too; none leaves iOS's glass.
private struct SpeedGround: ViewModifier {
    let colour: Color?
    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            // A background there fills only the inside: the point and the rim
            // stayed clear glass around it. The popover itself takes the colour.
            if let colour { content.background(PopoverColour(colour: UIColor(colour))) } else { content }
        } else if let colour { content.presentationBackground(colour) } else {
            // Before Liquid Glass iOS's own is nearly solid.
            content.presentationBackground(.ultraThinMaterial)
        }
    }
}

/// Colours the whole popover it stands in, its point and rim too.
private struct PopoverColour: UIViewRepresentable {
    let colour: UIColor

    final class Finder: UIView {
        var colour: UIColor? { didSet { paint() } }
        override func didMoveToWindow() { super.didMoveToWindow(); paint() }
        private func paint() {
            guard window != nil else { return }
            var next: UIResponder? = self
            while let now = next {
                if let page = now as? UIViewController, let popover = page.presentationController as? UIPopoverPresentationController {
                    if popover.backgroundColor != colour { popover.backgroundColor = colour }
                    return
                }
                next = now.next
            }
        }
    }

    func makeUIView(context: Context) -> Finder {
        let view = Finder()
        view.isUserInteractionEnabled = false
        view.colour = colour
        return view
    }
    func updateUIView(_ view: Finder, context: Context) { if view.colour != colour { view.colour = colour } }
}

/// Reverb, Karaoke and the rest; one row with the usual speeds and the presets
/// you saved; on a swipe a dial with every speed.
struct SpeedBubble: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var still
    @ObservedObject private var sing = Sing.shared
    let more: () -> Void
    @State private var dial = false
    /// The dial between two lines, under the finger.
    @State private var held: Double?
    @State private var from: Double?
    /// The row is full of yours: the next one tapped makes place.
    @State private var placing = false

    private var talk: Bool { model.uri.contains(":episode:") }
    private var look: SpeedLook { SpeedLook(theme) }
    private var ink: Color { look.ink }
    private var row: [Spot] { SpeedChoice.row(model.presets, talk: talk) }
    private var picked: Spot? { SpeedChoice.picked(row, speed: model.speed, reverb: model.reverb) }
    /// A podcast is kept without its echo: its row has none.
    private var echo: Bool { model.reverb && !talk }
    /// This sound isn't in the row yet, nor saved further down the list.
    private var isNew: Bool {
        !row.contains { SpeedChoice.same($0.speed, model.speed) && $0.reverb == echo }
            && !model.presets.contains { SpeedChoice.same($0.speed, model.speed) && $0.reverb == echo }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Button { Haptics.tick(); model.setReverb(!model.reverb) } label: { top("Reverb", model.reverb ? "checkmark" : "wand.and.stars") }
                    .fontWeight(model.reverb ? .semibold : .regular)
                    .accessibilityAddTraits(model.reverb ? .isSelected : []).accessibilityIdentifier("speedReverb")
                line
                // Another device's sound isn't here to change.
                if Sing.possible, !model.mirroring {
                    // It ticks by itself.
                    Button { sing.turn(!sing.on) } label: { top("Karaoke", sing.on ? "checkmark" : "music.mic") }
                        .fontWeight(sing.on ? .semibold : .regular)
                        .accessibilityHint("Turns the singer down")
                        .accessibilityAddTraits(sing.on ? .isSelected : []).accessibilityIdentifier("speedKaraoke")
                    line
                }
                Button { more() } label: { top("More", "slider.horizontal.3") }
                .accessibilityHint("The equalizer, repeating a part, your presets by name").accessibilityIdentifier("speedMore")
            }
            .font(Sing.possible ? .footnote : .subheadline)
            Rectangle().fill(ink.opacity(0.18)).frame(height: 0.5).padding(.horizontal, 24)
            ZStack {
                chips.opacity(dial ? 0 : 1).allowsHitTesting(!dial).accessibilityHidden(dial)
                if dial { wheel.transition(.opacity) }
            }
            .frame(height: 62)
            .contentShape(Rectangle())
            .highPriorityGesture(turn)
            HStack(spacing: 0) {
                Text(words).font(.footnote).foregroundStyle(ink.opacity(0.75)).lineLimit(1).contentTransition(.opacity)
                    // In the middle of the bubble, beside the plus.
                    .frame(maxWidth: .infinity).padding(.leading, plusThere ? 56 : 0).padding(.horizontal, plusThere ? 0 : 16)
                    .accessibilityIdentifier("speedWords")
                if plusThere { plus.transition(.opacity) }
            }
            .frame(height: 44)
        }
        .buttonStyle(CleanTapStyle(pressedOpacity: 0.6))
        .foregroundStyle(ink)
        .frame(width: 284)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .sensoryFeedback(.selection, trigger: model.speed)
        .animation(.easeInOut(duration: 0.2), value: plusThere)
        .onChange(of: talk) { placing = false }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("speedBubble")
    }

    private func top(_ name: String, _ symbol: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).contentTransition(.symbolEffect(.replace)).frame(width: 17)
            Text(name).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity).frame(height: 48).contentShape(Rectangle())
    }
    private var line: some View { Rectangle().fill(ink.opacity(0.18)).frame(width: 0.5, height: 22) }

    private var plusThere: Bool { isNew && !placing }
    /// The name you gave the one that plays, or what to do here.
    private var words: String {
        if placing { return "Tap the one to replace" }
        if dial { return "Adjust playback speed" }
        if let mine = picked?.preset, mine.reverb == model.reverb, mine.name != SpeedChoice.name(mine.speed, reverb: mine.reverb) { return mine.name }
        return "Swipe for more speeds"
    }

    /// Keeps this sound in the row.
    private var plus: some View {
        Button {
            let full = row.count >= SpeedChoice.room && row.allSatisfy { $0.preset != nil || SpeedChoice.same($0.speed, 1) }
            if full { Haptics.tick() } else { Haptics.thump() }
            withAnimation(.spring(duration: 0.4, bounce: 0.3)) {
                dial = false
                if full { placing = true } else { model.keepSound(reverb: echo) }
            }
        } label: {
            Image(systemName: "plus").font(.footnote.weight(.bold))
                .frame(width: 30, height: 30)
                .surface(theme.glass || theme.calmPlayer, ink.opacity(0.14), in: look.shape(30))
                .frame(width: 48, height: 44).contentShape(Rectangle())
        }
        .padding(.trailing, 8)
        .accessibilityLabel("Save \(SpeedChoice.name(model.speed, reverb: echo)) as a preset").accessibilityIdentifier("speedKeep")
    }

    private func tap(_ spot: Spot) {
        guard placing else {
            // Off a preset with reverb its reverb goes too; one you turned on yourself stays.
            let reverb = spot.reverb || (model.reverb && picked?.reverb != true)
            withAnimation(.spring(duration: 0.3, bounce: 0.3)) { model.setSpeed(spot.speed, reverb: reverb) }
            return
        }
        Haptics.thump()
        withAnimation(.spring(duration: 0.4, bounce: 0.3)) {
            model.keepSound(reverb: echo, over: spot.preset)
            placing = false
        }
    }

    private var chips: some View {
        let row = row, now = picked
        return HStack(spacing: 0) {
            ForEach(Array(row.enumerated()), id: \.element.id) { at, spot in
                chip(spot, on: !placing && spot.id == now?.id, odd: at % 2 == 1, small: row.count > 6)
            }
        }
        .padding(.horizontal, small(row) ? 6 : 12)
    }
    private func small(_ row: [Spot]) -> Bool { row.count > 6 }

    private func chip(_ spot: Spot, on: Bool, odd: Bool, small: Bool) -> some View {
        let name: String = SpeedChoice.text(spot.speed)
        let side: CGFloat = small ? (on ? 34 : 30) : (on ? 40 : 32)
        // 1× keeps its place.
        let stays: Bool = placing && spot.preset == nil
        let colour: Color = on ? look.onPicked : look.metal ? MetalFace.ink : ink
        let label: String = spot.preset?.name ?? SpeedChoice.name(spot.speed, reverb: false)
        return Button { tap(spot) } label: {
            Text(on && !small ? name + "×" : name).font(.system(size: name.count > 3 ? 12 : 13, weight: .medium, design: theme.fontDesign)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle(colour)
                .frame(width: side, height: side)
                .background { if look.metal, !on { MetalFace() } else { look.shape(side).fill(on ? look.picked : ink.opacity(0.14)) } }
                .overlay { if placing, !stays { look.shape(side).stroke(look.picked, lineWidth: 1.5) } }
                // Its reverb, by the sign it has above.
                .overlay(alignment: .topTrailing) {
                    if spot.reverb { Image(systemName: "wand.and.stars").font(.system(size: 9, weight: .semibold)).foregroundStyle(ink).offset(x: 4, y: -5) }
                }
                .modifier(Wobble(on: placing && !stays && !still, odd: odd))
                .frame(maxWidth: .infinity).frame(height: 48).contentShape(Rectangle())
        }
        .disabled(stays).opacity(stays ? 0.35 : 1)
        .accessibilityLabel(placing ? "Replace \(label)" : label)
        .accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("speed-\(spot.id)")
    }

    private var wheel: some View {
        HStack(spacing: 4) {
            end("tortoise.fill", -SpeedChoice.step, "Slower")
            DialLines(speed: held ?? model.speed, lines: look.lines, ink: ink, picked: theme.calmPlayer ? .white : theme.switchOn)
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.3), .init(color: .black, location: 0.7), .init(color: .clear, location: 1)],
                                     startPoint: .leading, endPoint: .trailing))
                .frame(height: look.lines == .wave ? 40 : 30)
                .accessibilityElement()
                .accessibilityLabel("Playback speed").accessibilityValue(SpeedChoice.text(model.speed) + "×")
                .accessibilityAdjustableAction { way in step(way == .increment ? SpeedChoice.step : -SpeedChoice.step) }
                .accessibilityIdentifier("speedDial")
            end("hare.fill", SpeedChoice.step, "Faster")
        }
        .padding(.horizontal, 10)
    }

    /// One line on at a tap.
    private func end(_ symbol: String, _ by: Double, _ name: String) -> some View {
        Button { step(by) } label: { Image(systemName: symbol).font(.footnote).frame(width: 44, height: 48).contentShape(Rectangle()) }
            .accessibilityLabel(name)
    }

    private func step(_ by: Double) { withAnimation(.snappy(duration: 0.2)) { model.setSpeed(SpeedChoice.nearest(model.speed + by)) } }

    private var turn: some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { touch in
                if from == nil {
                    from = model.speed
                    if !dial || placing { withAnimation(.easeInOut(duration: 0.25)) { dial = true; placing = false } }
                }
                let at = SpeedChoice.dragged(from: from ?? model.speed, by: touch.translation.width)
                held = at
                let line = SpeedChoice.nearest(at)
                if !SpeedChoice.same(line, model.speed) { model.setSpeed(line) }
            }
            .onEnded { _ in
                from = nil
                // Settles on the line.
                withAnimation(.snappy(duration: 0.2)) { held = nil }
            }
    }
}

/// Waiting to be replaced, as icons on the Home Screen are to be moved.
private struct Wobble: ViewModifier {
    let on: Bool, odd: Bool
    @State private var side = false
    func body(content: Content) -> some View {
        content.rotationEffect(.degrees(on ? (side == odd ? 2.5 : -2.5) : 0))
            .animation(on ? .easeInOut(duration: 0.13).repeatForever(autoreverses: true) : .easeOut(duration: 0.15), value: side)
            .onChange(of: on) { _, now in side = now }
    }
}

/// The lines going by, the one picked bright in the middle.
private struct DialLines: View, Animatable {
    var speed: Double
    let lines: SpeedLook.Lines
    let ink: Color, picked: Color
    var animatableData: Double { get { speed } set { speed = newValue } }

    /// As high as a song's waveform might be there, the same each time.
    static func wave(_ line: Int) -> CGFloat {
        let at = Double(line)
        let quick: Double = sin(at * 1.7) * 0.6, slow: Double = sin(at * 0.63) * 0.4
        return CGFloat(0.35 + 0.65 * abs(quick + slow))
    }

    var body: some View {
        Canvas { context, size in
            let middle = size.width / 2, now = CGFloat(speed / SpeedChoice.step)
            let centre = Int((SpeedChoice.nearest(speed) / SpeedChoice.step).rounded())
            let first = Int((SpeedChoice.least / SpeedChoice.step).rounded()), last = Int((SpeedChoice.most / SpeedChoice.step).rounded())
            for line in first...last {
                let x = middle + (CGFloat(line) - now) * SpeedChoice.gap
                guard x > -4, x < size.width + 4 else { continue }
                let on = line == centre
                var wide: CGFloat = on ? 2 : 1.2, high = size.height * (on ? 1 : 0.72), y: CGFloat = 0, round: CGFloat = 1
                var colour = on ? picked : ink.opacity(0.45)
                switch lines {
                case .thin: break
                case .blocks: wide = on ? 6 : 4; round = 0
                case .beads: wide = on ? 7 : 4; high = wide; round = wide / 2
                case .wave:
                    // As on its position bar: what lies behind is filled.
                    wide = 4; round = 1; high = size.height * (on ? 1 : Self.wave(line))
                    if line < centre { colour = picked.opacity(0.75) }
                case .arc:
                    high = size.height * (on ? 0.8 : 0.55)
                    let off: CGFloat = (x - middle) / max(1, middle)
                    let deep: CGFloat = size.height * 0.4
                    y = off * off * deep - deep / 4
                }
                context.fill(Path(roundedRect: CGRect(x: x - wide / 2, y: (size.height - high) / 2 + y, width: wide, height: high), cornerRadius: round), with: .color(colour))
            }
        }
    }
}
