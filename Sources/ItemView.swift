import SwiftUI

/// A playlist, album, artist or Liked Songs: cover, Play and Shuffle, the songs.
struct ItemView: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var api: SpotifyAPI
    @ObservedObject private var loads = TrackLoads.shared
    let item: MusicItem
    /// Albums and artists load here; playlists and Liked Songs through `TrackLoads`.
    @State private var ownTracks: [Track] = []
    @State private var ownLoading = true
    @State private var ownError: String?
    @State private var filter = ""
    /// The artist's picture, fetched when the page was opened from a song.
    @State private var artistCover: String?

    private var shared: Bool { item.kind == .liked || item.kind == .playlist }
    private var key: String { TrackLoads.key(item) }
    private var tracks: [Track] { shared ? (loads.lists[key] ?? []) : ownTracks }
    private var loading: Bool { shared ? (loads.lists[key] == nil && (loads.loading.contains(key) || loads.errors[key] == nil)) : ownLoading }
    private var error: String? { shared ? loads.errors[key] : ownError }
    /// More of this page is still arriving: what you play now grows as it comes.
    private var loadingMore: Bool { shared && loads.isGrowing(item) }

    private var shown: [Track] {
        let q = filter.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return tracks }
        return tracks.filter { $0.name.lowercased().contains(q) || $0.artists.lowercased().contains(q) }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                ItemCover(item: headerItem, radius: item.kind == .artist ? 1000 : 6)
                    .frame(width: 220, height: 220)
                    .padding(.top, 8)
                Text(item.name).font(.title2.weight(.bold)).multilineTextAlignment(.center).padding(.top, 14).padding(.horizontal, 24)
                Text(item.subtitle).font(.subheadline).foregroundStyle(theme.dim).padding(.top, 2)
                HStack(spacing: 12) {
                    Button { model.play(tracks: tracks, start: 0, from: item.name, source: item, more: loadingMore) } label: {
                        Label("Play", systemImage: "play.fill").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent).tint(theme.switchOn).foregroundStyle(.black)
                    Button { model.play(tracks: tracks, start: Int.random(in: 0..<max(1, tracks.count)), shuffled: true, from: item.name, source: item, more: loadingMore) } label: {
                        Label("Shuffle", systemImage: "shuffle").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered).tint(theme.text)
                }
                .controlSize(.large)
                .disabled(tracks.isEmpty)
                .padding(16)
                if loading {
                    ProgressView().padding(32)
                } else if let error, tracks.isEmpty {
                    Notice(text: error) { Task { await load() } }
                } else if tracks.isEmpty {
                    Notice(text: "No songs here.")
                } else {
                    if let error {
                        // Part of the list came; say so, and offer to try again.
                        Button { Task { await load() } } label: {
                            Label("Not every song loaded. Tap to try again.", systemImage: "arrow.clockwise")
                                .font(.footnote).foregroundStyle(theme.dim)
                        }
                        .padding(.bottom, 8)
                        .accessibilityHint(error)
                    } else if loadingMore {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("\(tracks.count) songs so far…").font(.footnote).foregroundStyle(theme.dim)
                        }
                        .padding(.bottom, 8)
                    }
                    LazyVStack(spacing: 0) {
                        // Keyed by song (and which copy of it), so filtering doesn't move a
                        // row's swipe or menu onto another song.
                        ForEach(Self.keyed(shown), id: \.key) { offset, track, _ in
                            Button { model.play(tracks: shown, start: offset, shuffled: model.shuffle, from: item.name, source: item, more: loadingMore && filter.isEmpty) } label: {
                                TrackRow(track: track, showCover: item.kind != .album)
                                    .padding(.horizontal, 16).padding(.vertical, 6)
                            }
                            .buttonStyle(PressRowStyle())
                        }
                    }
                }
                if item.kind == .artist { DiscographyView(artistId: item.id) }
            }
        }
        .background(theme.background)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .searchable(text: $filter, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "Find in \(item.kind == .album ? "album" : "playlist")")
    }

    private var headerItem: MusicItem {
        guard item.cover == nil, let artistCover else { return item }
        return MusicItem(id: item.id, kind: item.kind, name: item.name, subtitle: item.subtitle, cover: artistCover)
    }

    private static func keyed(_ list: [Track]) -> [(offset: Int, track: Track, key: String)] {
        var seen: [String: Int] = [:]
        return list.enumerated().map { offset, track in
            let n = seen[track.uri, default: 0]
            seen[track.uri] = n + 1
            return (offset, track, "\(track.uri)#\(n)")
        }
    }

    private func load() async {
        if item.kind == .artist, item.cover == nil, artistCover == nil {
            artistCover = (try? await api.artistInfo(id: item.id))?.cover
        }
        if shared {
            loads.load(item, api: api)
            return
        }
        ownLoading = true
        ownError = nil
        defer { ownLoading = false }
        do {
            ownTracks = item.kind == .album ? try await api.albumTracks(item) : try await api.artistTracks(item.name)
        } catch {
            ownError = error.localizedDescription
        }
    }
}

/// An artist's releases, narrowed by kind, like the PC app's discography.
struct DiscographyView: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var api: SpotifyAPI
    let artistId: String
    @State private var kind = "Albums"
    @State private var albums: [MusicItem] = []
    @State private var loading = true
    @State private var error: String?

    private static let groups = ["Albums": "album", "Singles & EPs": "single", "Compilations": "compilation", "Appears on": "appears_on"]
    private static let order = ["Albums", "Singles & EPs", "Compilations", "Appears on"]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Discography").font(.title3.weight(.bold)).padding(.horizontal, 16).padding(.top, 20).padding(.bottom, 8)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Self.order, id: \.self) { name in
                        Chip(title: name, on: kind == name) { kind = name }
                    }
                }
                .padding(.horizontal, 16)
            }
            if loading {
                ProgressView().frame(maxWidth: .infinity).padding(24)
            } else if let error {
                Notice(text: error) { Task { await load() } }
            } else if albums.isEmpty {
                Notice(text: "Nothing here.")
            } else {
                ForEach(albums) { album in
                    NavigationLink(value: album) {
                        HStack(spacing: 14) {
                            ItemCover(item: album, radius: 4).frame(width: 56, height: 56)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(album.name).font(.body.weight(.semibold)).lineLimit(1)
                                Text(album.subtitle).font(.subheadline).foregroundStyle(theme.dim).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 16).padding(.vertical, 6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressRowStyle())
                }
            }
        }
        .task(id: kind) { await load() }
    }

    private func load() async {
        loading = true
        error = nil
        do { albums = try await api.artistAlbums(id: artistId, groups: Self.groups[kind] ?? "album") }
        catch { self.error = error.localizedDescription; albums = [] }
        loading = false
    }
}
