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

    /// The six in the bubble: the usual ones until you put your own in their place.
    static func key(talk: Bool) -> String { talk ? "speedSpotsTalk" : "speedSpots" }
    static func spots(talk: Bool, in store: UserDefaults = .standard) -> [Double] {
        let kept = (store.array(forKey: key(talk: talk)) as? [Double] ?? []).filter { $0 >= least && $0 <= most }
        return kept.count == usual(talk: talk).count ? kept.sorted() : usual(talk: talk)
    }
    /// 1× keeps its place: the way back.
    static func placing(_ speed: Double, over old: Double, in spots: [Double]) -> [Double] {
        guard !same(old, 1), !spots.contains(where: { same($0, speed) }), let at = spots.firstIndex(where: { same($0, old) }) else { return spots }
        var new = spots
        new[at] = speed
        return new.sorted()
    }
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
        if let colour { content.presentationBackground(colour) } else if #available(iOS 26.0, *) { content } else {
            // Before Liquid Glass iOS's own is nearly solid.
            content.presentationBackground(.ultraThinMaterial)
        }
    }
}

/// Reverb, Karaoke and the rest, six speeds, on a swipe a dial with all of
/// them, and your presets.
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
    @State private var spots: [Double] = []
    /// The speed waiting for the one it replaces.
    @State private var placing: Double?

    private var talk: Bool { model.uri.contains(":episode:") }
    private var look: SpeedLook { SpeedLook(theme) }
    private var ink: Color { look.ink }
    private var isNew: Bool { !spots.isEmpty && !spots.contains { SpeedChoice.same($0, model.speed) } }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Button { Haptics.tick(); model.setReverb(!model.reverb) } label: { top("Reverb", model.reverb ? "checkmark" : "wand.and.stars") }
                    .fontWeight(model.reverb ? .semibold : .regular)
                    .accessibilityAddTraits(model.reverb ? .isSelected : []).accessibilityIdentifier("speedReverb")
                line
                if Sing.possible {
                    // It ticks by itself.
                    Button { sing.turn(!sing.on) } label: { top("Karaoke", sing.on ? "checkmark" : "music.mic") }
                        .fontWeight(sing.on ? .semibold : .regular)
                        .accessibilityHint("Turns the singer down")
                        .accessibilityAddTraits(sing.on ? .isSelected : []).accessibilityIdentifier("speedKaraoke")
                    line
                }
                Button { more() } label: { top("More", "slider.horizontal.3") }
                .accessibilityHint("Your speeds, the equalizer, repeating a part").accessibilityIdentifier("speedMore")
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
                if placing == nil, !model.presets.isEmpty { presets } else {
                    Text(placing != nil ? "Tap the one to replace" : dial ? "Adjust playback speed" : "Swipe for more speeds")
                        .font(.footnote).foregroundStyle(ink.opacity(0.75)).contentTransition(.opacity)
                        // In the middle of the bubble, beside the plus.
                        .frame(maxWidth: .infinity).padding(.leading, placing == nil ? 56 : 0)
                }
                if placing == nil { plus }
            }
            .frame(height: 44)
        }
        .buttonStyle(CleanTapStyle(pressedOpacity: 0.6))
        .foregroundStyle(ink)
        .frame(width: 284)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .sensoryFeedback(.selection, trigger: model.speed)
        .onAppear { spots = SpeedChoice.spots(talk: talk) }
        .onChange(of: talk) { spots = SpeedChoice.spots(talk: talk); placing = nil }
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

    /// Yours, each one tap: its speed and its reverb.
    private var presets: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(model.presets) { preset in
                    let on = SpeedChoice.same(preset.speed, model.speed) && preset.reverb == model.reverb
                    Button {
                        Haptics.tick()
                        withAnimation(.spring(duration: 0.3, bounce: 0.3)) { model.apply(preset) }
                    } label: {
                        Text(preset.name).font(.caption.weight(.medium)).lineLimit(1).frame(maxWidth: 130)
                            .foregroundStyle(on ? look.onPicked : ink)
                            .padding(.horizontal, 11).frame(height: 28)
                            .background(on ? look.picked : ink.opacity(0.14), in: theme.playButton == .square || theme.oneShape || theme.coverRadius <= 4 ? AnyShape(theme.block(28)) : AnyShape(Capsule()))
                            .frame(height: 44).contentShape(Rectangle())
                    }
                    .fixedSize()
                    .accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("bubblePreset-\(preset.name)")
                }
            }
            .padding(.leading, 16).padding(.trailing, 10)
        }
        // Those further on go out softly under the plus.
        .mask { HStack(spacing: 0) { Color.black; LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 14) } }
    }

    /// Named by what it is, without typing: "1.25× + reverb".
    static func presetName(speed: Double, reverb: Bool) -> String { SpeedChoice.text(speed) + "×" + (reverb ? " + reverb" : "") }

    /// Keeps the sound as a preset, or its speed as one of the six.
    private var plus: some View {
        Menu {
            Button {
                withAnimation(.spring(duration: 0.3)) { model.saveCurrentAsPreset(named: Self.presetName(speed: model.speed, reverb: model.reverb)) }
            } label: { Label("Save as a preset", systemImage: "bookmark") }
                .accessibilityIdentifier("bubbleSave")
            if isNew {
                Button {
                    Haptics.tick()
                    withAnimation(.easeInOut(duration: 0.25)) { placing = model.speed; dial = false }
                } label: { Label("Put \(SpeedChoice.text(model.speed))× in the row", systemImage: "arrow.left.arrow.right") }
                    .accessibilityIdentifier("bubblePlace")
            }
        } label: {
            Image(systemName: "plus").font(.footnote.weight(.bold))
                .frame(width: 30, height: 30)
                .surface(theme.glass || theme.calmPlayer, ink.opacity(0.14), in: look.shape(30))
                .frame(width: 48, height: 44).contentShape(Rectangle())
        }
        .padding(.trailing, 8)
        .accessibilityLabel("Keep \(SpeedChoice.text(model.speed))× here").accessibilityIdentifier("speedKeep")
    }

    private func tap(_ speed: Double) {
        guard let new = placing else {
            withAnimation(.spring(duration: 0.3, bounce: 0.3)) { model.setSpeed(speed) }
            return
        }
        withAnimation(.spring(duration: 0.4, bounce: 0.3)) {
            spots = SpeedChoice.placing(new, over: speed, in: spots)
            placing = nil
        }
        UserDefaults.standard.set(spots, forKey: SpeedChoice.key(talk: talk))
        Haptics.thump()
    }

    private var chips: some View {
        HStack(spacing: 0) {
            ForEach(Array(spots.enumerated()), id: \.element) { at, speed in
                chip(speed, odd: at % 2 == 1)
            }
        }
        .padding(.horizontal, 12)
    }

    private func chip(_ speed: Double, odd: Bool) -> some View {
        let on: Bool = placing == nil && SpeedChoice.same(model.speed, speed)
        let name: String = SpeedChoice.text(speed)
        let side: CGFloat = on ? 40 : 32
        // 1× keeps its place.
        let stays: Bool = placing != nil && SpeedChoice.same(speed, 1)
        let colour: Color = on ? look.onPicked : look.metal ? MetalFace.ink : ink
        return Button { tap(speed) } label: {
            Text(on ? name + "×" : name).font(.system(size: name.count > 3 ? 12 : 13, weight: .medium, design: theme.fontDesign)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle(colour)
                .frame(width: side, height: side)
                .background { if look.metal, !on { MetalFace() } else { look.shape(side).fill(on ? look.picked : ink.opacity(0.14)) } }
                .overlay { if placing != nil, !stays { look.shape(side).stroke(look.picked, lineWidth: 1.5) } }
                .modifier(Wobble(on: placing != nil && !stays && !still, odd: odd))
                .frame(maxWidth: .infinity).frame(height: 48).contentShape(Rectangle())
        }
        .disabled(stays).opacity(stays ? 0.35 : 1)
        .accessibilityLabel(placing == nil ? name + "×" : "Replace \(name)×")
        .accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("speed-\(name)")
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
                    if !dial || placing != nil { withAnimation(.easeInOut(duration: 0.25)) { dial = true; placing = nil } }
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
