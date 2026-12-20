import SwiftUI

struct LyricLine: Identifiable {
    let id: Int
    let ms: Double?
    let text: String
}

/// Finds the song's lyrics at LRCLIB: synced when it has them, plain if not.
@MainActor
final class LyricsStore: ObservableObject {
    @Published var lines: [LyricLine] = []
    @Published var synced = false
    @Published var loading = false
    private var loadedFor = ""

    private static var cache: [String: Fetched] = [:]

    struct Fetched {
        var lines: [LyricLine]
        var synced: Bool
    }

    func load(model: AppModel) async {
        let uri = model.uri
        guard !uri.isEmpty, uri != loadedFor else { return }
        // The song's details arrive a moment after its link.
        try? await Task.sleep(nanoseconds: 400_000_000)
        guard uri == model.uri, !model.title.isEmpty else { return }
        let query = LyricsLookup.Query(title: model.title, artist: model.artist, album: model.albumName, durationMs: model.durationMs)
        loadedFor = uri
        loading = true
        lines = []
        synced = false
        defer { loading = false }
        let key = "\(query.title)|\(query.artist)|\(Int(query.durationMs / 1000))"
        if let hit = Self.cache[key] {
            lines = hit.lines; synced = hit.synced
            return
        }
        guard let record = await LyricsLookup.find(query), uri == model.uri else {
            // A failed lookup is tried again next time the screen opens.
            if uri == model.uri { loadedFor = "" }
            return
        }
        if let text = record.synced, case let parsed = Self.parseSynced(text), !parsed.isEmpty {
            lines = parsed; synced = true
        } else if let text = record.plain {
            lines = text.split(separator: "\n", omittingEmptySubsequences: false).enumerated().map {
                LyricLine(id: $0.offset, ms: nil, text: String($0.element).trimmingCharacters(in: .whitespaces))
            }
            synced = false
        }
        Self.cache[key] = Fetched(lines: lines, synced: synced)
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
    @StateObject private var lyrics = LyricsStore()

    var body: some View {
        let base = (theme.tintsFromCover ? model.tint : nil) ?? theme.tile
        VStack(spacing: 0) {
            HStack {
                Button { dismiss() } label: { Image(systemName: "chevron.down").font(.title3.weight(.semibold)).frame(width: 44, height: 44) }
                Spacer()
                VStack(spacing: 1) {
                    Text(model.title).font(.footnote.weight(.bold)).lineLimit(1)
                    Text(model.artist).font(.caption).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                }
                Spacer()
                Color.clear.frame(width: 44, height: 44)
            }
            .padding(.horizontal, 12)
            LyricsBody(lyrics: lyrics, clock: model.clock)
            ScrubBar(clock: model.clock).padding(.horizontal, 24)
            HStack {
                Button { model.previous() } label: { Image(systemName: "backward.fill") }
                Spacer()
                Button { model.togglePause() } label: {
                    Image(systemName: model.playing ? "pause.fill" : "play.fill")
                        .font(.system(size: 30)).foregroundStyle(.black)
                        .frame(width: 64, height: 64).background(.white, in: Circle())
                }
                Spacer()
                Button { model.next() } label: { Image(systemName: "forward.fill") }
                    .disabled(!model.canNext)
            }
            .font(.title).buttonStyle(.plain)
            .padding(.horizontal, 48).padding(.vertical, 12)
        }
        .foregroundStyle(.white)
        .background(base.ignoresSafeArea())
        .task(id: model.uri) { await lyrics.load(model: model) }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }
}

struct LineMidKey: PreferenceKey {
    static var defaultValue: [Int: CGFloat] = [:]
    static func reduce(value: inout [Int: CGFloat], nextValue: () -> [Int: CGFloat]) {
        value.merge(nextValue()) { _, new in new }
    }
}

/// Synced lyrics that glide: the line being sung eases to a fixed spot and
/// the others slide along with it, like Spotify. Drag to look around; it
/// glides back a few seconds after you let go.
struct GlideLyrics: View {
    @ObservedObject var lyrics: LyricsStore
    @ObservedObject var clock: PlaybackClock
    var fontSize: CGFloat
    var spacing: CGFloat
    /// How far down the view the current line's middle rests (0 to 1).
    var anchor: CGFloat
    var interactive = true
    var onTap: ((LyricLine) -> Void)?

    @State private var mids: [Int: CGFloat] = [:]
    @State private var manual: CGFloat = 0
    @State private var manualBase: CGFloat = 0
    @State private var settle: Task<Void, Never>?

    var body: some View {
        let now = lyrics.current(at: clock.ms)
        GeometryReader { geo in
            let focus = now ?? 0
            let rest = geo.size.height * anchor - (mids[focus] ?? 0)
            VStack(alignment: .leading, spacing: spacing) {
                ForEach(lyrics.lines) { line in
                    Text(line.text.isEmpty ? "♪" : line.text)
                        .font(.system(size: fontSize, weight: .bold))
                        .foregroundStyle(.white.opacity(line.id == now ? 1 : 0.45))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            GeometryReader { proxy in
                                Color.clear.preference(key: LineMidKey.self, value: [line.id: proxy.frame(in: .named("lyricsContent")).midY])
                            }
                        )
                        .onTapGesture {
                            guard let onTap else { return }
                            onTap(line)
                            returnToCurrent()
                        }
                }
            }
            .padding(.horizontal, interactive ? 24 : 0)
            .frame(width: geo.size.width, alignment: .topLeading)
            .coordinateSpace(name: "lyricsContent")
            .onPreferenceChange(LineMidKey.self) { mids = $0 }
            .offset(y: rest + manual)
            .animation(.easeInOut(duration: 0.65), value: now)
            .gesture(drag, including: interactive ? .all : .none)
        }
        .clipped()
        .mask(
            LinearGradient(stops: [
                .init(color: .clear, location: 0),
                .init(color: .black, location: 0.10),
                .init(color: .black, location: 0.88),
                .init(color: .clear, location: 1),
            ], startPoint: .top, endPoint: .bottom)
        )
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { value in
                settle?.cancel()
                manual = manualBase + value.translation.height
            }
            .onEnded { _ in
                manualBase = manual
                returnToCurrent(after: 3)
            }
    }

    private func returnToCurrent(after seconds: Double = 0.4) {
        settle?.cancel()
        settle = Task {
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.6)) { manual = 0; manualBase = 0 }
        }
    }
}

struct LyricsBody: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var lyrics: LyricsStore
    @ObservedObject var clock: PlaybackClock

    var body: some View {
        if lyrics.loading {
            Text("Looking for lyrics…").padding(40)
            Spacer()
        } else if lyrics.lines.isEmpty {
            Text("No lyrics found for this song.").padding(40)
            Spacer()
        } else if lyrics.synced {
            GlideLyrics(lyrics: lyrics, clock: clock, fontSize: 30, spacing: 24, anchor: 0.3) { line in
                if let ms = line.ms { model.seek(toMs: ms) }
            }
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    ForEach(lyrics.lines) { line in
                        Text(line.text).font(.system(size: 26, weight: .bold)).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.horizontal, 24).padding(.vertical, 20)
            }
        }
    }
}
