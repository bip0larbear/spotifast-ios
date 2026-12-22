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
    /// A colour from the cover, behind the header.
    @State private var headerTint: Color?
    /// The title moves into the bar once the header scrolls away.
    @State private var titleInBar = false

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
                header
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
                                TrackRow(track: track, showCover: item.kind != .album, context: shared ? item : nil)
                                    .padding(.horizontal, 16).padding(.vertical, 6)
                            }
                            .buttonStyle(CleanTapStyle())
                        }
                    }
                }
                if item.kind == .artist { DiscographyView(artistId: item.id) }
            }
            // Room for the mini player and tab bar, so the last row can scroll clear of them.
            BarSpacer()
        }
        .background(theme.background)
        .coordinateSpace(name: "page")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text(item.name).font(.headline).lineLimit(1).opacity(titleInBar ? 1 : 0)
                    .accessibilityHidden(!titleInBar)
                    .animation(.easeInOut(duration: 0.2), value: titleInBar)
            }
        }
        .task { await load() }
        .task(id: headerItem.cover) { await loadTint() }
        .searchable(text: $filter, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "Find in \(item.kind == .album ? "album" : "playlist")")
    }

    /// Playing this page right now.
    private var isThisPlaying: Bool { model.playingSource?.id == item.id && model.hasTrack }

    private var meta: String {
        guard !tracks.isEmpty else { return "" }
        let minutes = tracks.reduce(0) { $0 + $1.durationMs } / 60_000
        let length = minutes >= 60 ? "\(minutes / 60) hr \(minutes % 60) min" : "\(minutes) min"
        let count = "\(tracks.count) song\(tracks.count == 1 ? "" : "s")"
        return loadingMore ? "\(count) so far" : "\(count) · \(length)"
    }

    /// The album's artists, known from the album or else its songs.
    private var artistLinks: [ArtistRef] {
        guard item.kind == .album else { return [] }
        if let artists = item.artists, !artists.isEmpty { return artists }
        return tracks.first?.artistList ?? []
    }

    /// "Album · Name": each artist name opens that artist.
    @ViewBuilder private var subtitle: some View {
        let links = artistLinks
        if links.isEmpty {
            Text(item.subtitle)
        } else {
            HStack(spacing: 0) {
                Text("Album · ")
                ForEach(Array(links.enumerated()), id: \.offset) { i, artist in
                    if i > 0 { Text(", ") }
                    NavigationLink(value: artist.item) {
                        Text(artist.name).foregroundStyle(theme.text).lineLimit(1)
                    }
                    .buttonStyle(CleanTapStyle())
                    .accessibilityHint("Opens the artist")
                    .accessibilityIdentifier("albumArtist-\(artist.id)")
                }
            }
            .lineLimit(1)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            ItemCover(item: headerItem, radius: item.kind == .artist ? 1000 : 6)
                .frame(width: 240, height: 240)
                .shadow(color: .black.opacity(0.45), radius: 18, y: 10)
                .frame(maxWidth: .infinity)
                .padding(.top, 8)
            Text(item.name)
                .font(.title.weight(.bold))
                .lineLimit(2)
                .padding(.top, 18)
                .background(GeometryReader { geo in
                    Color.clear.preference(key: TitleBottom.self, value: geo.frame(in: .named("page")).maxY)
                })
            subtitle.font(.subheadline.weight(.semibold)).foregroundStyle(theme.dim).padding(.top, 4)
            if !meta.isEmpty {
                Text(meta).font(.footnote).foregroundStyle(theme.dim).padding(.top, 2).monospacedDigit()
            }
            HStack(spacing: 18) {
                if let url = ItemPlayer.shareURL(item) {
                    ShareLink(item: url) {
                        Image(systemName: "square.and.arrow.up").font(.title3).foregroundStyle(theme.dim).hitTarget()
                    }
                }
                Spacer()
                Button {
                    // Playing this list already: the button is a switch, like
                    // the one on Now Playing, so it can turn shuffle off too.
                    if isThisPlaying { model.toggleShuffle() }
                    else { model.play(tracks: tracks, start: Int.random(in: 0..<max(1, tracks.count)), shuffled: true, from: item.name, source: item, more: loadingMore) }
                } label: {
                    ModeIcon(symbol: "shuffle", on: isThisPlaying && model.shuffle, color: theme.switchOn, off: theme.dim)
                        .font(.title2.weight(.semibold))
                }
                .accessibilityIdentifier("itemShuffleButton")
                .accessibilityLabel("Shuffle")
                .accessibilityValue(isThisPlaying && model.shuffle ? "On" : "Off")
                Button {
                    if isThisPlaying { model.togglePause() }
                    else { model.play(tracks: tracks, start: 0, from: item.name, source: item, more: loadingMore) }
                } label: {
                    Image(systemName: isThisPlaying && model.playing ? "pause.fill" : "play.fill")
                        .font(.title2.weight(.bold))
                        .foregroundStyle(theme.switchOn.ink(preferring: .black))
                        .frame(width: 56, height: 56)
                        .background(theme.switchOn, in: Circle())
                        .contentTransition(.symbolEffect(.replace))
                }
            }
            .buttonStyle(CleanTapStyle(pressedOpacity: 1))
            .disabled(tracks.isEmpty)
            .padding(.top, 8)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
        .background(alignment: .top) {
            LinearGradient(colors: [((theme.tintsFromCover ? headerTint : nil) ?? theme.tile).opacity(0.95), theme.background], startPoint: .top, endPoint: .bottom)
                .frame(height: 520)
                .offset(y: -200)
                .animation(.easeInOut(duration: 0.5), value: headerTint)
        }
        .onPreferenceChange(TitleBottom.self) { bottom in
            titleInBar = bottom < 60
        }
    }

    private func loadTint() async {
        guard item.kind != .liked else {
            headerTint = Color(red: 0.29, green: 0.18, blue: 0.62)
            return
        }
        guard let url = headerItem.cover, let image = await CoverCache.image(url, pixels: 384) else { return }
        headerTint = image.averageColor.map { Color(uiColor: $0.darkened()) }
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
                    .buttonStyle(CleanTapStyle())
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

/// Where the page title ends on screen, to know when it scrolls under the bar.
private struct TitleBottom: PreferenceKey {
    static var defaultValue: CGFloat = .infinity
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = min(value, nextValue()) }
}
