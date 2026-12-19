import SwiftUI

struct HomeView: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var api: SpotifyAPI
    @EnvironmentObject private var auth: SpotifyAuth
    @EnvironmentObject private var library: Library
    @Binding var showSettings: Bool

    private var tiles: [MusicItem] { [MusicItem.liked] + library.playlists.prefix(7) }
    private var shelf: [MusicItem] { Array(library.playlists.dropFirst(7)) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if !auth.connected {
                        ConnectCard(showSettings: $showSettings)
                    } else if library.playlists.isEmpty, let error = library.error {
                        Notice(text: error) { Task { await library.load(api: api, force: true) } }
                    } else {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                            ForEach(tiles) { item in
                                NavigationLink(value: item) { Tile(item: item) }.buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 12).padding(.top, 8)
                        if !library.recent.isEmpty {
                            ShelfTitle("Recently played")
                            ScrollView(.horizontal, showsIndicators: false) {
                                LazyHStack(alignment: .top, spacing: 14) {
                                    ForEach(library.recent) { track in
                                        Button {
                                            model.play(tracks: library.recent, start: library.recent.firstIndex(of: track) ?? 0, from: "Recently played")
                                        } label: {
                                            ShelfCard(cover: track.cover, title: track.name, subtitle: track.artists)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(.horizontal, 16)
                            }
                        }
                        if !shelf.isEmpty {
                            ShelfTitle("Your playlists")
                            ScrollView(.horizontal, showsIndicators: false) {
                                LazyHStack(alignment: .top, spacing: 14) {
                                    ForEach(shelf) { item in
                                        NavigationLink(value: item) {
                                            ShelfCard(cover: item.cover, title: item.name, subtitle: item.subtitle)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(.horizontal, 16)
                            }
                        }
                    }
                }
                .padding(.bottom, 16)
            }
            .refreshable { await library.load(api: api, force: true) }
            .background(theme.background)
            .navigationTitle("Home")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showSettings = true } label: {
                        Image(systemName: "gearshape").foregroundStyle(theme.text)
                    }
                }
            }
            .navigationDestination(for: MusicItem.self) { ItemView(item: $0) }
        }
    }
}

struct ConnectCard: View {
    @Environment(\.theme) private var theme
    @Binding var showSettings: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Connect your library").font(.headline)
            Text("Spotifast needs a one-time sign-in to show your playlists, liked songs and search. Playing songs already works.")
                .font(.subheadline).foregroundStyle(theme.dim)
            Button("Open Settings") { showSettings = true }
                .buttonStyle(.borderedProminent).tint(theme.switchOn).foregroundStyle(.black)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.tile, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .padding(16)
    }
}

struct Tile: View {
    @Environment(\.theme) private var theme
    let item: MusicItem
    var body: some View {
        HStack(spacing: 10) {
            ItemCover(item: item, radius: 0).frame(width: 56, height: 56)
            Text(item.name).font(.footnote.weight(.bold)).lineLimit(2).multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .frame(height: 56)
        .background(theme.tile)
        .clipShape(RoundedRectangle(cornerRadius: theme.tileRadius, style: .continuous))
    }
}

struct ShelfTitle: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.title2.weight(.bold)).padding(.horizontal, 16).padding(.top, 24).padding(.bottom, 12)
    }
}

struct ShelfCard: View {
    @Environment(\.theme) private var theme
    let cover: String?
    let title: String
    let subtitle: String
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Cover(url: cover, radius: 4).frame(width: 148, height: 148)
            Text(title).font(.footnote.weight(.semibold)).lineLimit(1)
            Text(subtitle).font(.footnote).foregroundStyle(theme.dim).lineLimit(2)
        }
        .frame(width: 148, alignment: .leading)
    }
}
