import SwiftUI

struct HomeView: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var api: SpotifyAPI
    @EnvironmentObject private var auth: SpotifyAuth
    @EnvironmentObject private var library: Library
    @Binding var showSettings: Bool
    /// The room of the top bar, for a picture that goes up under it.
    @State private var topRoom: CGFloat = 0
    @State private var pastTop = false

    /// Played here and anywhere else: Spotify itself isn't told what plays in this app.
    private var recent: [Track] { model.heard.mixed(with: library.recent, at: library.recentAt) }
    /// Two rows of two under the cover's colour: the covers below have room.
    private var tileCount: Int { theme.homeWash ? 4 : 8 }
    private var tiles: [MusicItem] { [MusicItem.liked] + library.playlists.prefix(tileCount - 1) }
    private var shelf: [MusicItem] { Array(library.playlists.dropFirst(tileCount - 1)) }

    /// Albums of the songs you played lately, newest first, once each.
    private var recentAlbums: [MusicItem] {
        var seen = Set<String>()
        return recent.compactMap { track in
            guard let id = track.albumId, !track.album.isEmpty, seen.insert(id).inserted else { return nil }
            return MusicItem(id: id, kind: .album, name: track.album, subtitle: "Album · \(track.artists)", cover: track.cover)
        }
    }

    private var everyList: [MusicItem] { [MusicItem.liked] + library.playlists }
    /// The albums played lately; your lists until there are any.
    private var bands: [MusicItem] { recentAlbums.isEmpty ? (waiting ? [] : Array(everyList.prefix(5))) : Array(recentAlbums.prefix(5)) }
    /// Nothing here yet, but on its way.
    private var waiting: Bool { library.playlists.isEmpty && library.loading }

    @ViewBuilder private func pageTitle(_ text: String) -> some View {
        if HomeTop.on(theme) { HomeTop(title: text, up: model.needsSignIn ? 0 : topRoom) } else { plainTitle(text) }
    }

    private func plainTitle(_ text: String) -> some View {
        Text(text).font(theme.headings == .small ? theme.title(.title3, .title3) : theme.title(.title, .title1)).titled(theme).foregroundStyle(theme.text)
            .editorPart(.title, "screen-heading").padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 10)
    }

    /// Two columns on every iPhone (even the widest is under 3 x 168);
    /// more on an unfolded phone or iPad.
    private var tileGrid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 8)], spacing: 8) {
            if waiting {
                // Grey placeholders while your playlists arrive.
                ForEach(0..<tileCount, id: \.self) { _ in
                    theme.tile.frame(height: 56).clipShape(RoundedRectangle(cornerRadius: theme.tileRadius, style: .continuous))
                        .opacity(0.6)
                }
            } else {
                ForEach(tiles) { item in
                    NavigationLink(value: item) { Tile(item: item) }.buttonStyle(CleanTapStyle()).itemMenu(item)
                }
            }
        }
        .padding(.horizontal, theme.homeWash ? 16 : 12)
    }

    private func sideways<Row: View>(@ViewBuilder _ row: () -> Row) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 14) { row() }.padding(.horizontal, 16)
        }
    }

    @ViewBuilder private var albumShelf: some View {
        if !recentAlbums.isEmpty {
            ShelfTitle("Jump back in")
            sideways {
                ForEach(recentAlbums) { item in
                    NavigationLink(value: item) {
                        ShelfCard(cover: item.cover, title: item.name, subtitle: item.by)
                    }
                    .buttonStyle(CleanTapStyle())
                    .itemMenu(item)
                }
            }
        }
    }

    private func playRecent(_ track: Track) {
        model.play(tracks: recent, start: recent.firstIndex(of: track) ?? 0, from: "Recently played")
    }

    @ViewBuilder private var songShelf: some View {
        if !recent.isEmpty {
            ShelfTitle("Recently played")
            sideways {
                ForEach(recent) { track in
                    Button { playRecent(track) } label: { ShelfCard(cover: track.cover, title: track.name, subtitle: track.artists) }
                        .buttonStyle(CleanTapStyle(pressedOpacity: 1))
                }
            }
        }
    }

    /// The albums played lately, under the song on now.
    private var nowShelf: some View {
        VStack(alignment: .leading, spacing: 0) {
            ShelfTitle("Recently played")
            // Not once more what is big right above.
            let first = recentAlbums.count > 1 && model.hasTrack && recentAlbums[0].cover == model.coverUrl
            sideways {
                ForEach(Array(recentAlbums.dropFirst(first ? 1 : 0))) { item in
                    NavigationLink(value: item) { ShelfCard(cover: item.cover, title: item.name, subtitle: item.by, side: 124) }
                        .buttonStyle(CleanTapStyle())
                        .itemMenu(item)
                }
            }
        }
    }

    /// The same songs, three to a page.
    @ViewBuilder private var songPages: some View {
        if !recent.isEmpty {
            let songs = recent
            ShelfTitle("Recently played")
            sideways {
                ForEach(Array(stride(from: 0, to: songs.count, by: 3)), id: \.self) { first in
                    VStack(spacing: 0) {
                        ForEach(songs[first..<min(first + 3, songs.count)]) { track in
                            Button { playRecent(track) } label: { TrackRow(track: track, swipes: false).padding(.vertical, theme.rows.gap - 3) }
                                .buttonStyle(CleanTapStyle())
                        }
                    }
                    .containerRelativeFrame(.horizontal) { width, _ in min((width * 0.86).rounded(), 380) }
                }
            }
        }
    }

    @ViewBuilder private func playlistShelf(_ items: [MusicItem], _ side: CGFloat) -> some View {
        if waiting, theme.home != .tiles {
            ShelfTitle("Your playlists")
            sideways {
                ForEach(0..<3, id: \.self) { _ in
                    theme.tile.frame(width: side, height: side).clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous)).opacity(0.6)
                }
            }
        } else if !items.isEmpty {
            ShelfTitle("Your playlists")
            sideways {
                ForEach(items) { item in
                    NavigationLink(value: item) { ShelfCard(item: item, cover: item.cover, title: item.name, subtitle: item.by, side: side) }
                        .buttonStyle(CleanTapStyle())
                        .itemMenu(item)
                }
            }
        }
    }

    /// Everything as rows.
    @ViewBuilder private var lists: some View {
        ShelfTitle("Your playlists")
        if waiting { ProgressView().frame(maxWidth: .infinity).padding(20) } else { itemRows(Array(everyList.prefix(9))) }
        if !recent.isEmpty {
            ShelfTitle("Recently played")
            ForEach(Array(recent.prefix(10).enumerated()), id: \.element.id) { row, track in
                Button { playRecent(track) } label: {
                    TrackRow(track: track).padding(.horizontal, 16).padding(.vertical, theme.rows.gap).modifier(Striped(row: row))
                }
                .buttonStyle(CleanTapStyle())
            }
        }
        if !recentAlbums.isEmpty {
            ShelfTitle("Jump back in")
            itemRows(Array(recentAlbums.prefix(6)))
        }
    }

    private func itemRows(_ items: [MusicItem]) -> some View {
        ForEach(Array(items.enumerated()), id: \.element.id) { row, item in
            NavigationLink(value: item) { ItemRow(item: item, row: row, small: true) }.buttonStyle(CleanTapStyle()).itemMenu(item)
        }
    }

    private var greeting: String {
        switch Calendar.current.component(.hour, from: Date()) {
        case 5..<12: return "Good morning"
        case 12..<18: return "Good afternoon"
        default: return "Good evening"
        }
    }

    var body: some View {
        let pictured = HomeTop.on(theme) && auth.connected
        PageStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if model.needsSignIn { SignInCard() }
                    if !auth.connected {
                        ConnectCard()
                    } else if library.playlists.isEmpty, let error = library.error {
                        Notice(text: error) { Task { await library.load(api: api, force: true) } }
                    } else {
                        switch theme.home {
                        case .tiles:
                            pageTitle(greeting)
                            tileGrid
                            albumShelf
                            songShelf
                            playlistShelf(shelf, 148)
                        case .bands:
                            // On the gear's own line: the records begin a whole line higher.
                            pageTitle(recentAlbums.isEmpty ? "Home" : "Recently played").padding(.top, pictured || model.needsSignIn ? 0 : -46)
                            if bands.isEmpty {
                                theme.tile.frame(height: CoverBand.high(tall: true, scale: 1)).opacity(0.6)
                            } else {
                                CoverBands(items: bands)
                            }
                            playlistShelf(recentAlbums.isEmpty ? Array(everyList.dropFirst(bands.count)) : everyList, 148)
                            songShelf
                        case .now:
                            pageTitle(greeting)
                                .background { if !pictured { GeometryReader { place in Color.clear.preference(key: HomeTopFoot.self, value: place.frame(in: .named(HomeTop.space)).maxY) } } }
                                .padding(.top, pictured || model.needsSignIn ? 0 : -36)
                            if model.hasTrack {
                                HomeNow().padding(.top, 2)
                                    .background { GeometryReader { place in Color.clear.preference(key: HomeSongFoot.self, value: place.frame(in: .named(HomeTop.space)).maxY) } }
                            }
                            if recentAlbums.isEmpty { songShelf } else { nowShelf }
                            ShelfTitle("Your playlists")
                            if waiting { ProgressView().frame(maxWidth: .infinity).padding(20) } else { itemRows(Array(everyList.prefix(12))) }
                        case .covers:
                            pageTitle("Home")
                            playlistShelf(everyList, 230)
                            songShelf
                            albumShelf
                        case .feed:
                            pageTitle("Home")
                            songPages
                            playlistShelf(everyList, 160)
                            albumShelf
                        case .list:
                            pageTitle("Home")
                            lists
                        }
                        if !library.playlists.isEmpty {
                            NavigationLink(value: TopMusicLink()) {
                                HStack(spacing: 12) {
                                    Image(systemName: "chart.bar.fill").accessibilityHidden(true).foregroundStyle(theme.switchOn)
                                    Text("What you play most").font(.body.weight(.semibold)).foregroundStyle(theme.text)
                                    Spacer()
                                    Image(systemName: "chevron.right").accessibilityHidden(true).font(.footnote.weight(.semibold)).foregroundStyle(theme.dim)
                                }
                                .padding(.horizontal, 14).frame(minHeight: 52)
                                .background(theme.tile, in: RoundedRectangle(cornerRadius: theme.tileRadius, style: .continuous))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(CleanTapStyle())
                            .padding(.horizontal, 12).padding(.top, 24)
                            .accessibilityIdentifier("topMusic")
                        }
                    }
                }
                .padding(.bottom, 16)
                // Room for the mini player and tab bar, so the last row can scroll clear of them.
                BarSpacer()
            }
            .refreshable { await library.load(api: api, force: true) }
            .background {
                GeometryReader { page in Color.clear.onChange(of: page.safeAreaInsets.top, initial: true) { _, now in topRoom = now } }
            }
            // The picture is on top, clear: not once more behind the lists.
            .background { PageBackground(plain: pictured).overlay(alignment: .top) { if theme.homeWash, !pictured { HomeWash() } }.ignoresSafeArea() }
            .coordinateSpace(name: HomeTop.space)
            .onPreferenceChange(HomeSongFoot.self) { HomeSong.shared.moved(foot: $0) }
            .onAppear { HomeSong.shared.page(true) }
            .onDisappear { HomeSong.shared.page(false) }
            .onPreferenceChange(HomeTopFoot.self) { foot in
                let past = foot < (theme.home == .now && !pictured ? -14 : 8)
                if past != pastTop { pastTop = past }
            }
            // As on an artist's page: clear over the picture, coloured under it.
            .clearTopEdge(pictured)
            .toolbarBackground(pictured ? .hidden : .automatic, for: .navigationBar)
            .litBar(theme, shown: pastTop)
            .overlay(alignment: .top) {
                if pictured {
                    theme.background.ignoresSafeArea(edges: .top).frame(height: 0).opacity(pastTop ? 1 : 0)
                        .animation(.easeInOut(duration: 0.2), value: pastTop)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .navigationTitle("Home")
            .toolbar { ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1) } }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // Where Library has it, over a page that starts with a big title.
                ToolbarItem(placement: theme.home == .bands || theme.home == .now ? .topBarTrailing : .topBarLeading) {
                    BarIcon(systemName: "gearshape", label: "Settings") { showSettings = true }
                        .accessibilityIdentifier("settingsButton")
                }
            }
            .hiddenWhenTabAway()
            .navigationDestination(for: MusicItem.self) { ItemView(item: $0).cleanBack().modifier(OwnColours(item: $0)) }
            .navigationDestination(for: TopMusicLink.self) { _ in TopMusicView().cleanBack() }
        }
    }
}

/// The playing cover's colour, from the top of Home and Library down into the page.
struct HomeWash: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var tint = CoverTint.shared
    var body: some View {
        if theme.litRoom {
            CoverLight(url: model.hasTrack ? model.coverUrl : nil, place: .top).frame(height: CoverLight.high)
        } else if let colour = theme.ground(of: tint) {
            LinearGradient(colors: [Color(uiColor: CalmColours.ground(colour, rich: theme.playButton == .mark).top), .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: 380).allowsHitTesting(false).accessibilityHidden(true)
        }
    }
}

struct ConnectCard: View {
    @Environment(\.theme) private var theme
    @State private var show = false
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Connect your library").font(.headline)
            Text("Your playlists, liked songs and search need a key from Spotify. It’s free, and you only do it once.")
                .font(.subheadline).foregroundStyle(theme.dim)
            Button("Connect") { show = true }
                .buttonStyle(.borderedProminent).tint(theme.switchOn).foregroundStyle(.black)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.tile, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .padding(16)
        .sheet(isPresented: $show) { KeySheet().cleanTaps() }
        .accessibilityIdentifier("connectCard")
    }
}

struct Tile: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    let item: MusicItem
    var body: some View {
        let isPlaying = model.playingSource?.id == item.id && model.hasTrack
        HStack(spacing: 10) {
            ItemCover(item: item, radius: 0).frame(width: 56, height: 56)
            Text(item.name).font(.footnote.weight(.bold)).lineLimit(2).multilineTextAlignment(.leading)
                .foregroundStyle(isPlaying ? theme.switchOn : theme.text)
            Spacer(minLength: 0)
            if isPlaying {
                PlayingBars().padding(.trailing, 8)
            }
        }
        .frame(height: 56)
        .editorPart(.cover, "screen-tile")
        // Over the cover's colour its own would sink into it.
        .background(theme.homeWash ? theme.text.opacity(0.11) : theme.tile)
        .clipShape(RoundedRectangle(cornerRadius: theme.tileRadius, style: .continuous))
    }
}

struct ShelfTitle: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Heading(text).padding(.horizontal, 16).padding(.top, 24).padding(.bottom, 12)
    }
}

struct ShelfCard: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    /// Set for a playlist: Liked Songs has a cover of its own, and the one playing shows it.
    var item: MusicItem?
    let cover: String?
    let title: String
    let subtitle: String
    var side: CGFloat = 148
    var body: some View {
        let isPlaying = item != nil && model.playingSource?.id == item?.id && model.hasTrack
        VStack(alignment: .leading, spacing: 6) {
            Group {
                if let item { ItemCover(item: item, radius: theme.home == .bands ? 0 : min(theme.tileRadius, theme.homeWash ? 14 : 10)) } else { Cover(url: cover, radius: theme.home == .bands ? 0 : theme.homeWash ? min(theme.tileRadius, 14) : 4) }
            }
            .frame(width: side, height: side).editorPart(.cover, "screen-tile")
            Text(title).font(.footnote.weight(.semibold)).lineLimit(1).foregroundStyle(isPlaying ? theme.switchOn : theme.text)
            Text(subtitle).font(.footnote).foregroundStyle(theme.dim).lineLimit(2)
        }
        .frame(width: side, alignment: .leading)
    }
}
