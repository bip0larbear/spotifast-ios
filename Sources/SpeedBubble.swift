import SwiftUI

/// The speed's number, wherever it stands: a tap opens a small bubble on it,
/// not a page. Everything else about the sound is behind its "More".
struct SpeedOpener<Face: View>: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @Binding var open: Bool
    /// The small player's is on the page under Now Playing.
    var id = "speedButton"
    /// The ruler and your presets stand right under it already: the bubble has neither again.
    var dials = false
    /// Said by VoiceOver in place of the speed.
    var label: String?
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
        .accessibilityLabel(label ?? "Speed \(SpeedChoice.text(model.speed))×").accessibilityIdentifier(id)
        .popover(isPresented: $open, arrowEdge: high ? .top : .bottom) {
            SpeedBubble(dials: dials) {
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

    /// The presets everyone starts with, to keep, delete or add to.
    static let usual: [Double] = [0.8, 0.9, 1, 1.25, 1.5, 2]
    static var starters: [SpeedPreset] { usual.map { SpeedPreset(name: name($0, reverb: false), speed: $0, reverb: false) } }

    /// The most in the bubble's row.
    static let room = 8

    /// The bubble's row: your presets and nothing else, each sound once.
    static func row(_ presets: [SpeedPreset]) -> [Spot] {
        var row: [Spot] = []
        for preset in presets where preset.speed >= least && preset.speed <= most {
            let spot = Spot(preset: preset)
            if !row.contains(where: { $0.sounds(like: spot) }) { row.append(spot) }
        }
        return row.prefix(room).sorted { ($0.speed, $0.reverb ? 1 : 0) < ($1.speed, $1.reverb ? 1 : 0) }
    }

    /// The one that plays: the same sound, or else the same speed.
    static func picked(_ row: [Spot], speed: Double, reverb: Bool) -> Spot? {
        row.first { same($0.speed, speed) && $0.reverb == reverb } ?? row.first { same($0.speed, speed) && !$0.reverb }
    }

    /// Once, when the row starts to hold presets: whoever has some keeps just
    /// those, and any number they put in the old row; anyone else gets the starters.
    static func moved(from store: UserDefaults, into presets: [SpeedPreset]) -> [SpeedPreset] {
        let old: [Double] = ["speedSpots", "speedSpotsTalk"].flatMap { store.array(forKey: $0) as? [Double] ?? [] }
        var all = presets.isEmpty ? starters : presets
        for speed in old where speed >= least && speed <= most {
            // Not one of those the app itself had put there.
            guard ![0.8, 0.9, 1, 1.1, 1.25, 1.5, 1.75, 2].contains(where: { same($0, speed) }), !all.contains(where: { same($0.speed, speed) && !$0.reverb }) else { continue }
            all.append(SpeedPreset(name: name(speed, reverb: false), speed: speed, reverb: false))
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
    let preset: SpeedPreset
    var speed: Double { preset.speed }
    var reverb: Bool { preset.reverb }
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
    private var clear: Bool { theme.glass || theme.calmPlayer && !theme.litRoom }
    func ground(tint: Color?) -> Color? {
        clear ? nil : (theme.scheme == .dark && (theme.tintsFromCover || theme.litRoom) ? tint : nil) ?? (theme.scheme == .dark ? theme.tile : theme.background)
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

/// Reverb, Karaoke and the rest; one row with your presets; on a swipe a dial
/// with every speed.
struct SpeedBubble: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var still
    @ObservedObject private var sing = Sing.shared
    var dials = false
    let more: () -> Void
    @State private var turning = false
    /// With no presets left the dial is all there is.
    private var dial: Bool { turning || row.isEmpty }
    /// The dial between two lines, under the finger.
    @State private var held: Double?
    @State private var from: Double?
    @GestureState private var touched = false
    /// The row is full of yours: the next one tapped makes place.
    @State private var placing = false

    private var look: SpeedLook { SpeedLook(theme) }
    private var ink: Color { look.ink }
    private var row: [Spot] { SpeedChoice.row(model.presets) }
    private var picked: Spot? { SpeedChoice.picked(row, speed: model.speed, reverb: model.reverb) }
    /// Yours, and it's the one that plays.
    private var playing: SpeedPreset? {
        model.presets.first { SpeedChoice.same($0.speed, model.speed) && $0.reverb == model.reverb }
    }
    /// The one just taken away: the plus brings it back as it was, name and all.
    @State private var gone: SpeedPreset?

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
            if dials, !placing { keepInWords } else {
            ZStack {
                chips.opacity(dial ? 0 : 1).allowsHitTesting(!dial).accessibilityHidden(dial)
                if dial { wheel.transition(.opacity) }
            }
            .frame(height: 62)
            .contentShape(Rectangle())
            .highPriorityGesture(turn)
            // iOS took the touch over: it settles on its line, and the next one starts from there.
            .onChange(of: touched) { _, on in if !on, from != nil || held != nil { from = nil; withAnimation(.snappy(duration: 0.2)) { held = nil } } }
            HStack(spacing: 0) {
                Text(words).font(.footnote).foregroundStyle(ink.opacity(0.75)).lineLimit(1).contentTransition(.opacity)
                    // In the middle of the bubble, beside the button.
                    .frame(maxWidth: .infinity).padding(.leading, placing ? 0 : 56)
                    .accessibilityIdentifier("speedWords")
                if !placing { keepOrDelete }
            }
            .frame(height: 44)
            }
        }
        .buttonStyle(CleanTapStyle(pressedOpacity: 0.6))
        .foregroundStyle(ink)
        .frame(width: 284)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .sensoryFeedback(.selection, trigger: model.speed)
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

    private var words: String { placing ? "Tap the one to replace" : dial ? "Adjust playback speed" : "Swipe for more speeds" }

    /// Plus puts this sound in the row; on one of yours it's a minus that takes it out.
    private var keepOrDelete: some View {
        let mine = playing
        return Button { keepOrDrop() } label: {
            Image(systemName: mine == nil ? "plus" : "minus").font(.footnote.weight(.bold)).contentTransition(.symbolEffect(.replace))
                .frame(width: 30, height: 30)
                .surface(theme.glass || theme.calmPlayer, ink.opacity(0.14), in: look.shape(30))
                .frame(width: 48, height: 44).contentShape(Rectangle())
        }
        .padding(.trailing, 8)
        .accessibilityLabel((mine == nil ? "Add " : "Delete ") + (mine?.name ?? SpeedChoice.name(model.speed, reverb: model.reverb)) + (mine == nil ? " to your presets" : " from your presets"))
        .accessibilityIdentifier(mine == nil ? "speedKeep" : "speedDelete")
    }

    private func keepOrDrop() {
        Haptics.thump()
        withAnimation(.spring(duration: 0.4, bounce: 0.3)) {
            turning = false
            if let mine = playing {
                gone = mine
                model.deleteCustomPreset(mine)
            } else if row.count >= SpeedChoice.room { placing = true } else { model.keepSound(back: gone) }
        }
    }

    /// The same in words, where there's room for them.
    private var keepInWords: some View {
        let mine = playing != nil, sound = SpeedChoice.name(model.speed, reverb: model.reverb)
        return Button { keepOrDrop() } label: {
            Label(mine ? "Remove \(sound) from presets" : "Add \(sound) to presets", systemImage: mine ? "minus.circle" : "plus.circle")
                .font(.footnote).lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity).frame(height: 48).contentShape(Rectangle())
        }
        .accessibilityIdentifier(mine ? "speedDelete" : "speedKeep")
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
            model.keepSound(over: spot.preset)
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
        let colour: Color = on ? look.onPicked : look.metal ? MetalFace.ink : ink
        // Its number, then the name you gave it, for VoiceOver.
        let sound: String = SpeedChoice.name(spot.speed, reverb: spot.reverb)
        let label: String = spot.preset.name == sound ? sound : "\(sound), \(spot.preset.name)"
        return Button { tap(spot) } label: {
            Text(on && !small ? name + "×" : name).font(.system(size: name.count > 3 ? 12 : 13, weight: .medium, design: theme.fontDesign)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle(colour)
                .frame(width: side, height: side)
                .background { if look.metal, !on { MetalFace() } else { look.shape(side).fill(on ? look.picked : ink.opacity(0.14)) } }
                .overlay { if placing { look.shape(side).stroke(look.picked, lineWidth: 1.5) } }
                // Its reverb, by the sign it has above.
                .overlay(alignment: .topTrailing) {
                    if spot.reverb { Image(systemName: "wand.and.stars").font(.system(size: 9, weight: .semibold)).foregroundStyle(ink).offset(x: 4, y: -5) }
                }
                .modifier(Wobble(on: placing && !still, odd: odd))
                .frame(maxWidth: .infinity).frame(height: 48).contentShape(Rectangle())
        }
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
            .updating($touched) { _, on, _ in on = true }
            .onChanged { touch in
                if from == nil {
                    from = model.speed
                    if !dial || placing { withAnimation(.easeInOut(duration: 0.25)) { turning = true; placing = false } }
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
