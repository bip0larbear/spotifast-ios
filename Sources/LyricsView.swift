import SwiftUI

struct LyricLine: Identifiable, Codable {
    let id: Int
    let ms: Double?
    let text: String
}

/// Finds the song's lyrics at LRCLIB: synced when it has them, plain if not.
@MainActor
final class LyricsStore: ObservableObject {
    @Published var lines: [LyricLine] = [] { willSet { turn += 1; MemoryWatch.shared.step("\(newValue.count) lines of lyrics") } }
    @Published var synced = false
    @Published var loading = false
    private var loadedFor = ""
    /// The song being looked up now, so views asking at once share one lookup.
    private var loadingFor = ""

    /// One store for the whole app: the live line, the Lyrics card, the lane
    /// on the waveform and full-screen lyrics all read the same lines, so
    /// they always agree on which line is being sung. (Each view used to
    /// look its own lyrics up; one could get Spotify's timing and another
    /// LRCLIB's, a line or two apart.)
    static let shared = LyricsStore()

    /// Other words, another list: the old one's lines never turn into the new one's.
    private(set) var turn = 0
    /// Whether the lines here are this song's, not the one's before it.
    func isFor(_ uri: String) -> Bool { !uri.isEmpty && loadedFor == uri && !loading }

    private static var cache: [String: Fetched] = [:]

    struct Fetched: Codable {
        var lines: [LyricLine]
        var synced: Bool
        var source: String
        var savedAt = Date()
    }

    /// Where a song's lyrics are kept on the phone, so they work offline.
    private static func file(_ uri: String) -> URL {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("lyrics", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent(uri.replacingOccurrences(of: ":", with: "_") + ".json")
    }

    private static func stored(_ uri: String) -> Fetched? {
        guard let data = try? Data(contentsOf: file(uri)), let found = try? JSONDecoder().decode(Fetched.self, from: data) else { return nil }
        // Lyrics rarely change; a month is plenty.
        return Date().timeIntervalSince(found.savedAt) < 30 * 24 * 3600 ? found : nil
    }

    @Published var source = ""
    /// The song that turned out to have none, so far as anyone knows.
    var noneFor = ""

    func load(model: AppModel) async {
        let uri = model.uri
        guard !uri.isEmpty, uri != loadedFor, uri != loadingFor else { return }
        loadingFor = uri
        // Its own task: a view closing mid-lookup must not stop it for the
        // other views waiting on the same lines.
        await Task { @MainActor in await self.fetch(model: model, uri: uri) }.value
        if loadingFor == uri { loadingFor = "" }
    }

    /// Looks the words up afresh: a theme test asked for others, or ended.
    func reload(model: AppModel) {
        loadedFor = ""
        Task { await load(model: model) }
    }

    private func fetch(model: AppModel, uri: String) async {
        if let sample = TestMode.shared.lyrics ?? Sample.lyrics(for: uri) {
            // As a real song's: gone first, then all there at once.
            if Demo.on, ProcessInfo.processInfo.arguments.contains("-demoLate") {
                loading = true; lines = []; loadedFor = ""
                try? await Task.sleep(for: .milliseconds(250))
                guard uri == model.uri else { return }
            }
            lines = sample; synced = !sample.isEmpty; source = ""; loading = false
            loadedFor = uri
            return
        }
        // Show "loading" at once, not the old song's lyrics or "No lyrics found".
        loading = true
        lines = []
        // No longer the last song's: going back to it before this one's details
        // came found it "loaded" and stayed on "Looking for lyrics".
        loadedFor = ""
        // The song's details arrive a moment after its link: wait up to 3 seconds.
        for _ in 0..<12 {
            try? await Task.sleep(nanoseconds: 250_000_000)
            if Task.isCancelled || uri != model.uri { return }
            if !model.title.isEmpty { break }
        }
        guard uri == model.uri, !model.title.isEmpty else { loading = false; return }
        loadedFor = uri
        synced = false
        source = ""
        defer { loading = false }
        func show(_ found: Fetched) { lines = found.lines; synced = found.synced; source = found.source }
        if let hit = Self.cache[uri] ?? Self.stored(uri) { Self.cache[uri] = hit; show(hit); return }

        var found: Fetched?
        // 1. Spotify's own lyrics: timed to the exact recording.
        if let text = await model.spotifyLyrics(uri: uri, cover: model.coverUrl), let parsed = Self.parseSpotify(text) {
            found = Fetched(lines: parsed.lines, synced: parsed.synced, source: "Spotify")
        }
        // 2. LRCLIB, looked up the way the PC app does.
        if found == nil {
            let query = LyricsLookup.Query(title: model.title, artist: model.artist, album: model.albumName, durationMs: model.durationMs)
            if let record = await LyricsLookup.find(query) {
                if let text = record.synced, case let parsed = Self.parseSynced(text), !parsed.isEmpty {
                    found = Fetched(lines: parsed, synced: true, source: "LRCLIB")
                } else if let text = record.plain {
                    let plain = text.split(separator: "\n", omittingEmptySubsequences: false).enumerated().map {
                        LyricLine(id: $0.offset, ms: nil, text: String($0.element).trimmingCharacters(in: .whitespaces))
                    }
                    found = Fetched(lines: plain, synced: false, source: "LRCLIB")
                }
            }
        }
        guard uri == model.uri else { return }
        guard let found else {
            // Nothing yet: try again next time the screen opens.
            loadedFor = ""
            noneFor = uri
            return
        }
        noneFor = ""
        show(found)
        Self.cache[uri] = found
        if let data = try? JSONEncoder().encode(found) { try? data.write(to: Self.file(uri)) }
    }

    /// Spotify's `color-lyrics` answer.
    static func parseSpotify(_ text: String) -> (lines: [LyricLine], synced: Bool)? {
        guard let data = text.data(using: .utf8), let lyrics = Json.parse(data)["lyrics"] as? [String: Any],
              let raw = lyrics["lines"] as? [[String: Any]] else { return nil }
        let isSynced = (lyrics["syncType"] as? String) == "LINE_SYNCED"
        var out: [LyricLine] = []
        for entry in raw {
            let words = (entry["words"] as? String ?? "").trimmingCharacters(in: .whitespaces)
            if words.isEmpty || words == "\u{266A}" { continue }
            var ms: Double?
            if isSynced {
                if let s = entry["startTimeMs"] as? String { ms = Double(s) }
                else if let n = entry["startTimeMs"] as? NSNumber { ms = n.doubleValue }
            }
            out.append(LyricLine(id: out.count, ms: ms, text: words))
        }
        guard !out.isEmpty else { return nil }
        let synced = isSynced && out.allSatisfy { $0.ms != nil }
        return (out, synced)
    }

    /// "[01:23.45] words" lines. A line may carry several stamps; the result is in time order.
    static func parseSynced(_ text: String) -> [LyricLine] {
        var timed: [(Double, String)] = []
        for raw in text.split(whereSeparator: \.isNewline) {
            var rest = Substring(raw).drop(while: { $0 == " " || $0 == "\t" })
            var stamps: [Double] = []
            while rest.hasPrefix("["), let close = rest.firstIndex(of: "]") {
                let inner = rest[rest.index(after: rest.startIndex)..<close]
                let pieces = inner.split(separator: ":", maxSplits: 1)
                guard pieces.count == 2, let minutes = Double(pieces[0]),
                      let seconds = Double(pieces[1].replacingOccurrences(of: ":", with: ".")) else { break }
                stamps.append((minutes * 60 + seconds) * 1000)
                rest = rest[rest.index(after: close)...]
            }
            guard !stamps.isEmpty else { continue }
            let words = rest.trimmingCharacters(in: .whitespaces)
            for stamp in stamps { timed.append((stamp, words)) }
        }
        timed.sort { $0.0 < $1.0 }
        return timed.enumerated().map { LyricLine(id: $0.offset, ms: $0.element.0, text: $0.element.1) }
    }

    /// The line being sung at `ms`.
    func current(at ms: Double) -> Int? {
        guard synced else { return nil }
        var found: Int?
        for line in lines { if let t = line.ms, t <= ms { found = line.id } else { break } }
        return found
    }
}

struct LyricsView: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var lyrics = LyricsStore.shared
    /// How far the page is pulled down by a drag that started on the header.
    @State private var pull: CGFloat = 0
    @State private var closing = false
    @GestureState private var pulling = false
    @State private var sharing = false

    var body: some View {
        let base = (theme.tintsFromCover ? model.tint : nil) ?? theme.playerBase
        VStack(spacing: 0) {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "chevron.down").font(.title3.weight(.semibold))
                        .frame(width: 56, height: 56).contentShape(Rectangle())
                }
                .accessibilityIdentifier("closeLyrics")
                Spacer()
                LapsTogether { VStack(spacing: 1) {
                    SongLine(model.title, font: .footnote.weight(.bold))
                    SongLine(model.artist, font: .caption).foregroundStyle(.white.opacity(0.7))
                } }
                Spacer()
                Button { sharing = true } label: {
                    Image(systemName: "square.and.arrow.up").font(.title3.weight(.semibold))
                        .frame(width: 56, height: 56).contentShape(Rectangle())
                }
                .opacity(lyrics.lines.isEmpty ? 0 : 1)
                .disabled(lyrics.lines.isEmpty)
                .accessibilityLabel("Share lyrics")
                .accessibilityIdentifier("shareLyrics")
            }
            .padding(.horizontal, 8)
            // A tall band (well past the chevron) that belongs to closing, not
            // to the lyrics: taps and drags here never reach a lyric line.
            .frame(height: 76)
            .padding(.bottom, 8)
            // The whole header band is its own touch area, above the lyrics: a tap
            // there never reaches a lyric line, and pulling it down closes the page.
            .background(base)
            .contentShape(Rectangle())
            .highPriorityGesture(DragGesture(minimumDistance: 6, coordinateSpace: .global)
                .updating($pulling) { _, on, _ in on = true }
                .onChanged { pull = max(0, $0.translation.height) }
                .onEnded { value in
                    if value.translation.height > 90 || value.predictedEndTranslation.height > 220 { closing = true; dismiss() }
                    else { withAnimation(.spring(duration: 0.3)) { pull = 0 } }
                })
            // iOS took the touch over: the page goes back to its place.
            .onChange(of: pulling) { _, on in if !on, !closing, pull != 0 { withAnimation(.spring(duration: 0.3)) { pull = 0 } } }
            .zIndex(1)
            LyricsBody(lyrics: lyrics, clock: model.clock)
                .clipped()
                .contentShape(Rectangle())
                .overlay(alignment: .bottomTrailing) { SingButton().padding(.trailing, 18).padding(.bottom, 4) }
            // Whose words these are, as Spotify says under its own.
            if !lyrics.source.isEmpty, !lyrics.lines.isEmpty {
                Text("Lyrics from \(lyrics.source)").font(.caption2).foregroundStyle(.white.opacity(0.6))
                    .padding(.top, 6).accessibilityIdentifier("lyricsSource")
            }
            ScrubBar(clock: model.clock).padding(.horizontal, 24)
            HStack {
                Button { model.previous() } label: { Image(systemName: "backward.fill") }.accessibilityLabel("Previous")
                Spacer()
                Button { model.togglePause() } label: {
                    Group { if model.loading { ProgressView().tint(.black).scaleEffect(1.3) } else { Image(systemName: model.audible ? "pause.fill" : "play.fill") } }
                        .font(.system(size: 30)).foregroundStyle(.black)
                        .frame(width: 64, height: 64).background(.white, in: Circle())
                }
                .accessibilityLabel(model.audible ? "Pause" : "Play").accessibilityIdentifier("lyricsPlay")
                Spacer()
                Button { model.next() } label: { Image(systemName: "forward.fill") }.accessibilityLabel("Next")
                    .disabled(!model.canNext)
            }
            .font(.title).buttonStyle(CleanTapStyle(pressedOpacity: 1))
            .padding(.horizontal, 48).padding(.vertical, 12)
        }
        .foregroundStyle(.white)
        .background(base.ignoresSafeArea())
        .offset(y: pull)
        // While pulled down, Now Playing shows behind, not a white page.
        .presentationBackground(.clear)
        .sheet(isPresented: $sharing) { LyricsShareView(lines: lyrics.lines, current: lyrics.current(at: model.clock.ms), base: base).cleanTaps().overPlayer(theme) }
        .task(id: model.uri) { await lyrics.load(model: model) }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }
}

struct LineHeightKey: PreferenceKey {
    static var defaultValue: [Int: CGFloat] = [:]
    static func reduce(value: inout [Int: CGFloat], nextValue: () -> [Int: CGFloat]) {
        value.merge(nextValue()) { _, new in new }
    }
}

/// Synced lyrics that glide, like Spotify: every line has the same size and
/// weight, the sung line is only brighter, and one eased scroll keeps it at a
/// fixed spot. The scroll never goes backward unless the song was sought back.
/// Drag to look around; it returns by itself.
struct GlideLyrics: View {
    /// How far out of focus a line is, so many after the sung one. `clear`:
    /// the next one can be read in time to sing it.
    nonisolated static func blur(_ away: Int, clear: Bool) -> CGFloat {
        let steps = CGFloat(abs(away))
        if away == 0 { return 0 }
        return min(4, clear ? (away == 1 ? 0.25 : steps * 0.7) : 1.5 + steps * 0.7)
    }

    @ObservedObject var lyrics: LyricsStore
    @ObservedObject var clock: PlaybackClock
    @Environment(\.theme) private var theme
    var fontSize: CGFloat
    var spacing: CGFloat
    /// How far down the view the sung line's top rests (0 to 1).
    var anchor: CGFloat
    var interactive = true
    /// The other lines out of focus until you look around in them, and no
    /// button to come back: it does that by itself.
    var soft = false
    /// The other lines at this share of its size, which the page is measured without.
    var grows = false
    static let others: CGFloat = 0.72
    /// Told while you look around.
    var browsing: ((Bool) -> Void)? = nil
    /// Where the sung line rests, in points, in place of `anchor`.
    var rest: CGFloat? = nil
    var edges: (CGFloat, CGFloat) = (24, 24)
    @State private var looking = false
    /// Fade the top edge (off where the sung line sits at the very top).
    var fadeTop = true
    /// Lines to look ahead: 1 shows the next line first, when the sung one
    /// is already on screen elsewhere (the lyric lane over the waveform).
    var lead = 0
    var onTap: ((LyricLine) -> Void)?

    @State private var heights: [Int: CGFloat] = [:]
    /// The line the scroll is on. Only moves forward, except for a real seek.
    @State private var focus = 0
    @State private var backCheck: Task<Void, Never>?
    @State private var manual: CGFloat = 0
    @State private var manualBase: CGFloat = 0
    @GestureState private var touched = false
    @State private var settle: Task<Void, Never>?

    private let lift = Animation.easeInOut(duration: 0.4)

    var body: some View {
        let now = lyrics.current(at: clock.ms)
        GeometryReader { geo in
            let drawn = near(geo.size.height)
            VStack(alignment: .leading, spacing: spacing) {
                ForEach(lyrics.lines) { line in
                    if !drawn.contains(line.id) { Color.clear.frame(height: high(line.id)) } else {
                    Text(line.text.isEmpty ? "♪" : line.text)
                        .font(.system(size: fontSize, weight: .bold))
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .scaleEffect(grows && line.id != shownTop ? Self.others : 1, anchor: .topLeading)
                        .opacity(line.id == shownTop ? 1 : 0.4)
                        // Only those on the screen: a blur costs.
                        .blur(radius: !soft || looking || abs(line.id - shownTop) > 7 ? 0 : Self.blur(line.id - shownTop, clear: theme.coverEdges || grows))
                        .background(
                            GeometryReader { proxy in
                                Color.clear.preference(key: LineHeightKey.self, value: [line.id: proxy.size.height])
                            }
                        )
                        .onTapGesture {
                            guard let onTap, !TouchWatch.shared.moved else { return }
                            onTap(line)
                            returnToCurrent()
                        }
                    }
                }
            }
            .padding(.leading, interactive ? edges.0 : 0).padding(.trailing, interactive ? edges.1 : 0)
            .frame(width: geo.size.width, alignment: .topLeading)
            .onPreferenceChange(LineHeightKey.self) { heights.merge($0) { _, new in new } }
            .offset(y: (rest ?? geo.size.height * anchor) - top(of: shownTop) + held(manual, give: ScrollEnds.give))
            .animation(lift, value: shownTop)
            .animation(lift, value: manual)
            .gesture(drag, including: interactive ? .all : .none)
            // iOS took the touch over: the words still go back to the line being sung.
            .onChange(of: touched) { _, on in if !on, manual != manualBase { manual = held(manual); manualBase = manual; returnToCurrent(after: 3) } }
        }
        .clipped()
        .mask(
            LinearGradient(stops: [
                .init(color: fadeTop ? .clear : .black, location: 0),
                .init(color: .black, location: fadeTop ? 0.10 : 0),
                .init(color: .black, location: 0.88),
                .init(color: .clear, location: 1),
            ], startPoint: .top, endPoint: .bottom)
        )
        .overlay(alignment: .bottom) {
            if interactive, !soft, abs(manual) > 40 {
                Button { returnToCurrent(after: 0) } label: {
                    Text("Follow").font(.subheadline.weight(.bold)).lineLimit(1).fixedSize().foregroundStyle(.black)
                        .padding(.horizontal, 18).padding(.vertical, 8).background(.white, in: Capsule())
                }
                .padding(.bottom, 12)
            }
        }
        .onAppear { focus = now ?? 0 }
        .onChange(of: now) { _, new in follow(new) }
        .onChange(of: lyrics.lines.count) { _, _ in focus = now ?? 0 }
    }

    private var shownTop: Int { min(focus + lead, max(0, lyrics.lines.count - 1)) }

    /// Measured once it has been near; about right until then, and the same
    /// for the room kept as for the sums, so the sung line stands still.
    private func high(_ line: Int) -> CGFloat { heights[line] ?? fontSize * 1.3 }

    /// Where a line starts, counted from the top of the list.
    private func top(of line: Int) -> CGFloat {
        var y: CGFloat = 0
        for index in 0..<max(0, line) { y += high(index) + spacing }
        return y
    }

    /// The lines drawn: a screenful each way round the sung one and round the
    /// place looked at. Every line of a song at once, blurred, took so much
    /// memory at the next song that iOS closed the app.
    private func near(_ room: CGFloat) -> ClosedRange<Int> {
        if UIAccessibility.isVoiceOverRunning { return 0...max(0, lyrics.lines.count) }
        return Self.near(sung: shownTop, pulled: manual, step: fontSize * 1.3 + spacing, room: room, count: lyrics.lines.count) { heights[$0].map { $0 + spacing } }
    }

    nonisolated static func near(sung: Int, pulled: CGFloat, step: CGFloat, room: CGFloat, count: Int, high: (Int) -> CGFloat?) -> ClosedRange<Int> {
        var seen = sung, left = abs(pulled)
        let way = pulled > 0 ? -1 : 1
        while left > 0, (0..<count).contains(seen + way) { left -= max(1, high(seen) ?? step); seen += way }
        let more = Int((min(max(room, 0), 3000) / max(step, 1)).rounded(.up)) + 2
        return max(0, min(sung, seen) - more)...max(0, min(count, max(sung, seen) + more))
    }

    /// Moves the scroll forward at once. A step back has to hold for a moment
    /// first, so a glitch in the position can't send the list upward and back.
    private func follow(_ new: Int?) {
        guard let new else { return }
        backCheck?.cancel()
        if new >= focus {
            focus = new
            return
        }
        backCheck = Task {
            try? await Task.sleep(nanoseconds: 700_000_000)
            guard !Task.isCancelled, let again = lyrics.current(at: clock.ms), again < focus else { return }
            focus = again
        }
    }

    /// How far the words may be pulled: from the first line to the last, and
    /// the little give every page's end has. (They went on for ever, off the
    /// screen, both ways.)
    private func held(_ wanted: CGFloat, give: CGFloat = 0) -> CGFloat {
        Self.held(wanted, at: top(of: shownTop), last: top(of: lyrics.lines.count - 1), give: give)
    }

    nonisolated static func held(_ wanted: CGFloat, at line: CGFloat, last: CGFloat, give: CGFloat = 0) -> CGFloat {
        min(line + give, max(line - max(line, last) - give, wanted))
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 6)
            .updating($touched) { _, on, _ in on = true }
            .onChanged { value in
                settle?.cancel()
                look(true)
                var transaction = Transaction(animation: nil)
                transaction.disablesAnimations = true
                withTransaction(transaction) { manual = held(manualBase + value.translation.height, give: ScrollEnds.give) }
            }
            .onEnded { _ in
                manual = held(manual)
                manualBase = manual
                returnToCurrent(after: 3)
            }
    }

    private func returnToCurrent(after seconds: Double = 0.4) {
        settle?.cancel()
        settle = Task {
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            manual = 0
            manualBase = 0
            look(false)
        }
    }

    private func look(_ around: Bool) {
        guard looking != around else { return }
        withAnimation(.easeInOut(duration: 0.3)) { looking = around; browsing?(around) }
    }
}

struct LyricsBody: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var lyrics: LyricsStore
    @ObservedObject var clock: PlaybackClock
    /// How far down the line being sung rests (0 to 1).
    var anchor: CGFloat = 0.33
    var soft = false
    var rest: CGFloat? = nil
    var size: CGFloat = 30
    /// The line being sung stands bigger than the rest.
    var grows = false
    /// Beside the words, left and right.
    var edges: (CGFloat, CGFloat) = (24, 24)
    var browsing: ((Bool) -> Void)? = nil

    /// One view whatever it shows: as a sentence and a space, everything put on
    /// it by its page (the Sing button) was there twice.
    var body: some View {
        VStack(spacing: 0) { words }
            .onAppear { ResourceUse.open.insert(soft ? "soft lyrics" : "lyrics") }
            .onDisappear { ResourceUse.open.remove(soft ? "soft lyrics" : "lyrics") }
    }

    @ViewBuilder private var words: some View {
        if lyrics.loading {
            Text("Looking for lyrics…").padding(40)
            Spacer()
        } else if lyrics.lines.isEmpty {
            Text("No lyrics found for this song.").padding(40)
            Spacer()
        } else if lyrics.synced {
            GlideLyrics(lyrics: lyrics, clock: clock, fontSize: size, spacing: size * (grows ? 0.45 : 0.8), anchor: anchor, soft: soft, grows: grows, browsing: browsing, rest: rest, edges: edges) { line in
                if let ms = line.ms { model.seek(toMs: ms) }
            }
            .id(lyrics.turn)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    ForEach(lyrics.lines) { line in
                        Text(line.text).font(.system(size: min(26, size), weight: .bold)).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.leading, edges.0).padding(.trailing, edges.1).padding(.vertical, 20)
            }
        }
    }
}
