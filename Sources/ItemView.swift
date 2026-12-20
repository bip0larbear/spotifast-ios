import SwiftUI

/// A playlist, album, artist or Liked Songs: cover, Play and Shuffle, the songs.
struct ItemView: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var api: SpotifyAPI
    let item: MusicItem
    @State private var tracks: [Track] = []
    @State private var loading = true
    @State private var error: String?
    @State private var filter = ""

    private var shown: [Track] {
        let q = filter.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return tracks }
        return tracks.filter { $0.name.lowercased().contains(q) || $0.artists.lowercased().contains(q) }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                ItemCover(item: item, radius: item.kind == .artist ? 1000 : 6)
                    .frame(width: 220, height: 220)
                    .padding(.top, 8)
                Text(item.name).font(.title2.weight(.bold)).multilineTextAlignment(.center).padding(.top, 14).padding(.horizontal, 24)
                Text(item.subtitle).font(.subheadline).foregroundStyle(theme.dim).padding(.top, 2)
                HStack(spacing: 12) {
                    Button { model.play(tracks: tracks, start: 0, from: item.name, source: item) } label: {
                        Label("Play", systemImage: "play.fill").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent).tint(theme.switchOn).foregroundStyle(.black)
                    Button { model.play(tracks: tracks, start: Int.random(in: 0..<max(1, tracks.count)), shuffled: true, from: item.name, source: item) } label: {
                        Label("Shuffle", systemImage: "shuffle").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered).tint(theme.text)
                }
                .controlSize(.large)
                .disabled(tracks.isEmpty)
                .padding(16)
                if loading {
                    ProgressView().padding(32)
                } else if let error {
                    Notice(text: error) { Task { await load() } }
                } else if tracks.isEmpty {
                    Notice(text: "No songs here.")
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(shown.enumerated()), id: \.offset) { offset, track in
                            Button { model.play(tracks: shown, start: offset, from: item.name, source: item) } label: {
                                TrackRow(track: track, showCover: item.kind != .album)
                                    .padding(.horizontal, 16).padding(.vertical, 6)
                            }
                            .buttonStyle(PressRowStyle())
                        }
                    }
                }
            }
        }
        .background(theme.background)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .searchable(text: $filter, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "Find in \(item.kind == .album ? "album" : "playlist")")
    }

    private func load() async {
        loading = true
        error = nil
        defer { loading = false }
        do {
            switch item.kind {
            case .liked: tracks = try await api.likedSongs()
            case .playlist: tracks = try await api.playlistTracks(id: item.id)
            case .album: tracks = try await api.albumTracks(item)
            case .artist: tracks = try await api.artistTracks(item.name)
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}
