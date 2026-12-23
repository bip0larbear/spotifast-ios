import SwiftUI

/// The page's place in the navigation.
struct TopMusicLink: Hashable {}

/// How far back Spotify's lists of what you play most look.
enum TopSpan: String, CaseIterable, Identifiable {
    case month = "short_term", halfYear = "medium_term", year = "long_term"
    var id: String { rawValue }
    var name: String {
        switch self {
        case .month: "4 weeks"
        case .halfYear: "6 months"
        case .year: "1 year"
        }
    }
}

/// The songs and artists you play most, as Spotify counts them on all your
/// devices. Spotify asks for one more OK for this, only when you open it.
struct TopMusicView: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var api: SpotifyAPI
    @EnvironmentObject private var auth: SpotifyAuth
    @State private var span = TopSpan.month
    @State private var artistsShown = false
    @State private var songs: [TopSpan: [Track]] = [:]
    @State private var artists: [TopSpan: [MusicItem]] = [:]
    @State private var problem: String?
    @State private var tries = 0

    private var loaded: Bool { artistsShown ? artists[span] != nil : songs[span] != nil }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if !auth.canSeeTop {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Spotify keeps count of what you play most and needs your OK to show it here.")
                            .font(.subheadline).foregroundStyle(theme.dim)
                        Button("Connect again") { Task { if let id = auth.clientId { await auth.connect(clientId: id) } } }
                            .font(.body.weight(.semibold)).foregroundStyle(theme.switchOn)
                            .accessibilityIdentifier("reconnectTop")
                    }
                    .padding(16)
                } else {
                    Picker("Time", selection: $span) { ForEach(TopSpan.allCases) { Text($0.name).tag($0) } }
                        .pickerStyle(.segmented)
                        .padding(.horizontal, 16).padding(.vertical, 8)
                        .accessibilityIdentifier("topSpan")
                    HStack(spacing: 8) {
                        Chip(title: "Songs", on: !artistsShown) { artistsShown = false }
                        Chip(title: "Artists", on: artistsShown) { artistsShown = true }.accessibilityIdentifier("topArtists")
                    }
                    .padding(.horizontal, 16).padding(.bottom, 8)
                    if !loaded, let problem {
                        Notice(text: problem) { tries += 1 }
                    } else if !loaded {
                        LoadingNotice { tries += 1 }
                    } else if artistsShown {
                        if artists[span]?.isEmpty == true { nothing }
                        ForEach(Array((artists[span] ?? []).enumerated()), id: \.element.id) { n, artist in
                            NavigationLink(value: artist) {
                                HStack(spacing: 12) {
                                    place(n)
                                    ItemCover(item: artist, radius: 4).frame(width: 52, height: 52)
                                    Text(artist.name).font(.body.weight(.semibold)).foregroundStyle(theme.text).lineLimit(1)
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 16).padding(.vertical, 6)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(CleanTapStyle())
                            .itemMenu(artist)
                        }
                    } else {
                        let list = songs[span] ?? []
                        if list.isEmpty { nothing }
                        ForEach(Array(list.enumerated()), id: \.element.uri) { n, track in
                            Button { model.play(tracks: list, start: n, shuffled: model.shuffle, from: "Your top songs") } label: {
                                HStack(spacing: 12) { place(n); TrackRow(track: track) }
                                    .padding(.horizontal, 16).padding(.vertical, theme.rows.gap)
                                    .modifier(Striped(row: n))
                            }
                            .buttonStyle(CleanTapStyle())
                        }
                    }
                }
            }
            BarSpacer()
        }
        .background(theme.background)
        .navigationTitle("What you play most")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: "\(span.rawValue) \(artistsShown) \(tries) \(auth.canSeeTop)") { await load() }
    }

    private var nothing: some View { Notice(text: "Spotify has nothing here yet. Play some music and look again in a day or two.") }

    private func place(_ n: Int) -> some View {
        Text("\(n + 1)").font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(theme.dim).frame(width: 26)
    }

    private func load() async {
        guard auth.canSeeTop, !loaded else { return }
        problem = nil
        do {
            if artistsShown { artists[span] = try await api.topArtists(span) } else { songs[span] = try await api.topSongs(span) }
        } catch {
            if !Task.isCancelled { problem = AppModel.plain(error) }
        }
    }
}
