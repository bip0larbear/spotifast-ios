import SwiftUI

/// Picks lines of the lyrics and shares them as a picture with the cover,
/// the song and the artist.
struct LyricsShareView: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: AppModel
    let lines: [LyricLine]
    let base: Color
    @State private var picked: ClosedRange<Int>
    @State private var cover: UIImage?
    @State private var picture: UIImage?

    /// As many as still read well on one picture.
    static let most = 5

    init(lines: [LyricLine], current: Int?, base: Color) {
        self.lines = lines.filter { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }
        self.base = base
        let at = self.lines.lastIndex { $0.id <= current ?? 0 } ?? 0
        _picked = State(initialValue: at...at)
    }

    /// Lines next to each other: a tap beside them adds, on an end one takes
    /// it off, anywhere else starts again there.
    static func tap(_ line: Int, in range: ClosedRange<Int>) -> ClosedRange<Int> {
        if range.count < most, line == range.lowerBound - 1 { return line...range.upperBound }
        if range.count < most, line == range.upperBound + 1 { return range.lowerBound...line }
        if range.count > 1, line == range.lowerBound { return (line + 1)...range.upperBound }
        if range.count > 1, line == range.upperBound { return range.lowerBound...(line - 1) }
        return line...line
    }

    private var words: [String] { lines.indices.contains(picked.upperBound) ? lines[picked].map(\.text) : [] }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                LyricsCard(words: words, title: model.title, artist: model.artist, cover: cover, base: base)
                    .frame(width: 300)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .padding(.vertical, 16)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("lyricsCard")
                ScrollViewReader { reader in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(lines.indices, id: \.self) { i in
                                let on = picked.contains(i)
                                Button { Haptics.tick(); picked = Self.tap(i, in: picked) } label: {
                                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                                        Image(systemName: on ? "checkmark.circle.fill" : "circle").accessibilityHidden(true)
                                            .foregroundStyle(on ? theme.switchOn : theme.dim)
                                        Text(lines[i].text).foregroundStyle(on ? theme.text : theme.dim)
                                            .multilineTextAlignment(.leading)
                                        Spacer(minLength: 0)
                                    }
                                    .font(.body.weight(.semibold))
                                    .padding(.horizontal, 20).padding(.vertical, 10)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(CleanTapStyle())
                                .accessibilityAddTraits(on ? .isSelected : [])
                                .accessibilityIdentifier("lyric-\(i)")
                                .id(i)
                            }
                        }
                    }
                    .onAppear { reader.scrollTo(picked.lowerBound, anchor: .center) }
                }
            }
            .background(theme.background.ignoresSafeArea())
            .navigationTitle("Share lyrics")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { BarButton("Cancel") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    if let picture {
                        ShareLink(item: Image(uiImage: picture), preview: SharePreview(model.title, image: Image(uiImage: picture))) { Text("Share").bold() }
                            .accessibilityIdentifier("shareLyricsPicture")
                    }
                }
            }
        }
        .tint(theme.text)
        .task {
            if let url = model.coverUrl { cover = await CoverCache.image(url, pixels: 384) }
            draw()
        }
        .onChange(of: picked) { _, _ in draw() }
    }

    private func draw() {
        let renderer = ImageRenderer(content: LyricsCard(words: words, title: model.title, artist: model.artist, cover: cover, base: base).frame(width: 360))
        renderer.scale = 3
        picture = renderer.uiImage
    }
}

struct LyricsCard: View {
    let words: [String]
    let title: String
    let artist: String
    let cover: UIImage?
    let base: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 10) {
                Group {
                    if let cover { Image(uiImage: cover).resizable().scaledToFill() }
                    else { Color.white.opacity(0.2).overlay(Image(systemName: "music.note")) }
                }
                .frame(width: 44, height: 44).clipShape(RoundedRectangle(cornerRadius: 5))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 14, weight: .bold)).lineLimit(1)
                    Text(artist).font(.system(size: 12)).opacity(0.75).lineLimit(1)
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(words.enumerated()), id: \.offset) {
                    Text($0.element).font(.system(size: 21, weight: .bold)).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .foregroundStyle(.white)
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(base)
        .background(.black)
    }
}
