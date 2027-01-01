import SwiftUI

/// How Now Playing is set out on a phone on its side. Each is built round a
/// thing, not a colour: a deck, a ticket, a page of a notebook.
enum SideLook: String, CaseIterable, Identifiable {
    /// The cover on the left, one column on the right.
    case split
    case poster, disc, deck, blocks, marquee, shelf, ticket, notebook, print, board, blueprint

    var id: String { rawValue }

    /// Those of the app's own themes. The ones good enough for everybody
    /// (`passed`) are simply there; the others are for who turns them on
    /// (Settings > Themes).
    static let own: [String: SideLook] = ["ember-night": .poster, "ember-day": .poster, "studio-night": .deck, "studio-day": .deck,
                                          "photocopy": .blocks, "redblack": .marquee, "disc": .disc, "spotifast": .shelf]
    static let key = "sideLooks"
    static let passed: Set<String> = ["ember-night", "studio-night", "studio-day", "photocopy", "redblack", "disc"]

    static func of(_ theme: Theme, own on: Bool) -> SideLook {
        theme.sideLook != .split ? theme.sideLook : on || passed.contains(theme.id) ? own[theme.id] ?? .split : .split
    }

    /// No place on it for a video, which stands in the cover's place.
    var needsCover: Bool { self == .poster || self == .shelf }
    /// The times stand at the ends of the bar, not under it.
    var timesBeside: Bool { self == .shelf || self == .board }
    /// Its song position is drawn its own way (`SideTrack`).
    var drawsTrack: Bool {
        switch self {
        case .poster, .deck, .blocks, .ticket, .notebook, .print, .board, .blueprint: true
        case .split, .disc, .marquee, .shelf: false
        }
    }
    /// What lies behind the song on an upright phone too.
    var hasPaper: Bool { self == .notebook || self == .print || self == .blueprint }

    /// Where everything stands, on a page 874 by 402 whose middle 750 are free
    /// of the camera; `SideGrid` fits it to the phone.
    var spots: SideSpots {
        switch self {
        case .split: SideSpots()
        case .poster:
            SideSpots(names: CGRect(x: 62, y: 34, width: 610, height: 78), size: 27, like: CGPoint(x: 744, y: 60), more: CGPoint(x: 792, y: 60),
                      seek: CGRect(x: 0, y: 176, width: 874, height: 128), high: 128, buttons: 351, back: 330, play: 437, next: 544,
                      row: 351, words: 84, route: 692, list: 790, speed: CGPoint(x: 196, y: 351))
        case .disc:
            SideSpots(names: CGRect(x: 482, y: 52, width: 230, height: 104), size: 31, lines: 2, like: CGPoint(x: 748, y: 80), more: CGPoint(x: 794, y: 80),
                      seek: CGRect(x: 482, y: 168, width: 330, height: 40), buttons: 262, back: 540, play: 647, next: 754,
                      volume: CGRect(x: 482, y: 302, width: 330, height: 30), row: 352, words: 496, route: 647, list: 798,
                      air: CGRect(x: 482, y: 112, width: 330, height: 60))
        case .deck:
            SideSpots(cover: CGRect(x: 68, y: 50, width: 164, height: 164), names: CGRect(x: 254, y: 46, width: 450, height: 66), size: 25,
                      like: CGPoint(x: 740, y: 74), more: CGPoint(x: 788, y: 74), seek: CGRect(x: 254, y: 122, width: 552, height: 90), high: 56,
                      buttons: 290, back: 231, play: 437, next: 643, volume: CGRect(x: 62, y: 345, width: 500, height: 30), row: 290, words: 107, route: 650, list: 767, routeY: 358)
        case .blocks:
            SideSpots(cover: CGRect(x: 500, y: 0, width: 374, height: 402), names: CGRect(x: 62, y: 30, width: 304, height: 100), size: 31, lines: 2,
                      like: CGPoint(x: 404, y: 54), more: CGPoint(x: 450, y: 54), seek: CGRect(x: 62, y: 140, width: 404, height: 112), high: 80,
                      buttons: 290, back: 126, play: 264, next: 402, row: 350, words: 76, route: 264, list: 452)
        case .marquee:
            SideSpots(cover: CGRect(x: 82, y: 84, width: 220, height: 220), names: CGRect(x: 346, y: 52, width: 364, height: 78), size: 24, lines: 2,
                      like: CGPoint(x: 736, y: 84), more: CGPoint(x: 780, y: 84), seek: CGRect(x: 346, y: 128, width: 440, height: 60),
                      buttons: 228, back: 446, play: 566, next: 686, volume: CGRect(x: 346, y: 272, width: 440, height: 30), row: 325, words: 366, route: 566, list: 766)
        case .shelf:
            SideSpots(cover: CGRect(x: 0, y: 26, width: 874, height: 198), names: CGRect(x: 187, y: 231, width: 500, height: 52), size: 23, middle: true,
                      like: CGPoint(x: 84, y: 256), more: CGPoint(x: 790, y: 256), seek: CGRect(x: 62, y: 281, width: 750, height: 40),
                      buttons: 356, back: 335, play: 437, next: 539, row: 356, words: 84, route: 665, list: 790, speed: CGPoint(x: 209, y: 356))
        case .ticket:
            SideSpots(cover: CGRect(x: 78, y: 58, width: 148, height: 148), names: CGRect(x: 248, y: 54, width: 352, height: 82), size: 33,
                      like: CGPoint(x: 686, y: 82), more: CGPoint(x: 768, y: 82), seek: CGRect(x: 78, y: 214, width: 522, height: 86), high: 54,
                      buttons: 292, back: 686, play: 727, next: 768, playY: 188, volume: CGRect(x: 248, y: 168, width: 352, height: 30), row: 324, words: 100, route: 339, list: 580,
                      air: CGRect(x: 248, y: 122, width: 352, height: 34))
        case .notebook:
            SideSpots(cover: CGRect(x: 84, y: 66, width: 196, height: 196), names: CGRect(x: 352, y: 38, width: 366, height: 80), size: 32,
                      like: CGPoint(x: 744, y: 66), more: CGPoint(x: 790, y: 66), seek: CGRect(x: 352, y: 134, width: 452, height: 62), high: 40,
                      buttons: 242, back: 458, play: 578, next: 698, volume: CGRect(x: 352, y: 294, width: 452, height: 30), row: 346, words: 368, route: 578, list: 788)
        case .print:
            SideSpots(cover: CGRect(x: 72, y: 60, width: 282, height: 282), names: CGRect(x: 402, y: 40, width: 316, height: 112), size: 37, lines: 2,
                      like: CGPoint(x: 744, y: 70), more: CGPoint(x: 790, y: 70), seek: CGRect(x: 402, y: 160, width: 410, height: 58), high: 36,
                      buttons: 254, back: 492, play: 607, next: 722, volume: CGRect(x: 402, y: 302, width: 410, height: 30), row: 350, words: 418, route: 607, list: 796)
        case .board:
            SideSpots(cover: CGRect(x: 62, y: 42, width: 150, height: 150), names: CGRect(x: 236, y: 42, width: 576, height: 166), size: 36,
                      like: CGPoint(x: 164, y: 338), more: CGPoint(x: 244, y: 338), seek: CGRect(x: 62, y: 222, width: 750, height: 52), high: 40,
                      buttons: 338, back: 335, play: 437, next: 539, row: 338, words: 84, route: 712, list: 790, speed: CGPoint(x: 630, y: 338))
        case .blueprint:
            SideSpots(cover: CGRect(x: 100, y: 82, width: 232, height: 232), names: CGRect(x: 404, y: 44, width: 312, height: 80), size: 32,
                      like: CGPoint(x: 744, y: 68), more: CGPoint(x: 790, y: 68), seek: CGRect(x: 404, y: 138, width: 408, height: 62), high: 40,
                      buttons: 250, back: 488, play: 608, next: 728, volume: CGRect(x: 404, y: 302, width: 408, height: 30), row: 350, words: 420, route: 608, list: 796)
        }
    }
}

struct SideSpots: Equatable {
    var cover: CGRect?
    var names = CGRect.zero
    /// The title's letters, in points, and its lines.
    var size: CGFloat = 20
    var lines = 1
    var middle = false
    var like = CGPoint.zero, more = CGPoint.zero
    var seek = CGRect.zero
    /// The drawn part of the bar; the times are under it.
    var high: CGFloat = 44
    var buttons: CGFloat = 0, back: CGFloat = 0, play: CGFloat = 0, next: CGFloat = 0
    /// Where Play isn't in one row with the others.
    var playY: CGFloat?
    var volume: CGRect?
    var row: CGFloat = 0, words: CGFloat = 0, route: CGFloat = 0, list: CGFloat = 0
    var routeY: CGFloat?
    /// nil: between the times.
    var speed: CGPoint?
    /// Room left under a short title, for the line being sung.
    var air: CGRect?

    /// That room under a title over this many lines.
    func air(under rows: Int) -> CGRect? {
        guard let air else { return nil }
        let lower = CGFloat(max(0, rows - 1)) * size * 1.1
        return CGRect(x: air.minX, y: air.minY + lower, width: air.width, height: max(26, air.height - lower))
    }
}

/// The page's places on this phone.
struct SideGrid: Equatable {
    let at: SidePlaces
    /// Air at the ends: a phone with square corners has none of its own.
    var pad: CGFloat { at.insets.leading > 20 ? 2 : 16 }
    var across: CGFloat { (at.size.width - pad * 2) / 750 }
    var down: CGFloat { at.full / 402 }
    var scale: CGFloat { min(across, down) }
    func x(_ v: CGFloat) -> CGFloat { pad + (v - 62) * across }
    func y(_ v: CGFloat) -> CGFloat { v * down - at.insets.top }
    func rect(_ r: CGRect) -> CGRect { CGRect(x: x(r.minX), y: y(r.minY), width: r.width * across, height: r.height * down) }
    /// As wide as high, whatever the phone's shape.
    func square(_ r: CGRect) -> CGRect {
        let side = min(r.width, r.height) * scale
        return CGRect(x: x(r.midX) - side / 2, y: y(r.midY) - side / 2, width: side, height: side)
    }
    /// From edge to edge of the glass.
    var all: CGRect { CGRect(x: -at.insets.leading, y: -at.insets.top, width: at.size.width + at.insets.leading + at.insets.trailing, height: at.full) }
}

extension View {
    func stands(in r: CGRect, _ way: Alignment = .center) -> some View {
        frame(width: max(1, r.width), height: max(1, r.height), alignment: way).position(x: r.midX, y: r.midY)
    }
}

/// The line being sung, where a page on its side would be empty; without timed
/// words, the song that comes next. A tap opens the lyrics or the queue.
struct SideWords: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var clock: PlaybackClock
    let ink: Color
    let room: CGFloat
    let words: () -> Void, queue: () -> Void
    /// Upright it stands in the middle, under the play button.
    var centred = false
    @ObservedObject private var lyrics = LyricsStore.shared
    /// The words take their time: tell what comes next meanwhile.
    @State private var late = false

    /// The line now; before the first one and in a break, the one coming, quieter.
    static func line(_ lines: [LyricLine], current: Int?) -> (text: String, now: Bool)? {
        func plain(_ line: LyricLine) -> String { line.text.trimmingCharacters(in: .whitespaces) }
        let at = lines.firstIndex { $0.id == current }
        if let at, !plain(lines[at]).isEmpty { return (plain(lines[at]), true) }
        return lines[(at.map { $0 + 1 } ?? 0)...].first { !plain($0).isEmpty }.map { (plain($0), false) }
    }

    var body: some View {
        let sung = lyrics.synced ? Self.line(lyrics.lines, current: lyrics.current(at: clock.ms)) : nil
        // Never quite empty: with nothing in it, it wouldn't look the next song's words up.
        ZStack(alignment: centred ? .center : .topLeading) {
            Color.clear.accessibilityHidden(true)
            if let sung {
                Button(action: words) {
                    Text(sung.text).font(centred ? .headline : .title3.weight(.bold)).lineLimit(centred || room > 48 ? 2 : 1).minimumScaleFactor(0.75)
                        .multilineTextAlignment(centred ? .center : .leading).opacity(sung.now ? 1 : centred ? 0.65 : 0.45)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: centred ? .center : .topLeading).contentShape(Rectangle())
                }
                .id(sung.text)
                .accessibilityHint("Opens the lyrics").accessibilityIdentifier("sideWords")
            } else if late || !lyrics.loading, let next = model.upNext {
                Button(action: queue) {
                    HStack(spacing: 6) {
                        Text("Next").fontWeight(.semibold).opacity(0.6)
                        Text(next.name).fontWeight(.semibold).lineLimit(1).opacity(0.85)
                    }
                    .font(.subheadline)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: centred ? .center : .topLeading).contentShape(Rectangle())
                }
                .id(next.uri)
                .accessibilityHint("Opens the queue").accessibilityIdentifier("sideWords")
            }
        }
        .foregroundStyle(ink)
        .transition(.opacity)
        .animation(.easeOut(duration: 0.25), value: sung?.text)
        .task(id: model.uri) { await lyrics.load(model: model) }
        .task(id: model.uri) {
            late = false
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { late = true }
        }
    }
}

// MARK: - What the page is made of

/// Behind the song: the deck's panel, the ticket, the notebook's lines.
struct SideGround: View {
    let look: SideLook
    let theme: Theme
    let grid: SideGrid
    let cover: String?
    var playing = false
    /// The words or the queue are open: only what suits a list stays.
    var open = false

    var body: some View {
        let all = grid.all
        ZStack {
            Color.clear
            switch look {
            case .split, .disc, .blocks, .board: EmptyView()
            case .shelf:
                if !open {
                    // The floor the covers stand on.
                    LinearGradient(colors: [.white.opacity(0.09), .clear], startPoint: .top, endPoint: .bottom)
                        .frame(width: all.width, height: 70 * grid.down).position(x: all.midX, y: grid.y(259))
                }
            case .poster:
                // Behind a list only its colours: the cover itself stands beside it.
                FullArtBackground(url: cover, floor: .black, fills: true).stands(in: all).blur(radius: open ? 36 : 0, opaque: true)
                // The white bars show on any cover; a list needs it darker still.
                if open { Color.black.opacity(0.66).stands(in: all) } else {
                    LinearGradient(stops: [.init(color: .clear, location: 0.2), .init(color: .black.opacity(0.5), location: 0.46), .init(color: .black.opacity(0.55), location: 1)], startPoint: .top, endPoint: .bottom).stands(in: all)
                }
            case .deck: deck(all)
            case .marquee: marquee(all)
            case .ticket: ticket(all)
            case .notebook, .print, .blueprint: SidePaper(look: look, theme: theme, margin: grid.x(look == .print ? 206 : 326) - all.minX, reach: 186 * grid.across).stands(in: all)
            }
            if look == .blueprint, !open, let place = look.spots.cover { Measures(of: grid.square(place)).stroke(theme.text.opacity(0.75), lineWidth: 1.2) }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }

    private func deck(_ all: CGRect) -> some View {
        let panel = grid.rect(CGRect(x: 52, y: 34, width: 770, height: 196))
        return ZStack {
            BrushedMetal(light: theme.scheme == .light).stands(in: all)
            // A list has the display to itself, beside the cover (`splitPage`).
            if !open { DeckDisplay().stands(in: panel) }
        }
    }

    private func marquee(_ all: CGRect) -> some View {
        ZStack {
            RadialGradient(colors: [theme.switchOn.under(.black, 0.6), .black], center: .init(x: 0.5, y: 0.4), startRadius: 0, endRadius: all.width * 0.6).stands(in: all)
            // All of them on the glass, on a phone without room of its own at the ends too.
            let out: CGFloat = grid.at.insets.leading > 20 ? 8 : -3
            Bulbs(lit: playing).opacity(open ? 0.6 : 0.9).stands(in: CGRect(x: -out, y: grid.y(8), width: grid.at.size.width + out * 2, height: 376 * grid.down))
        }
    }

    private func ticket(_ all: CGRect) -> some View {
        let card = grid.rect(CGRect(x: 52, y: 38, width: 770, height: 326))
        return ZStack {
            theme.switchOn.under(.black, 0.38).stands(in: all)
            TicketShape(tear: open ? nil : 0.744).fill(theme.background).shadow(color: .black.opacity(0.3), radius: 10, y: 5).stands(in: card)
            if !open {
                Path { p in
                    p.move(to: CGPoint(x: card.minX + card.width * 0.744, y: card.minY + 22)); p.addLine(to: CGPoint(x: card.minX + card.width * 0.744, y: card.maxY - 22))
                }
                .stroke(theme.text.opacity(0.75), style: .init(lineWidth: 2.5, lineCap: .round, dash: [0.5, 8]))
            }
        }
    }
}

/// Paper that is there upright too: ruled, squared, or with one big round of ink.
struct SidePaper: View {
    let look: SideLook
    let theme: Theme
    /// The red line down a notebook's page.
    var margin: CGFloat = 34
    /// How far the round of ink goes from there, on a phone on its side.
    var reach: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            switch look {
            case .notebook:
                Lines(step: 29, from: 52, upright: false).stroke(theme.text.opacity(0.3), lineWidth: 1)
                Rectangle().fill(theme.switchOn.opacity(0.5)).frame(width: 1.5).offset(x: margin)
            case .blueprint:
                Lines(step: 16, from: 0, upright: false).stroke(theme.text.opacity(0.07), lineWidth: 1)
                Lines(step: 16, from: 0, upright: true).stroke(theme.text.opacity(0.07), lineWidth: 1)
                Lines(step: 80, from: 0, upright: false).stroke(theme.text.opacity(0.15), lineWidth: 1)
                Lines(step: 80, from: 0, upright: true).stroke(theme.text.opacity(0.15), lineWidth: 1)
            case .print:
                let wide = geo.size.width > geo.size.height, across = wide ? reach * 2 : geo.size.width * 1.25
                Circle().fill(theme.switchOn).frame(width: across, height: across)
                    .position(x: wide ? margin : geo.size.width * 0.3, y: wide ? geo.size.height * 0.5 : geo.size.height * 0.26)
            default: EmptyView()
            }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

private struct Lines: Shape {
    let step: CGFloat, from: CGFloat
    let upright: Bool
    func path(in rect: CGRect) -> Path {
        var p = Path()
        var at = from
        let end = upright ? rect.width : rect.height
        while at < end {
            p.move(to: upright ? CGPoint(x: at, y: 0) : CGPoint(x: 0, y: at))
            p.addLine(to: upright ? CGPoint(x: at, y: rect.height) : CGPoint(x: rect.width, y: at))
            at += step
        }
        return p
    }
}

/// A brushed metal face: fine uneven strokes along it, and one soft band of light.
private struct BrushedMetal: View {
    let light: Bool
    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(white: light ? 0.84 : 0.17)))
            // The same strokes every time it's drawn.
            var seed: UInt32 = 7
            func chance() -> Double { seed = seed &* 1_664_525 &+ 1_013_904_223; return Double(seed >> 8) / Double(1 << 24) }
            let most = light ? 0.09 : 0.055
            var y: CGFloat = 0
            while y < size.height {
                for _ in 0..<2 {
                    let from = size.width * (chance() * 1.3 - 0.3), long = size.width * (0.25 + chance() * 0.8)
                    let tone: Color = chance() < 0.5 ? .white : .black
                    context.fill(Path(CGRect(x: from, y: y, width: long, height: 0.7)), with: .color(tone.opacity(chance() * most)))
                }
                y += 0.7
            }
            context.fill(Path(CGRect(origin: .zero, size: size)),
                         with: .linearGradient(Gradient(stops: [.init(color: .clear, location: 0.05), .init(color: .white.opacity(light ? 0.4 : 0.1), location: 0.36), .init(color: .clear, location: 0.7), .init(color: .black.opacity(light ? 0.1 : 0.25), location: 1)]),
                                               startPoint: .zero, endPoint: CGPoint(x: size.width, y: size.height)))
        }
    }
}

/// How wide and how high the cover is, as on a drawing.
private struct Measures: Shape {
    let of: CGRect
    init(of rect: CGRect) { of = rect }
    func path(in rect: CGRect) -> Path {
        var p = Path()
        func line(_ a: CGPoint, _ b: CGPoint) { p.move(to: a); p.addLine(to: b) }
        let up = of.minY - 24, side = of.minX - 24
        line(CGPoint(x: of.minX, y: up), CGPoint(x: of.maxX, y: up)); line(CGPoint(x: side, y: of.minY), CGPoint(x: side, y: of.maxY))
        for x in [of.minX, of.maxX] { line(CGPoint(x: x, y: up - 7), CGPoint(x: x, y: of.minY - 6)) }
        for y in [of.minY, of.maxY] { line(CGPoint(x: side - 7, y: y), CGPoint(x: of.minX - 6, y: y)) }
        p.addRect(of)
        return p
    }
}

/// A ticket: bitten in the middle of both ends, and where the stub tears off.
struct TicketShape: Shape {
    var tear: CGFloat?
    func path(in rect: CGRect) -> Path {
        var card = Path(roundedRect: rect, cornerRadius: 6)
        func bite(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) { card = card.subtracting(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))) }
        bite(rect.minX, rect.midY, 24); bite(rect.maxX, rect.midY, 24)
        if let tear { bite(rect.minX + rect.width * tear, rect.minY, 13); bite(rect.minX + rect.width * tear, rect.maxY, 13) }
        return card
    }
}

/// The bulbs round a theatre's sign: every other one swaps while the music plays.
private struct Bulbs: View {
    let lit: Bool
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.6)) { time in
            let beat = lit && !still ? Int(time.date.timeIntervalSinceReferenceDate / 0.6) % 2 : 0
            Canvas { context, size in
                let places = Self.places(size)
                for (i, spot) in places.enumerated() {
                    let on = lit && (still || i % 2 == beat)
                    let ball = Path(ellipseIn: CGRect(x: spot.x - 4.5, y: spot.y - 4.5, width: 9, height: 9))
                    if on { context.fill(Path(ellipseIn: CGRect(x: spot.x - 17, y: spot.y - 17, width: 34, height: 34)), with: .radialGradient(Gradient(colors: [Color.orange.opacity(0.65), Color.orange.opacity(0.16), .clear]), center: spot, startRadius: 3, endRadius: 17)) }
                    // Its socket.
                    context.fill(Path(ellipseIn: CGRect(x: spot.x - 6.5, y: spot.y - 6.5, width: 13, height: 13)), with: .color(.black.opacity(0.55)))
                    if on {
                        context.fill(ball, with: .radialGradient(Gradient(colors: [.white, Color(red: 1, green: 0.84, blue: 0.5), Color(red: 1, green: 0.62, blue: 0.25)]), center: spot, startRadius: 0.5, endRadius: 4.5))
                    } else { context.fill(ball, with: .color(Color(red: 0.38, green: 0.2, blue: 0.14))) }
                }
            }
        }
    }

    static func places(_ size: CGSize) -> [CGPoint] {
        let r = CGRect(origin: .zero, size: size).insetBy(dx: 10, dy: 10)
        guard r.width > 60, r.height > 60 else { return [] }
        let across = max(2, Int(r.width / 38)), down = max(2, Int(r.height / 38))
        var out: [CGPoint] = []
        for i in 0..<across { out.append(CGPoint(x: r.minX + r.width * CGFloat(i) / CGFloat(across), y: r.minY)) }
        for i in 0..<down { out.append(CGPoint(x: r.maxX, y: r.minY + r.height * CGFloat(i) / CGFloat(down))) }
        for i in 0..<across { out.append(CGPoint(x: r.maxX - r.width * CGFloat(i) / CGFloat(across), y: r.maxY)) }
        for i in 0..<down { out.append(CGPoint(x: r.minX, y: r.maxY - r.height * CGFloat(i) / CGFloat(down))) }
        return out
    }
}

// MARK: - The song's position

/// The bar drawn as part of the page: a tuner's scale, a barcode, a marker's
/// stroke. Touch stays in `ScrubBar`.
struct SideTrack: View {
    let look: SideLook
    let fraction: Double
    let dragging: Bool
    let loading: Bool
    let bars: [UInt8]?
    let accent: Color
    let ink: Color
    var label = ""

    static let rows = 4, across = 20
    /// Where in the song a finger is. The blocks are read like lines of text.
    static func place(_ look: SideLook?, _ spot: CGPoint, _ size: CGSize) -> Double {
        let x = min(1, max(0, spot.x / max(1, size.width)))
        guard look == .blocks else { return x }
        let row = min(rows - 1, max(0, Int(spot.y / max(1, size.height) * CGFloat(rows))))
        return (Double(row) + x) / Double(rows)
    }

    var body: some View {
        GeometryReader { geo in
            drawn(geo.size).overlay { LoadingSweep(active: loading).mask(Rectangle()) }
        }
    }

    @ViewBuilder private func drawn(_ size: CGSize) -> some View {
        let x = size.width * fraction
        switch look {
        case .poster:
            ZStack(alignment: .topLeading) {
                VStack(spacing: 2) {
                    WaveBars(bars: bars, fraction: fraction, accent: accent, loading: loading, anchor: .bottom, count: 146, rest: .white.opacity(0.9))
                    WaveBars(bars: bars, fraction: fraction, accent: accent, loading: loading, anchor: .top, count: 146, rest: .white.opacity(0.9)).frame(height: size.height * 0.28).opacity(0.5)
                }
                Text(label).font(.callout.weight(.semibold)).monospacedDigit().foregroundStyle(.white)
                    .padding(.horizontal, 7).padding(.vertical, 2).background(.black.opacity(0.9)).fixedSize()
                    .position(x: min(max(x, 130), size.width - 130), y: size.height * 0.86)
            }
        case .notebook:
            ZStack(alignment: .leading) {
                Capsule().fill(accent.opacity(0.32)).frame(width: max(8, x), height: dragging ? 24 : 18).rotationEffect(.degrees(-0.4), anchor: .leading)
                Rectangle().fill(ink).frame(height: 1.6)
            }
            .frame(maxHeight: .infinity)
        case .print:
            ZStack(alignment: .leading) {
                Rectangle().fill(ink.opacity(0.18))
                Rectangle().fill(accent).frame(width: x)
                Rectangle().fill(ink.opacity(0.8)).frame(width: x).offset(x: 3, y: 3).blendMode(.multiply)
            }
            .frame(height: dragging ? 18 : 13).frame(maxHeight: .infinity)
        case .blueprint:
            ZStack(alignment: .leading) {
                Rectangle().fill(ink.opacity(0.6)).frame(height: 1.2)
                Rectangle().fill(ink).frame(width: x, height: 5)
                HStack { Rectangle().fill(ink).frame(width: 1.2, height: 26); Spacer(minLength: 0); Rectangle().fill(ink).frame(width: 1.2, height: 26) }
                Rectangle().fill(accent).frame(width: 3, height: dragging ? 38 : 30).offset(x: x - 1.5)
            }
            .frame(maxHeight: .infinity)
        default:
            Canvas { context, room in Self.marks(look, context, room, fraction, accent, ink) }
        }
    }

    private static func marks(_ look: SideLook, _ context: GraphicsContext, _ size: CGSize, _ fraction: Double, _ accent: Color, _ ink: Color) {
        let x = size.width * fraction
        func box(_ r: CGRect, _ colour: Color) { context.fill(Path(r), with: .color(colour)) }
        switch look {
        case .deck:
            // A tuner's scale with its red needle.
            for i in 0...60 {
                let at = size.width * CGFloat(i) / 60
                // Beside the needle a mark looks like its double.
                guard abs(at - x) > 4 else { continue }
                let high = size.height * (i % 10 == 0 ? 0.62 : 0.34)
                box(CGRect(x: min(at, size.width - 2), y: (size.height - high) / 2, width: 2, height: high), accent.opacity(at <= x ? 1 : 0.5))
            }
            box(CGRect(x: min(max(x - 2, 0), size.width - 4), y: 0, width: 4, height: size.height), Color(red: 1, green: 0.35, blue: 0.3))
        case .blocks:
            let gap: CGFloat = 3.5, wide = (size.width - gap * CGFloat(across - 1)) / CGFloat(across), high = (size.height - gap * CGFloat(rows - 1)) / CGFloat(rows)
            for n in 0..<(rows * across) {
                let r = CGRect(x: CGFloat(n % across) * (wide + gap), y: CGFloat(n / across) * (high + gap), width: wide, height: high)
                box(r, ink.opacity((Double(n) + 0.5) / Double(rows * across) <= fraction ? 1 : 0.2))
            }
        case .ticket:
            let widths: [CGFloat] = [2, 4, 2, 6, 3, 2, 5], gaps: [CGFloat] = [3, 2, 5, 3]
            var at: CGFloat = 0, i = 0
            while at < size.width {
                let wide = min(widths[i * 5 % 7], size.width - at)
                box(CGRect(x: at, y: 0, width: wide, height: size.height), at <= x ? accent : ink.opacity(0.38))
                at += wide + gaps[i * 3 % 4]; i += 1
            }
        case .board:
            let count = 44, step = size.width / CGFloat(count)
            for i in 0..<count {
                let r = CGRect(x: CGFloat(i) * step, y: 0, width: step - 3, height: size.height)
                context.fill(Path(roundedRect: r, cornerRadius: 2), with: .color((Double(i) + 0.5) / Double(count) <= fraction ? accent : ink.opacity(0.16)))
            }
        default: break
        }
    }
}

// MARK: - A departure board

/// The title on flaps that turn over, in pages when it is long.
struct FlapTitle: View {
    let title: String, artist: String
    let accent: Color
    static let columns = 12, small = 24

    /// Whole words in rows; a word too long for one goes on in the next.
    nonisolated static func rows(_ text: String, columns: Int) -> [String] {
        var out: [String] = [], line = ""
        for word in text.uppercased().split(whereSeparator: \.isWhitespace) {
            var word = String(word)
            if !line.isEmpty, line.count + 1 + word.count > columns { out.append(line); line = "" }
            while word.count > columns { out.append(String(word.prefix(columns))); word = String(word.dropFirst(columns)) }
            if word.isEmpty { continue }
            line += (line.isEmpty ? "" : " ") + word
        }
        if !line.isEmpty { out.append(line) }
        return out.isEmpty ? [""] : out
    }

    var body: some View {
        let title = Self.rows(title, columns: Self.columns), artist = Self.rows(artist, columns: Self.small)
        GeometryReader { geo in
            TimelineView(.periodic(from: .now, by: 5)) { time in
                let turn = Int(time.date.timeIntervalSinceReferenceDate / 5)
                let pages = (title.count + 1) / 2, page = pages > 1 ? turn % pages : 0
                VStack(alignment: .leading, spacing: 5) {
                    row(title.count > page * 2 ? title[page * 2] : "", Self.columns, geo.size.width, geo.size.height * 0.38, 0.62, accent)
                    row(title.count > page * 2 + 1 ? title[page * 2 + 1] : "", Self.columns, geo.size.width, geo.size.height * 0.38, 0.62, accent)
                    row(artist[artist.count > 1 ? turn % artist.count : 0], Self.small, geo.size.width, geo.size.height * 0.18, 0.66, .white)
                }
            }
        }
    }

    private func row(_ words: String, _ count: Int, _ width: CGFloat, _ high: CGFloat, _ letter: CGFloat, _ colour: Color) -> some View {
        let letters = Array(words), wide = (width - 3 * CGFloat(count - 1)) / CGFloat(count)
        return HStack(spacing: 3) {
            ForEach(0..<count, id: \.self) { i in
                Flap(letter: i < letters.count ? String(letters[i]) : " ", wait: Double(i) * 0.03, size: high * letter, colour: colour).frame(width: max(1, wide), height: max(1, high))
            }
        }
    }
}

private struct Flap: View {
    let letter: String
    let wait: Double
    let size: CGFloat
    let colour: Color
    @State private var shown = " "
    @State private var angle = 0.0
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 3, style: .continuous).fill(LinearGradient(colors: [Color(white: 0.2), Color(white: 0.13)], startPoint: .top, endPoint: .bottom))
            Text(shown).font(.system(size: size, weight: .semibold).width(.condensed)).foregroundStyle(colour).lineLimit(1).minimumScaleFactor(0.5)
            Rectangle().fill(.black.opacity(0.75)).frame(height: 1.5)
        }
        .rotation3DEffect(.degrees(angle), axis: (x: 1, y: 0, z: 0), perspective: 0.4)
        .onAppear { shown = letter }
        .onChange(of: letter) { _, now in
            guard !still else { shown = now; return }
            withAnimation(.easeIn(duration: 0.13).delay(wait)) { angle = -90 }
            DispatchQueue.main.asyncAfter(deadline: .now() + wait + 0.13) {
                shown = now
                var jump = Transaction(); jump.disablesAnimations = true
                withTransaction(jump) { angle = 90 }
                withAnimation(.easeOut(duration: 0.15)) { angle = 0 }
            }
        }
    }
}

// MARK: - The shelf

/// The covers side by side: what you heard before on the left, what comes on
/// the right. Flick through them; a tap plays one, and left alone it comes
/// back to the song playing.
struct CoverShelf: View {
    @EnvironmentObject private var model: AppModel
    let side: CGFloat
    let radius: CGFloat
    /// The song being looked at, when it isn't the one playing.
    @Binding var looking: ShelfSong?
    let openArt: () -> Void
    @State private var songs: [ShelfSong] = []
    /// The song in the middle, in between while a finger moves them.
    @State private var at: Double = 0
    @State private var from: Double?
    @GestureState private var touched = false
    @State private var back: Task<Void, Never>?
    @State private var turning = false
    /// From one cover to the next.
    private var step: CGFloat { side * 0.84 }
    private var here: Double { Double(songs.firstIndex { $0.kind == .now } ?? 0) }

    var body: some View {
        ShelfRow(at: at, songs: songs, side: side, radius: radius, tap: tap)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .onChange(of: touched) { _, on in
                // iOS took the touch over: the row rests on a cover all the same.
                guard !on, from != nil else { return }
                from = nil
                withAnimation(.smooth(duration: 0.45)) { at = min(max(at.rounded(), 0), Double(max(songs.count - 1, 0))) }
                look()
                goBackLater()
            }
            .simultaneousGesture(DragGesture(minimumDistance: 8)
                .updating($touched) { _, on, _ in on = true }
                .onChanged { drag in
                    guard !turning, from != nil || abs(drag.translation.width) > abs(drag.translation.height) else { return }
                    let start = from ?? at
                    from = start
                    back?.cancel()
                    // Past either end it gives a little.
                    let to = start - Double(drag.translation.width / step), last = Double(songs.count - 1)
                    at = to < 0 ? to * 0.3 : to > last ? last + (to - last) * 0.3 : to
                    look()
                }
                .onEnded { drag in
                    guard let start = from else { return }
                    from = nil
                    let to = Self.rest(from: start, thrown: Double(drag.predictedEndTranslation.width / step), count: songs.count)
                    withAnimation(.smooth(duration: 0.45)) { at = to }
                    look()
                    goBackLater()
                })
            .onAppear { fill() }
            .onDisappear { back?.cancel(); looking = nil }
            // Sent back from outside, by the name of the song playing.
            .onChange(of: looking) { _, now in
                guard now == nil, from == nil, !turning, at.rounded() != here else { return }
                back?.cancel()
                withAnimation(.smooth(duration: 0.4)) { at = here }
            }
            .onChange(of: model.uri) { _, now in turn(to: now) }
            .onChange(of: model.queue.count) { _, _ in if !turning, from == nil, looking == nil { fill() } }
    }

    /// Where a flick comes to rest: on a cover, never past an end.
    static func rest(from: Double, thrown: Double, count: Int) -> Double { min(Double(max(0, count - 1)), max(0, (from - thrown).rounded())) }

    private func fill() {
        songs = ShelfSong.all(model)
        at = here
    }

    private func look() {
        let place = Int(at.rounded())
        let song = songs.indices.contains(place) && songs[place].kind != .now ? songs[place] : nil
        if looking != song { looking = song }
    }

    private func goBackLater() {
        back?.cancel()
        guard looking != nil else { return }
        back = Task {
            try? await Task.sleep(for: .seconds(8))
            guard !Task.isCancelled else { return }
            withAnimation(.smooth(duration: 0.5)) { at = here }
            looking = nil
        }
    }

    /// The next song's cover comes to the middle first; then it is the one playing.
    private func turn(to uri: String) {
        back?.cancel()
        from = nil
        let was = Int(here)
        let to = songs.indices.filter { songs[$0].uri == uri && songs[$0].kind != .now }.min { abs($0 - was) < abs($1 - was) }
        guard let to else { return settle() }
        turning = true
        looking = nil
        withAnimation(.smooth(duration: 0.4)) { at = Double(to) }
        back = Task {
            try? await Task.sleep(for: .milliseconds(430))
            guard !Task.isCancelled else { return }
            settle()
        }
    }

    private func settle() {
        var still = Transaction(); still.disablesAnimations = true
        withTransaction(still) { fill() }
        turning = false
        looking = nil
    }

    private func tap(_ song: ShelfSong) {
        guard !TouchWatch.shared.moved, from == nil else { return }
        switch song.kind {
        case .now: if looking == nil { openArt() } else { back?.cancel(); looking = nil; withAnimation(.smooth(duration: 0.4)) { at = here } }
        case .heard: model.playAgain(song.track)
        case .next(let i): if model.queue.indices.contains(i), model.queue[i].uri == song.uri { model.jump(to: i) }
        }
    }
}

/// The covers near the middle, each where it belongs at every moment of a
/// flick; the others aren't there at all.
private struct ShelfRow: View, Animatable {
    var at: Double
    let songs: [ShelfSong]
    let side: CGFloat
    let radius: CGFloat
    let tap: (ShelfSong) -> Void
    var animatableData: Double { get { at } set { at = newValue } }
    private static let near = 5

    var body: some View {
        let middle = Int(at.rounded())
        ZStack {
            ForEach(Array(songs.enumerated()).filter { abs($0.offset - middle) <= Self.near }, id: \.element.id) { place, song in
                ShelfCover(song: song, off: Double(place) - at, side: side, radius: radius) { tap(song) }
                    .zIndex(-abs(Double(place) - at))
            }
        }
    }
}

/// One cover on the shelf, `off` places from the middle.
private struct ShelfCover: View {
    let song: ShelfSong
    let off: Double
    let side: CGFloat
    let radius: CGFloat
    let tap: () -> Void

    private var turned: Double { min(1, max(-1, off)) }
    private var far: Double { abs(turned) }
    /// The further away, the less light.
    private var shade: Double { 0.3 * far + 0.12 * min(3, max(0, abs(off) - 1)) }
    /// The ones at the sides stand a little off the middle one.
    private var across: CGFloat { side * CGFloat(0.84 * off * (1 - 0.3 * far) + 0.3 * turned) }

    var body: some View {
        Button(action: tap) { Cover(url: song.cover, radius: radius).frame(width: side, height: side) }
            .buttonStyle(CleanTapStyle(pressedOpacity: 1))
            .overlay { RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Color.black.opacity(shade)).allowsHitTesting(false) }
            .overlay(alignment: .bottom) { if song.kind != .now, abs(off) < 0.4 { hint } }
            .shadow(color: .black.opacity(0.4), radius: 10, y: 6)
            .scaleEffect(1 - 0.2 * far)
            .rotation3DEffect(.degrees(-46 * turned), axis: (x: 0, y: 1, z: 0), perspective: 0.55)
            .offset(x: across)
            .accessibilityLabel(song.said)
            .accessibilityIdentifier(song.kind == .now ? "nowPlayingCover" : "shelf-\(song.id)")
    }

    /// Looked at, not playing.
    private var hint: some View {
        Label("Tap to play", systemImage: "play.fill").font(.footnote.weight(.semibold)).foregroundStyle(.white)
            .padding(.horizontal, 12).padding(.vertical, 7).background(Color.black.opacity(0.72), in: Capsule())
            .padding(.bottom, 12).allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct ShelfSong: Identifiable, Equatable {
    enum Kind: Equatable { case heard, now, next(Int) }
    static let here = "now"
    let id: String
    let kind: Kind
    let track: Track
    var uri: String { track.uri }
    var cover: String? { track.cover }
    var said: String {
        switch kind {
        case .now: "Album cover"
        case .heard: "\(track.name), \(track.artists), heard before"
        case .next: "\(track.name), \(track.artists), up next"
        }
    }
    static func == (a: ShelfSong, b: ShelfSong) -> Bool { a.id == b.id && a.uri == b.uri }

    /// The last thirty heard, the song playing and the next forty.
    @MainActor static func all(_ model: AppModel) -> [ShelfSong] {
        let now = Track(uri: model.uri, name: model.title, artists: model.artist, album: model.albumName, durationMs: Int(model.durationMs), cover: model.coverUrl, albumId: nil, artistId: nil)
        return row(heard: model.heard.before(model.uri), now: now, queue: model.controlsElsewhere ? [] : model.queue, index: model.index)
    }

    static func row(heard: [Track], now: Track, queue: [Track], index: Int) -> [ShelfSong] {
        let before = heard.suffix(30).enumerated().map { ShelfSong(id: "heard\($0.offset)", kind: .heard, track: $0.element) }
        let from = max(0, index + 1)
        let coming = from < queue.count ? queue[from..<min(queue.count, from + 40)].enumerated().map { ShelfSong(id: "next\($0.offset)", kind: .next(from + $0.offset), track: $0.element) } : []
        return before + [ShelfSong(id: here, kind: .now, track: now)] + coming
    }
}

// MARK: - Small parts

/// The deck's display, set into the metal.
struct DeckDisplay: View {
    static let ink = Color(red: 0.55, green: 0.77, blue: 1)
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        shape.fill(Color(red: 0.027, green: 0.063, blue: 0.11))
            .overlay { shape.strokeBorder(LinearGradient(colors: [.black, .white.opacity(0.25)], startPoint: .top, endPoint: .bottom), lineWidth: 1.5) }
    }
}

/// A picture as a photocopier prints it: a screen of dots, hard black and white.
struct Photocopied: ViewModifier {
    let on: Bool
    /// One dot in the middle, one on the corners: the screen stands at 45 degrees.
    private static let dots: UIImage = {
        let side = 5.0, cells = 15
        let form = UIGraphicsImageRendererFormat(); form.scale = 3; form.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: form).image { page in
            for row in 0..<cells {
                for column in 0..<cells {
                    let across = cos((Double(column) + 0.5) / Double(cells) * 2 * .pi), down = cos((Double(row) + 0.5) / Double(cells) * 2 * .pi)
                    UIColor(white: 0.5 + across * down * 0.5, alpha: 1).setFill()
                    page.fill(CGRect(x: Double(column) / 3, y: Double(row) / 3, width: 1.0 / 3, height: 1.0 / 3))
                }
            }
        }
    }()
    @ViewBuilder func body(content: Content) -> some View {
        if on {
            content.grayscale(1).contrast(1.15)
                .overlay { Image(uiImage: Self.dots).resizable(resizingMode: .tile).opacity(0.4).allowsHitTesting(false) }
                .compositingGroup().contrast(2.4)
        } else { content }
    }
}

/// A wide metal key with its sign pressed in.
struct MetalKey: View {
    let symbol: String
    let width: CGFloat, height: CGFloat
    var busy = false
    var sign: CGFloat = 22
    /// Pressed in: what it opens is open.
    var down = false
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        shape.fill(LinearGradient(colors: down ? [Color(white: 0.5), Color(white: 0.62), Color(white: 0.7)] : [Color(white: 0.96), Color(white: 0.8), Color(white: 0.67)], startPoint: .top, endPoint: .bottom))
            .overlay { shape.strokeBorder(LinearGradient(colors: [.white, Color(white: 0.5)], startPoint: .top, endPoint: .bottom), lineWidth: 1.2) }
            .shadow(color: .black.opacity(0.45), radius: 3, y: 2)
            .overlay {
                if busy { ProgressView().tint(MetalFace.ink) } else {
                    Image(systemName: symbol).font(.system(size: sign)).foregroundStyle(MetalFace.ink).shadow(color: .white.opacity(down ? 0.3 : 0.8), radius: 0, y: 1)
                }
            }
            .frame(width: width, height: height).contentShape(Rectangle())
    }
}

/// What holds the cover: a gilded frame, or a photo's white card with tape.
struct CoverMount: ViewModifier {
    static let gold = LinearGradient(colors: [Color(red: 1, green: 0.85, blue: 0.55), Color(red: 0.72, green: 0.5, blue: 0.22)], startPoint: .topLeading, endPoint: .bottomTrailing)
    let look: SideLook
    let accent: Color
    func body(content: Content) -> some View {
        switch look {
        case .marquee:
            content.padding(5).background(Self.gold)
        case .notebook:
            content.padding(.horizontal, 11).padding(.top, 11).padding(.bottom, 44).background(.white).shadow(color: .black.opacity(0.25), radius: 8, y: 5)
                .overlay(alignment: .top) { Color(red: 1, green: 0.9, blue: 0.6).opacity(0.85).frame(width: 82, height: 25).rotationEffect(.degrees(-5)).offset(y: -13) }
        default: content
        }
    }
}

/// The second colour a little beside the first, as from a hand-fed press.
struct OffPrint: ViewModifier {
    let on: Bool
    let ink: Color
    @ViewBuilder func body(content: Content) -> some View {
        if on { content.background { content.foregroundStyle(ink).offset(x: -3, y: -2).accessibilityHidden(true) } } else { content }
    }
}

/// A ring drawn by hand: it overshoots where it began.
struct DrawnRing: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        for i in 0...60 {
            let t = Double(i) / 60, turn = -1.9 + t * 6.75
            let r = Double(rect.width) / 2 * (0.97 + 0.035 * sin(turn * 2 + 0.6) - 0.05 * t)
            let spot = CGPoint(x: Double(rect.midX) + cos(turn) * r, y: Double(rect.midY) + sin(turn) * r)
            if i == 0 { p.move(to: spot) } else { p.addLine(to: spot) }
        }
        return p
    }
}

struct CrossHair: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.midX, y: rect.minY)); p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        p.move(to: CGPoint(x: rect.minX, y: rect.midY)); p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return p
    }
}
