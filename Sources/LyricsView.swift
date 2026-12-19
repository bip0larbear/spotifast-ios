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

    func load(model: AppModel) async {
        let uri = model.uri
        guard !uri.isEmpty, uri != loadedFor else { return }
        // The song's details arrive a moment after its link.
        try? await Task.sleep(nanoseconds: 400_000_000)
        let title = model.title, artist = model.artist, album = model.albumName
        let seconds = Int((model.durationMs / 1000).rounded())
        guard !title.isEmpty else { return }
        loadedFor = uri
        loading = true
        lines = []
        defer { loading = false }
        var parts = URLComponents(string: "https://lrclib.net/api/get")!
        parts.queryItems = [
            URLQueryItem(name: "track_name", value: title),
            URLQueryItem(name: "artist_name", value: artist.components(separatedBy: ", ").first ?? artist),
            URLQueryItem(name: "album_name", value: album),
            URLQueryItem(name: "duration", value: String(seconds)),
        ]
        guard let url = parts.url else { return }
        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        request.setValue("Spotifast iPhone", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              uri == model.uri else { return }
        let json = Json.parse(data)
        if let text = json["syncedLyrics"] as? String, !text.isEmpty {
            lines = Self.parseSynced(text)
            synced = true
        } else if let text = json["plainLyrics"] as? String, !text.isEmpty {
            lines = text.split(separator: "\n", omittingEmptySubsequences: false).enumerated().map {
                LyricLine(id: $0.offset, ms: nil, text: String($0.element))
            }
            synced = false
        }
    }

    /// "[01:23.45] words" lines.
    static func parseSynced(_ text: String) -> [LyricLine] {
        var out: [LyricLine] = []
        for raw in text.split(separator: "\n") {
            guard raw.hasPrefix("["), let close = raw.firstIndex(of: "]") else { continue }
            let stamp = raw[raw.index(after: raw.startIndex)..<close]
            let pieces = stamp.split(separator: ":")
            guard pieces.count == 2, let minutes = Double(pieces[0]), let seconds = Double(pieces[1]) else { continue }
            let words = raw[raw.index(after: close)...].trimmingCharacters(in: .whitespaces)
            out.append(LyricLine(id: out.count, ms: (minutes * 60 + seconds) * 1000, text: words))
        }
        return out
    }

    /// The line being sung at `ms`.
    func current(at ms: Double) -> Int? {
        guard synced else { return nil }
        var found: Int?
        for line in lines { if let t = line.ms, t <= ms + 150 { found = line.id } else { break } }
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
    }
}

struct LyricsBody: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var lyrics: LyricsStore
    @ObservedObject var clock: PlaybackClock

    var body: some View {
        let now = lyrics.current(at: clock.ms)
        ScrollViewReader { proxy in
            ScrollView {
                if lyrics.loading {
                    Text("Looking for lyrics…").padding(40)
                } else if lyrics.lines.isEmpty {
                    Text("No lyrics found for this song.").padding(40)
                } else {
                    LazyVStack(alignment: .leading, spacing: 22) {
                        ForEach(lyrics.lines) { line in
                            Text(line.text.isEmpty ? "♪" : line.text)
                                .font(.system(size: 30, weight: .bold))
                                .foregroundStyle(.white.opacity(lyrics.synced && line.id != now ? 0.6 : 1))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .id(line.id)
                                .onTapGesture { if let ms = line.ms { model.seek(toMs: ms) } }
                        }
                    }
                    .padding(.horizontal, 24).padding(.top, 20).padding(.bottom, 60)
                }
            }
            .onChange(of: now) { _, new in
                if let new { withAnimation(.easeInOut(duration: 0.4)) { proxy.scrollTo(new, anchor: .center) } }
            }
        }
    }
}
