import Combine
import SwiftUI
import UIKit

/// The songs that really played on this phone, oldest first, for History over
/// the queue. Not the list's earlier songs: started in the middle, those never
/// played. Kept on the phone only.
struct HeardSongs: Equatable, Codable {
    static let key = "heardSongs", most = 60
    /// A song skipped sooner than this wasn't heard.
    static let least: TimeInterval = 5
    var songs: [Track] = []
    var since: Date?
    /// What Spotify had of before is in: once, or cleared songs came back.
    var seeded: Bool?
    /// When each was last put on here, by its uri.
    var times: [String: Date]?

    static func saved() -> HeardSongs {
        guard !Demo.on else { return HeardSongs(songs: Demo.tracks("Earlier", count: 8)) }
        return UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(HeardSongs.self, from: $0) } ?? HeardSongs()
    }

    func keep() {
        guard !Demo.on else { return }
        if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data, forKey: Self.key) }
    }

    mutating func started(_ track: Track, at now: Date = Date()) {
        guard songs.last?.uri != track.uri else { return }
        if let since, now.timeIntervalSince(since) < Self.least, !songs.isEmpty { songs.removeLast() }
        since = now
        guard songs.last?.uri != track.uri else { return }
        songs.append(track)
        if songs.count > Self.most { songs.removeFirst(songs.count - Self.most) }
        let kept = Set(songs.map(\.uri))
        times = (times ?? [:]).filter { kept.contains($0.key) }
        times?[track.uri] = now
    }

    mutating func seed(_ older: [Track]) {
        guard seeded != true, !older.isEmpty else { return }
        seeded = true
        let known = Set(songs.map(\.uri))
        songs = Array((older.reversed().filter { !known.contains($0.uri) } + songs).suffix(Self.most))
    }

    /// For Home: Spotify's list doesn't know what played in this app, so both
    /// together, the newest first, each song once. Spotify's keep their order
    /// where their time isn't known (a list saved by an older build).
    func mixed(with theirs: [Track], at played: [String: Date], most: Int = 30) -> [Track] {
        var last = Date.distantFuture
        var all = theirs.map { track -> (track: Track, at: Date) in
            last = min(last, played[track.uri] ?? last)
            return (track, last == .distantFuture ? .distantPast : last)
        }
        var known = Set<String>()
        all += songs.reversed().compactMap { track in times?[track.uri].map { (track, $0) } }
        return all.enumerated().sorted { ($0.element.at, -$0.offset) > ($1.element.at, -$1.offset) }
            .map(\.element.track).filter { known.insert($0.uri).inserted }.prefix(most).map { $0 }
    }

    /// What played before this song.
    func before(_ uri: String) -> [Track] { songs.last?.uri == uri ? Array(songs.dropLast()) : songs }
}

/// How high the parts of the queue in the player are. Fixed, so where each one
/// stands is known from how far the list is scrolled, also for rows that
/// aren't there at the moment.
struct QueueSizes: Equatable {
    var row: CGFloat = 57, now: CGFloat = 88, modes: CGFloat = 54, heading: CGFloat = 52, historyHead: CGFloat = 44
    /// Songs above the one playing, and those you queued.
    var heard = 0, queued = 0
    /// Where the list itself has the song playing and the second heading. iOS
    /// only guesses at rows it hasn't drawn, so adding them up was off.
    var nowTop: CGFloat?, secondTop: CGFloat?
    /// The rows of those two in the list.
    var nowRow: Int { heard == 0 ? 0 : heard + 1 }
    var secondRow: Int { nowRow + 3 + queued }
    /// Where the song playing starts: the list opens here.
    var home: CGFloat { nowTop ?? guess }
    private var guess: CGFloat { heard == 0 ? 0 : historyHead + CGFloat(heard) * row }
}

/// What stays at the top while the songs go by under it.
struct QueuePin: Equatable {
    /// Shuffle and the rest, with the heading of the songs to come.
    var songs = false
    /// That heading is the second one: past the songs you queued.
    var second = false
    var history = false
    /// How far the song playing has pushed History up.
    var push: CGFloat = 0

    static func at(_ y: CGFloat, _ s: QueueSizes) -> QueuePin {
        let modes = s.home + s.now
        if y > modes {
            let second = s.secondTop ?? modes + s.modes + s.heading + CGFloat(s.queued) * s.row
            return QueuePin(songs: true, second: s.queued > 0 && y > second - s.modes - s.heading / 2)
        }
        guard s.heard > 0, y > 0, y < s.home else { return QueuePin() }
        return QueuePin(history: true, push: max(0, y - (s.home - s.historyHead)))
    }

    /// The songs are hidden this far down, not just covered: there is no
    /// colour that would match the cover's behind them.
    func height(_ s: QueueSizes) -> CGFloat { songs ? s.modes + s.heading : history ? s.historyHead - push : 0 }
}

/// Follows the list as it's scrolled, and tells only when something at its top
/// changes: the songs themselves aren't drawn again.
@MainActor final class QueueScroll: ObservableObject {
    @Published private(set) var pin = QueuePin()
    @Published var sizes = QueueSizes() { didSet { if sizes != oldValue { again() } } }
    /// Nothing above: only from here a pull closes the player.
    @Published private(set) var atTop = false
    /// How far the list is pulled past its top now.
    private(set) var stretched: CGFloat = 0
    /// Looking around in the lyrics: they take the whole page, the controls step back.
    @Published var reading = false
    private weak var page: UIScrollView?
    /// At the song playing, where the list opens.
    private(set) var home = true
    /// Where the list starts on the screen: a pull from above it closes the player.
    var top: CGFloat = 0
    /// The same on a phone on its side, where the cover stands beside it.
    var left: CGFloat = 0
    private var watching: [NSKeyValueObservation] = []
    enum Ask { case save, clear }
    /// From the song's "…", which is the player's.
    let asks = PassthroughSubject<Ask, Never>()

    func watch(_ page: UIScrollView) {
        page.showsVerticalScrollIndicator = false
        self.page = page
        watching = [page.observe(\.contentOffset) { [weak self] _, _ in MainActor.assumeIsolated { self?.look() } },
                    // Rows drawn for the first time turn out higher or lower than guessed.
                    page.observe(\.contentSize) { [weak self] _, _ in MainActor.assumeIsolated { self?.again() } }]
        again()
    }

    /// When the list has settled: asked while it lays itself out, it would start over.
    private func again() { DispatchQueue.main.async { [weak self] in self?.look() } }

    private func look() {
        guard let page else { return }
        var real = sizes
        if let list = page as? UICollectionView, list.numberOfSections > 0 {
            func top(_ row: Int) -> CGFloat? {
                guard row < list.numberOfItems(inSection: 0) else { return nil }
                return list.collectionViewLayout.layoutAttributesForItem(at: IndexPath(item: row, section: 0))?.frame.minY
            }
            real.nowTop = top(sizes.nowRow)
            if sizes.queued > 0 { real.secondTop = top(sizes.secondRow) }
        }
        moved(to: page.contentOffset.y + page.adjustedContentInset.top, real)
    }

    private func moved(to y: CGFloat, _ sizes: QueueSizes) {
        home = abs(y - sizes.home) < 24
        stretched = max(0, -y)
        if atTop != (y < 1) { atTop = y < 1 }
        // Half a point off is still home.
        let now = QueuePin.at(abs(y - sizes.home) < 1 ? sizes.home : y, sizes)
        if now != pin { pin = now }
    }
}

/// Finds the list it lies in.
struct QueueSpy: UIViewRepresentable {
    let scroll: QueueScroll
    final class Finder: UIView {
        weak var scroll: QueueScroll?
        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { return }
            var next = superview
            while let view = next {
                if let page = view as? UIScrollView { scroll?.watch(page); return }
                next = view.superview
            }
        }
    }
    func makeUIView(context: Context) -> Finder {
        let view = Finder()
        view.scroll = scroll; view.isUserInteractionEnabled = false
        return view
    }
    func updateUIView(_ view: Finder, context: Context) { view.scroll = scroll }
}

/// The songs fade out where they leave: short under what stays at the top,
/// longer above the song's position.
struct QueueFade: View {
    @ObservedObject var scroll: QueueScroll
    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: scroll.pin.height(scroll.sizes))
            LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 8)
            Color.black
            LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 56)
        }
    }
}

/// A row that isn't there while the same thing stays at the top.
struct QueueUnpinned<Row: View>: View {
    @ObservedObject var scroll: QueueScroll
    let away: (QueuePin) -> Bool
    @ViewBuilder let row: Row
    var body: some View {
        let gone = away(scroll.pin)
        row.opacity(gone ? 0 : 1).accessibilityHidden(gone)
    }
}

/// Only this is drawn again as what stays at the top changes.
struct QueuePinned<Top: View>: View {
    @ObservedObject var scroll: QueueScroll
    @ViewBuilder let top: (QueuePin) -> Top
    var body: some View { top(scroll.pin) }
}

/// What the player hands to the queue inside it.
struct QueueParts {
    let scroll: QueueScroll
    let ink: Color, soft: Color
    /// The cover is still on its way from its big place.
    let coverComes: Bool
    /// The handle over it, pulled down.
    var pulled: (() -> Void)? = nil
    let like: AnyView, more: AnyView
    let close: () -> Void
    /// In a column of its own beside the cover: no small one in it, and no edges.
    var alone = false
}

/// Where the parts of the player's page are, for the room between them.
struct PlayerPlaces: PreferenceKey {
    enum Part { case bar, cover, seek, buttons }
    static let defaultValue: [Part: Anchor<CGRect>] = [:]
    static func reduce(value: inout [Part: Anchor<CGRect>], nextValue: () -> [Part: Anchor<CGRect>]) { value.merge(nextValue()) { $1 } }
}

extension View {
    func playerPlace(_ part: PlayerPlaces.Part) -> some View { anchorPreference(key: PlayerPlaces.self, value: .bounds) { [part: $0] } }
}

/// The queue as part of Now Playing, for themes that ask for it: the cover
/// draws together into the first row, the songs come up beside it, and the
/// song's position and the buttons stay right where they are.
struct QueueInside: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.theme) private var theme
    let page: InsidePage
    let places: [PlayerPlaces.Part: Anchor<CGRect>]
    let parts: QueueParts
    /// Open, or on the way out.
    let on: Bool
    /// The big cover flies here; else it only fades.
    let flies: Bool
    /// Between the cover and its place's edges.
    /// It fills the page's top, whose shape needn't be square.
    var toEdges = false
    let coverInsets: EdgeInsets
    static let cover: CGFloat = 72

    static func fits(_ theme: Theme) -> Bool { theme.queueInside && !theme.tapsArt }

    var body: some View {
        GeometryReader { geo in
            let top = places[.bar].map { geo[$0].maxY } ?? 0
            let foot = [places[.seek], places[.buttons]].compactMap { $0.map { geo[$0].minY } }.min() ?? geo.size.height
            let room = CGRect(x: 0, y: top, width: geo.size.width, height: max(0, foot - top - 2))
            ZStack {
                switch page {
                case .queue: QueueView(parts: parts).transition(.opacity)
                case .lyrics: InsideLyrics(parts: parts, scroll: parts.scroll, below: max(0, geo.size.height - room.maxY)).transition(.opacity)
                }
            }
                .frame(width: room.width, height: room.height)
                .offset(y: room.minY)
                .opacity(on ? 1 : 0)
                .onAppear { parts.scroll.top = geo.frame(in: .global).minY + top }
            // Over the list too: a thumb that meant the handle and came down a
            // little under it scrolled the songs instead.
            if let pulled = parts.pulled {
                let above = geo.safeAreaInsets.top
                HandlePull(close: pulled).frame(height: above + top + 14).offset(y: -above)
            }
            if flies, parts.coverComes, let place = places[.cover] { flying(from: big(in: geo[place]), room: room) }
        }
    }

    /// Square, in the middle of its place.
    private func big(in place: CGRect) -> CGRect {
        let high = place.height - coverInsets.top - coverInsets.bottom
        let across = place.width - coverInsets.leading - coverInsets.trailing
        let side = max(1, toEdges ? across : min(across, high))
        return CGRect(x: place.midX - side / 2, y: place.minY + coverInsets.top + (high - side) / 2, width: side, height: side)
    }

    /// Drawn once at its big size and shrunk: a new picture at every step stuttered.
    private func flying(from big: CGRect, room: CGRect) -> some View {
        let playing = model.audible || model.loading
        let side = big.width * (playing || toEdges ? 1 : 0.9), small = Self.cover / max(1, big.width)
        let start = CGPoint(x: big.midX - side / 2, y: big.midY - side / 2)
        return Cover(url: model.coverUrl, radius: toEdges ? 0 : on ? 8 / small : theme.coverRadius)
            .frame(width: big.width, height: big.width)
            .shadow(color: .black.opacity(on || toEdges ? 0 : 0.35), radius: 14, y: 8)
            .scaleEffect(on ? small : side / max(1, big.width), anchor: .topLeading)
            .offset(x: on ? 24 : start.x, y: on ? room.minY + 8 : start.y)
            .allowsHitTesting(false).accessibilityHidden(true)
    }
}

enum InsidePage { case queue, lyrics }

/// iOS closes a player that grows by a pull anywhere on it. Not while a list
/// or words are being scrolled there: only from the top of the list.
struct HoldsStill: ViewModifier {
    @ObservedObject var scroll: QueueScroll
    let page: InsidePage?
    /// On its side the player closes with its own pull, standing the app up with it.
    var side = false
    func body(content: Content) -> some View {
        content.interactiveDismissDisabled(side || page == .lyrics || page == .queue && !scroll.atTop)
    }
}

/// Over the handle while a list or words are open: iOS is kept from closing the
/// player then, so this takes the finger from the start and does it itself.
struct HandlePull: View {
    let close: () -> Void
    @State private var done = false
    @GestureState private var touching = false
    var body: some View {
        Color.clear.contentShape(Rectangle())
            // Also when iOS took the touch over.
            .onChange(of: touching) { _, on in if on { done = false } }
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .global)
                .updating($touching) { _, on, _ in on = true }
                .onChanged { if $0.translation.height > 60, !done { done = true; close() } }
                .onEnded { end in
                    // A tap closes it too, as on the handle itself.
                    let still = abs(end.translation.width) < 10 && abs(end.translation.height) < 10
                    if !done, still || end.predictedEndTranslation.height > 160 { close() }
                    done = false
                })
            .accessibilityHidden(true)
    }
}

/// The controls, while the lyrics are being looked through.
struct StepsBack: ViewModifier {
    @ObservedObject var scroll: QueueScroll
    let page: InsidePage?
    func body(content: Content) -> some View { content.modifier(GivesWay(away: scroll.reading && page == .lyrics)) }
}

/// Leaves for the queue or the lyrics, but keeps its room: nothing under it moves.
struct GivesWay: ViewModifier {
    let away: Bool
    func body(content: Content) -> some View { content.opacity(away ? 0 : 1).allowsHitTesting(!away).accessibilityHidden(away) }
}

/// The song playing, small: a tap brings the cover back.
struct InsideNow: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    let parts: QueueParts

    var body: some View {
        HStack(spacing: theme.litRoom ? 2 : 12) {
            Button { parts.close() } label: {
                HStack(spacing: 12) {
                    Cover(url: model.coverUrl, radius: theme.coverEdges ? 0 : 8).frame(width: QueueInside.cover, height: QueueInside.cover)
                        .opacity(parts.coverComes ? 0 : 1)
                    LapsTogether { VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            // As on the page it came from: there a long title rolls by, and the E stands before the artist.
                            if theme.coverEdges || theme.litRoom { Marquee(text: model.title, font: .headline).foregroundStyle(parts.ink) }
                            else { SongLine(model.title, font: .headline).foregroundStyle(parts.ink) }
                            if !theme.coverEdges, !theme.litRoom { explicitMark }
                        }
                        HStack(spacing: 5) {
                            if theme.coverEdges || theme.litRoom { explicitMark }
                            SongLine(model.artist, font: .subheadline).foregroundStyle(parts.soft.opacity(0.85))
                        }
                    } }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(CleanTapStyle(pressedOpacity: 1))
            .accessibilityHint("Back to the cover")
            .accessibilityIdentifier("queueNow")
            parts.like
            parts.more
        }
    }

    @ViewBuilder private var explicitMark: some View {
        if model.nowTrack?.explicit == true { ExplicitMark(ink: parts.soft, ground: .black.opacity(0.75)) }
    }
}

/// The words in the cover's place, with the same small cover over them.
struct InsideLyrics: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var lyrics = LyricsStore.shared
    let parts: QueueParts
    @ObservedObject var scroll: QueueScroll
    /// The controls' room under it.
    let below: CGFloat

    /// In a lit room the line being sung is the page.
    private var big: Bool { theme.litRoom && !parts.alone }

    var body: some View {
        VStack(spacing: 0) {
            if !parts.alone { InsideNow(parts: parts).frame(height: QueueSizes().now).padding(.horizontal, 24) }
            LyricsBody(lyrics: lyrics, clock: model.clock, soft: true, rest: parts.alone ? 56 : 42, size: parts.alone ? 26 : big ? (PhoneShape.size.width < 380 ? 35 : 41) : 30, grows: big, edges: parts.alone ? (0, 50) : (24, 24)) { scroll.reading = $0 }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                .mask {
                    VStack(spacing: 0) {
                        Color.black
                        LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: parts.alone ? 24 : 56)
                    }
                }
                .contentShape(Rectangle())
                .overlay(alignment: .bottomTrailing) {
                    SingButton(ink: parts.ink).padding(.trailing, parts.alone ? -6 : 18).padding(.bottom, 4).modifier(GivesWay(away: scroll.reading))
                }
            // Whose words these are.
            if !lyrics.source.isEmpty, !lyrics.lines.isEmpty {
                Text("Lyrics from \(lyrics.source)").font(.caption2).foregroundStyle(parts.soft.opacity(0.7)).accessibilityIdentifier("lyricsSource")
            }
        }
        .foregroundStyle(parts.ink)
        .padding(.bottom, scroll.reading ? -below : 0)
        .accessibilityElement(children: .contain).accessibilityIdentifier("insideLyrics")
        .task(id: model.uri) { await lyrics.load(model: model) }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false; scroll.reading = false }
    }
}

/// The list inside the player.
struct InsideList: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var library: Library
    let parts: QueueParts
    /// Not watched by the list: with thousands of songs it can't be made anew at every step.
    private let scroll: QueueScroll
    @AppStorage(Crossfade.key) private var crossfade = 0
    /// The length picked last, so off and on again brings it back.
    @AppStorage("crossfadeLast") private var lastFade = 4
    @ScaledMetric(relativeTo: .body) private var row: CGFloat = 57
    @ScaledMetric(relativeTo: .headline) private var heading: CGFloat = 52
    private static let here = "now"
    private var edge: CGFloat { parts.alone ? 0 : 24 }

    init(parts: QueueParts) { self.parts = parts; scroll = parts.scroll }

    private var past: [Track] { model.heard.before(model.uri) }
    /// Beside the cover the page is low: the three pills stand in the heading's
    /// own line, so more songs show.
    private var sizes: QueueSizes { QueueSizes(row: parts.alone ? min(row, 52) : row, now: parts.alone ? 1 : 88, modes: parts.alone ? 1 : theme.ruledRow ? 6 : 54, heading: heading, heard: past.count, queued: model.userQueued) }

    var body: some View {
        GeometryReader { room in
            ScrollViewReader { list in
                songs(high: room.size.height)
                    .mask { QueueFade(scroll: scroll) }
                    .overlay(alignment: .top) { QueuePinned(scroll: scroll) { pinned($0) } }
                    .clipped()
                    .onAppear {
                        model.seedHeard(library.recent)
                        scroll.sizes = sizes
                        list.scrollTo(Self.here, anchor: .top)
                        // Once more when the rows above are in.
                        DispatchQueue.main.async { list.scrollTo(Self.here, anchor: .top) }
                    }
                    .onChange(of: sizes) { _, now in
                        let home = scroll.home
                        scroll.sizes = now
                        // The next song: it takes the top again, if you were there.
                        if home { DispatchQueue.main.async { withAnimation(.snappy(duration: 0.35)) { list.scrollTo(Self.here, anchor: .top) } } }
                    }
            }
        }
    }

    private func songs(high: CGFloat) -> some View {
        let first = model.index + 1, rest = first + model.userQueued
        let s = sizes
        let after = max(0, model.queue.count - rest)
        let below = s.now + s.modes + CGFloat((model.userQueued > 0 ? 1 : 0) + (after > 0 || model.userQueued == 0 ? 1 : 0)) * s.heading
            + CGFloat(model.userQueued + after) * s.row
        return List {
            Group {
                if !past.isEmpty {
                    QueueUnpinned(scroll: scroll, away: \.history) { history }
                    ForEach(Array(past.enumerated()), id: \.offset) { pair in
                        Button { model.playAgain(pair.element) } label: { song(pair.element) }
                            .buttonStyle(CleanTapStyle(pressedOpacity: 1))
                            .accessibilityHint("Plays it again")
                            .frame(height: s.row).padding(.horizontal, edge)
                            .id("heard\(pair.offset)")
                    }
                }
                Group { if parts.alone { Color.clear } else { InsideNow(parts: parts) } }.frame(height: s.now).padding(.horizontal, edge).background { QueueSpy(scroll: scroll) }.id(Self.here)
                QueueUnpinned(scroll: scroll, away: \.songs) { modesRow }
                if model.userQueued > 0 {
                    QueueUnpinned(scroll: scroll, away: \.songs) { headingRow(second: false, first: true) }
                    ForEach(model.coming(yours: true)) { coming($0.track, at: $0.at, high: s.row) }
                        .onMove { from, to in model.moveQueue(from: IndexSet(from.map { $0 + first }), to: to + first) }
                        .onDelete { model.removeFromQueue(at: IndexSet($0.map { $0 + first })) }
                }
                if after > 0 || model.userQueued == 0 {
                    let alone = model.userQueued == 0
                    QueueUnpinned(scroll: scroll, away: { $0.songs && ($0.second || alone) }) { headingRow(second: true, first: alone) }
                }
                ForEach(model.coming(yours: false)) { coming($0.track, at: $0.at, high: s.row) }
                    .onMove { from, to in model.moveQueue(from: IndexSet(from.map { $0 + rest }), to: to + rest) }
                    .onDelete { model.removeFromQueue(at: IndexSet($0.map { $0 + rest })) }
                // So a short queue still opens with the song playing at the top,
                // and the last song can come clear of the fade.
                Color.clear.frame(height: max(40, high - below))
            }
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
        }
        .listStyle(.plain)
        .environment(\.defaultMinListRowHeight, 1)
        .environment(\.rowGround, .clear)
        .scrollContentBackground(.hidden)
        .contentMargins(.vertical, 0, for: .scrollContent)
        .accessibilityIdentifier("insideSongs")
    }

    private func song(_ track: Track) -> some View { TrackRow(track: track, swipes: false, plain: (parts.ink, parts.soft)) }

    private func coming(_ track: Track, at place: Int, high: CGFloat) -> some View {
        HStack(spacing: 4) {
            Button { model.jump(to: place) } label: { song(track) }.buttonStyle(CleanTapStyle(pressedOpacity: 1))
            DragHandle(color: parts.soft.opacity(0.6)) { model.nudgeQueue(at: place, by: $0) }
        }
        .frame(height: high).padding(.horizontal, edge)
    }

    @ViewBuilder private var modesRow: some View {
        if beside { Color.clear.frame(height: sizes.modes) } else { modes.padding(.horizontal, edge).frame(height: sizes.modes) }
    }

    /// They stand beside the first heading: on a low page, and where there is only one.
    private var beside: Bool { parts.alone || theme.ruledRow }

    /// Two have room for their names; three don't.
    private var named: Bool { (theme.markRow || theme.ruledRow) && !parts.alone }

    private var modes: some View {
        HStack(spacing: parts.alone ? 6 : 12) {
            // On some themes it is beside the buttons under this list already.
            if !(theme.markRow || theme.ruledRow) || parts.alone {
                mode("Shuffle", "shuffle", on: model.shuffle, value: model.shuffle ? "On" : "Off", id: "queueShuffle") { model.toggleShuffle() }
            }
            if !theme.ruledRow || parts.alone { mode("Repeat", model.repeatMode == 2 ? "repeat.1" : "repeat", on: model.repeatMode != 0, value: ["Off", "All", "One"][model.repeatMode], id: "queueRepeat") { model.cycleRepeat() } }
            mode("Crossfade", "circle.lefthalf.filled.righthalf.striped.horizontal", on: crossfade != 0, value: Crossfade.name(crossfade), id: "queueCrossfade") {
                if crossfade != 0 { lastFade = crossfade; crossfade = 0 } else { crossfade = max(2, lastFade) }
                // The one of the three whose picture not everyone knows, where it has no name.
                if !named { model.say(crossfade == 0 ? "Crossfade off" : "Crossfade on · \(Crossfade.name(crossfade))") }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func mode(_ title: String, _ symbol: String, on: Bool, value: String, id: String, _ action: @escaping () -> Void) -> some View {
        Button { Haptics.tick(); action() } label: {
            HStack(spacing: 7) {
                Image(systemName: symbol).font(.body.weight(.semibold))
                if named { Text(title).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7) }
            }
                .padding(.horizontal, named ? 8 : 0)
                .foregroundStyle(on ? (parts.ink == .white ? Color.black.opacity(0.75) : .white) : parts.ink)
                .frame(maxWidth: .infinity).frame(height: 38)
                .background(on ? parts.soft.opacity(0.85) : parts.ink.opacity(0.12), in: Capsule())
                .frame(height: 44).contentShape(Rectangle())
        }
        // Of its own, or a list row fires all three.
        .buttonStyle(CleanTapStyle())
        .accessibilityLabel(title).accessibilityValue(value).accessibilityIdentifier(id)
    }

    /// `first`: the one at the top, which has the pills beside it on a low page.
    private func headingRow(second: Bool, first: Bool) -> some View {
        HStack(spacing: 10) {
            headingWords(second: second)
            if first, beside { modes.frame(width: parts.alone ? 150 : 134) }
        }
        .padding(.horizontal, edge)
        .frame(height: sizes.heading)
    }

    private func headingWords(second: Bool) -> some View {
        let yours = !second && model.userQueued > 0
        return VStack(alignment: .leading, spacing: 1) {
            Text(yours ? "Queued by you" : "Continue playing").font(.headline).foregroundStyle(parts.ink)
            if yours || !model.playingFrom.isEmpty {
                Text(yours ? "Plays first" : "From \(model.playingFrom)").font(.footnote).foregroundStyle(parts.soft.opacity(0.85))
            }
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
    }

    private var history: some View {
        HStack {
            Text("History").font(.headline).foregroundStyle(parts.ink).accessibilityAddTraits(.isHeader)
            Spacer()
            Button { model.clearHeard() } label: { Text("Clear").font(.subheadline).foregroundStyle(parts.soft).hitTarget() }
                .buttonStyle(CleanTapStyle()).accessibilityLabel("Clear history").accessibilityIdentifier("clearHistory")
        }
        .padding(.horizontal, edge)
        .frame(height: sizes.historyHead)
    }

    /// The same rows again, over the songs, in the very place they'd reach.
    @ViewBuilder private func pinned(_ pin: QueuePin) -> some View {
        if pin.songs {
            VStack(spacing: 0) {
                modesRow
                headingRow(second: pin.second || model.userQueued == 0, first: true)
            }
            .background { Color.clear.contentShape(Rectangle()).onTapGesture {} }
        } else if pin.history {
            history.background { Color.clear.contentShape(Rectangle()).onTapGesture {} }
                .offset(y: -pin.push)
        }
    }
}
