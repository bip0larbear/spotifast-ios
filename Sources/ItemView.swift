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
    /// Counts loads, so an old one ending late changes nothing.
    @State private var ownRun = 0
    @State private var filter = ""
    /// A new name given here; the page was opened with the old one.
    @State private var newName: String?
    @State private var typedName = ""
    @State private var renaming = false
    @State private var confirmDelete = false
    @State private var ordering = false
    @Environment(\.dismiss) private var dismiss
    /// Picked here; nil until then (`ListSort.saved`).
    @State private var pickedSort: ListSort?
    @State private var memo = SortMemo()
    /// The artist's picture, fetched when the page was opened from a song.
    @State private var artistCover: String?
    /// A colour from the cover, behind the header.
    @State private var headerTint: Color?
    @State private var own: CoverColours.Pair?
    /// The title moves into the bar once the header scrolls away.
    @State private var titleInBar = false
    @State private var info = PageInfo()
    /// In your library (albums, playlists) or followed (artists); nil until known.
    @State private var saved: Bool?
    /// An artist's Popular list shows 5 songs, or 10 after "See more".
    @State private var showAllPopular = false
    /// The newest record, over the songs on pages with the name in the middle; nil while it's looked for.
    @State private var newest: NewestRecord = .looking
    private var middle: Bool { item.kind == .artist && theme.artistMiddle }
    @EnvironmentObject private var library: Library
    @Environment(\.previewing) private var previewing

    private var shared: Bool { item.kind == .liked || item.kind == .playlist }
    private var key: String { TrackLoads.key(item) }
    private var tracks: [Track] { shared ? (loads.lists[key] ?? []) : ownTracks }
    private var loading: Bool { shared ? (loads.lists[key] == nil && (loads.loading.contains(key) || loads.errors[key] == nil)) : ownLoading }
    private var error: String? { shared ? loads.errors[key] : ownError }
    /// More of this page is still arriving: what you play now grows as it comes.
    private var loadingMore: Bool { shared && loads.isGrowing(item) }

    private var sort: ListSort { shared ? pickedSort ?? ListSort.saved(key) : .own }
    /// Every song, in the order picked: what shows is what plays.
    private var ordered: [Track] { memo.sorted(tracks, by: sort) }

    /// What the list shows: an artist's top 5 (or 10), else every song.
    private var rows: [Track] {
        item.kind == .artist ? Array(shown.prefix(showAllPopular ? 10 : 5)) : shown
    }

    private var shown: [Track] {
        let q = filter.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return ordered }
        return ordered.filter { $0.name.lowercased().contains(q) || $0.artists.lowercased().contains(q) }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                header
                if middle { NewestCard(record: newest) }
                if loading {
                    LoadingNotice { Task { await load(again: true) } }
                } else if let error, tracks.isEmpty {
                    Notice(text: error) { Task { await load(again: true) } }
                } else if tracks.isEmpty {
                    Notice(text: "No songs here.")
                } else {
                    if let error {
                        // Part of the list came; say so, and offer to try again.
                        Button { Task { await load(again: true) } } label: {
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
                    if item.kind == .artist {
                        Heading(middle ? "Top Songs" : "Popular")
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 4)
                    }
                    LazyVStack(spacing: 0) {
                        // Keyed by song (and which copy of it), so filtering doesn't move a
                        // row's swipe or menu onto another song.
                        ForEach(Self.keyed(rows), id: \.key) { offset, track, _ in
                            if let disc = discStart(offset) {
                                Label("Disc \(disc)", systemImage: "opticaldisc")
                                    .font(.subheadline.weight(.bold)).foregroundStyle(theme.dim)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 16).padding(.top, offset == 0 ? 4 : 18).padding(.bottom, 6)
                                    .accessibilityAddTraits(.isHeader)
                                    .accessibilityIdentifier("disc-\(disc)")
                            }
                            Button { model.play(tracks: shown, start: offset, shuffled: model.shuffle, from: item.name, source: item, more: loadingMore && filter.isEmpty) } label: {
                                HStack(spacing: 10) {
                                    if item.kind == .artist, !middle {
                                        Text("\(offset + 1)").font(.subheadline.weight(.semibold)).monospacedDigit()
                                            .foregroundStyle(theme.dim).frame(width: 22)
                                    }
                                    TrackRow(track: track, showCover: item.kind != .album, context: shared ? item : nil, under: middle ? track.album : nil)
                                }
                                .padding(.horizontal, 16).padding(.vertical, theme.rows.gap)
                                .modifier(Striped(row: offset, inset: item.kind == .album ? 16 : nil))
                            }
                            .buttonStyle(CleanTapStyle())
                        }
                    }
                    if item.kind == .artist, shown.count > 5 {
                        Button(showAllPopular ? "Show less" : "See more") {
                            withAnimation(.easeInOut(duration: 0.25)) { showAllPopular.toggle() }
                        }
                        .font(.subheadline.weight(.bold)).foregroundStyle(theme.dim)
                        .padding(.vertical, 10)
                        .accessibilityIdentifier("popularMore")
                    }
                }
                if item.kind == .artist { ArtistShelves(artistId: item.id, newest: middle ? $newest : nil) }
                if item.kind == .album, !tracks.isEmpty { albumFoot }
            }
            // Room for the mini player and tab bar, so the last row can scroll clear of them.
            BarSpacer()
        }
        .modifier(PullToReload(on: shared) { await load(again: true) })
        // The page's own cover lights it, as the player's does.
        .background(alignment: .top) { if theme.litRoom { CoverLight(url: headerItem.cover, place: .top).frame(height: CoverLight.high).ignoresSafeArea() } }
        .pageBackground()
        .coordinateSpace(name: "page")
        // The artist's picture runs up under the bar, as in Spotify.
        .ignoresSafeArea(edges: item.kind == .artist ? .top : [])
        // The bar is clear over the header and fades in with the title. Drawn
        // here: iOS 26 and later put a dark band of their own behind the bar,
        // which cut the artist's picture off.
        .clearTopEdge()
        .toolbarBackground(.hidden, for: .navigationBar)
        .overlay(alignment: .top) {
            if theme.litRoom, item.kind != .artist { LitBar(page: headerItem.cover ?? "", shown: titleInBar) } else {
                theme.background.ignoresSafeArea(edges: .top).frame(height: 0)
                    .opacity(titleInBar ? 1 : 0)
                    .animation(.easeInOut(duration: 0.2), value: titleInBar)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text(newName ?? item.name).font(.headline).lineLimit(1).opacity(titleInBar ? 1 : 0)
                    .accessibilityHidden(!titleInBar)
                    .animation(.easeInOut(duration: 0.2), value: titleInBar)
            }
            if middle {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if let url = ItemPlayer.shareURL(item) {
                        ShareLink(item: url) { Image(systemName: "square.and.arrow.up") }.accessibilityLabel("Share").accessibilityIdentifier("artistShare")
                    }
                    Menu { pageMenu } label: { Image(systemName: "ellipsis") }.accessibilityLabel("More").accessibilityIdentifier("itemMore")
                }
            }
        }
        .task { await load() }
        .task(id: headerItem.cover) { await loadTint() }
        .task(id: item.id) {
            if previewing, !api.has(item) { return }
            info = await api.pageInfo(item)
            if previewing { return }
            if item.kind != .liked, !isMine { saved = await api.isSaved(item) }
        }
        .modifier(FindInList(on: shared, text: $filter))
        .alert("Rename playlist", isPresented: $renaming) {
            TextField("Name", text: $typedName)
            Button("Cancel", role: .cancel) {}
            Button("Save") { Task { await rename() } }
        }
        .sheet(isPresented: $ordering) {
            PlaylistOrderSheet(item: item) { pickedSort = .own; ListSort.save(.own, for: key) }.cleanTaps()
        }
        .asks("Delete “\(newName ?? item.name)”?", isPresented: $confirmDelete) {
            Button("Delete playlist", role: .destructive) { Task { await deleteList() } }
        } message: {
            Text("It goes from your Spotify account, on every device. The songs stay in your other playlists.")
        }
    }

    private func rename() async {
        let name = String(typedName.trimmingCharacters(in: .whitespacesAndNewlines).prefix(100))
        guard !name.isEmpty, name != newName ?? item.name else { return }
        do {
            try await api.renamePlaylist(item.id, to: name)
            newName = name
            if let at = library.playlists.firstIndex(where: { $0.id == item.id }) { library.playlists[at] = library.playlists[at].renamed(name) }
            Haptics.success()
        } catch {
            Haptics.warning()
            model.say(AppModel.plain(error), icon: "exclamationmark.circle")
        }
    }

    private func deleteList() async {
        do {
            try await api.setSaved(item, false)
            library.playlists.removeAll { $0.id == item.id }
            if Pins.shared.has(item) { Pins.shared.toggle(item) }
            Haptics.success()
            model.say("Deleted \(newName ?? item.name)", icon: "trash")
            dismiss()
        } catch {
            Haptics.warning()
            model.say(AppModel.plain(error), icon: "exclamationmark.circle")
        }
    }

    /// The disc that starts at this row, on albums of more than one.
    private func discStart(_ row: Int) -> Int? {
        guard item.kind == .album, rows.indices.contains(row), let disc = rows[row].disc,
              rows.contains(where: { $0.disc != disc }) else { return nil }
        return row == 0 || rows[row - 1].disc != disc ? disc : nil
    }

    /// Under an album's songs, as Spotify: when it came out and whose it is.
    private var albumFoot: some View { Boxed { albumFootParts } }
    @ViewBuilder private var albumFootParts: some View {
        if info.released != nil || !info.rights.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                if let released = info.released { Text(released).font(.subheadline.weight(.semibold)).foregroundStyle(theme.text) }
                ForEach(info.rights, id: \.self) { Text($0).font(.caption).foregroundStyle(theme.dim) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16).padding(.top, 20)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("albumFoot")
        }
    }

    /// Your own playlist is already yours: no add button.
    private var isMine: Bool {
        guard item.kind == .playlist, let me = Library.current?.userId, !me.isEmpty else { return false }
        return item.ownerId == me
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

    private var header: some View { Boxed { headerParts } }
    @ViewBuilder private var headerParts: some View {
        if middle { middleHeader } else if item.kind == .artist { artistHeader } else {
            switch theme.header {
            case .wash where theme.home == .bands: bandHeader
            case .wash: listHeader
            case .centered: centredHeader
            case .banner: bannerHeader
            case .split: splitHeader
            }
        }
    }

    private func pageCover(_ side: CGFloat) -> some View {
        ItemCover(item: headerItem, radius: min(theme.coverRadius, 12))
            .frame(width: side, height: side)
            .overlay {
                // With no cover, its grey square is the header's own grey: an outline shows it.
                if headerItem.cover == nil, headerItem.kind != .liked {
                    RoundedRectangle(cornerRadius: min(theme.coverRadius, 12), style: .continuous).strokeBorder(theme.dim.opacity(0.35), lineWidth: 1)
                }
            }
            .editorPart(.cover, "screen-cover")
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Cover")
            .accessibilityAddTraits(.isImage)
            .accessibilityIdentifier("pageCover")
    }

    private func pageTitle(_ font: Font, lines: Int = 2) -> some View {
        Text(newName ?? item.name).font(font).titled(theme).foregroundStyle(theme.text).lineLimit(lines)
            .editorPart(.title, "screen-albumTitle")
            .background(GeometryReader { geo in
                Color.clear.preference(key: TitleBottom.self, value: geo.frame(in: .named("page")).maxY)
            })
    }

    private var pageInfoLine: some View {
        Text(kindLine).font(.footnote).foregroundStyle(theme.dim).editorPart(.colours, "screen-albumInfo").monospacedDigit()
    }

    /// Everything in the middle, with wide Play and Shuffle buttons.
    private var centredHeader: some View { Boxed { centredHeaderParts } }
    @ViewBuilder private var centredHeaderParts: some View {
        VStack(spacing: 0) {
            ItemCover(item: headerItem, radius: min(theme.coverRadius, 12))
                .aspectRatio(1, contentMode: .fit)
                .containerRelativeFrame(.horizontal) { width, _ in min((width * 0.62).rounded(), 300) }
                .editorPart(.cover, "screen-cover")
                .shadow(color: .black.opacity(0.3), radius: 16, y: 8)
                .padding(.top, 8)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Cover")
                .accessibilityAddTraits(.isImage)
                .accessibilityIdentifier("pageCover")
            pageTitle(theme.title(.title3, .title3)).multilineTextAlignment(.center).padding(.top, 16)
            ownerRow.padding(.top, 4)
            pageInfoLine.padding(.top, 4)
            HStack(spacing: 12) {
                Button(action: playOrPause) { wide(isThisPlaying && model.playing ? "Pause" : "Play", isThisPlaying && model.playing ? "pause.fill" : "play.fill", main: theme.litRoom) }
                    .accessibilityIdentifier("itemPlayButton")
                Button(action: shufflePlay) { wide("Shuffle", "shuffle", lit: isThisPlaying && model.shuffle) }
                    .accessibilityIdentifier("itemShuffleButton")
                    .accessibilityValue(isThisPlaying && model.shuffle ? "On" : "Off")
            }
            .disabled(tracks.isEmpty)
            .padding(.top, 14)
            HStack(spacing: 14) { listActions }.padding(.top, 4)
        }
        .buttonStyle(CleanTapStyle(pressedOpacity: 1))
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16).padding(.bottom, 8)
        .onPreferenceChange(TitleBottom.self) { titleInBar = $0 < 10 }
    }

    private func wide(_ title: String, _ symbol: String, lit: Bool = false, main: Bool = false) -> some View {
        // In a lit room Play is the one filled button, and Shuffle's words say whether it's on.
        let room = theme.litRoom, filled = main || lit && !room
        return Label(title, systemImage: symbol).font(.body.weight(.semibold)).lineLimit(1)
            .foregroundStyle(filled ? theme.switchOn.ink(preferring: room ? .black : .white) : room && !lit ? theme.text : theme.switchOn)
            .frame(maxWidth: 220, minHeight: 48)
            .background(filled ? theme.switchOn : theme.tile, in: RoundedRectangle(cornerRadius: min(theme.tileRadius, 12), style: .continuous))
            .editorPart(.colours, "screen-play")
            .contentShape(Rectangle())
    }

    /// A small cover on its own picture, blurred, with the words beside it.
    private var bannerHeader: some View { Boxed { bannerHeaderParts } }
    @ViewBuilder private var bannerHeaderParts: some View {
        VStack(spacing: 0) {
            HStack(alignment: .bottom, spacing: 14) {
                pageCover(124).shadow(color: .black.opacity(0.35), radius: 8, y: 4)
                VStack(alignment: .leading, spacing: 5) {
                    pageTitle(theme.title(.title3, .title3, .heavy), lines: 3).minimumScaleFactor(0.5)
                    ownerRow
                    pageInfoLine
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 16)
            .background {
                // Faded with the page's own colour, so the words read in light and dark.
                ItemCover(item: headerItem, radius: 0).blur(radius: 28, opaque: true)
                    .overlay(theme.background.opacity(0.62))
                    .clipped()
                    .padding(.top, -400)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
            actionRow.padding(.horizontal, 16).padding(.vertical, 6)
        }
        .onPreferenceChange(TitleBottom.self) { titleInBar = $0 < 10 }
    }

    /// Cover and words side by side on a plain panel, the actions under them.
    private var splitHeader: some View { Boxed { splitHeaderParts } }
    @ViewBuilder private var splitHeaderParts: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 14) {
                pageCover(112)
                VStack(alignment: .leading, spacing: 5) {
                    pageTitle(theme.title(.headline, .headline, .semibold), lines: 3).minimumScaleFactor(0.5)
                    ownerRow
                    pageInfoLine
                }
                Spacer(minLength: 0)
            }
            actionRow.padding(.top, 8)
        }
        .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 8)
        .background { theme.tile.padding(.top, -400) }
        .overlay(alignment: .bottom) { (theme.headings == .rule ? theme.text : theme.dim.opacity(0.5)).frame(height: theme.headings == .rule ? 3 : 1) }
        .padding(.bottom, 4)
        .onPreferenceChange(TitleBottom.self) { titleInBar = $0 < 10 }
    }

    /// Album, playlist, Liked Songs: a big cover over the cover's colour,
    /// the title, who made it, then the actions.
    private var listHeader: some View { Boxed { listHeaderParts } }
    @ViewBuilder private var listHeaderParts: some View {
        VStack(alignment: .leading, spacing: 0) {
            ItemCover(item: headerItem, radius: 6)
                .aspectRatio(1, contentMode: .fit)
                .containerRelativeFrame(.horizontal) { width, _ in min(width * 0.68, 320) }
                .editorPart(.cover, "screen-cover")
                .shadow(color: .black.opacity(0.45), radius: 18, y: 10)
                .frame(maxWidth: .infinity)
                .padding(.top, 8)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Cover")
                .accessibilityAddTraits(.isImage)
                .accessibilityIdentifier("pageCover")
            Text(newName ?? item.name)
                .font(theme.title(.title2, .title2, .heavy)).titled(theme)
                .foregroundStyle(theme.text)
                .lineLimit(2)
                .editorPart(.title, "screen-albumTitle")
                .padding(.top, 18)
                .background(GeometryReader { geo in
                    Color.clear.preference(key: TitleBottom.self, value: geo.frame(in: .named("page")).maxY)
                })
            ownerRow.padding(.top, 8)
            Text(kindLine).font(.footnote).foregroundStyle(theme.dim).editorPart(.colours, "screen-albumInfo").padding(.top, 6).monospacedDigit()
            actionRow.padding(.top, 6)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
        .background(alignment: .top) {
            LinearGradient(colors: [tint.opacity(0.95), tint.opacity(0.45), theme.fadeTo == nil ? theme.background : theme.background.opacity(0)], startPoint: .top, endPoint: .bottom)
                .frame(height: 620)
                .offset(y: -220)
                .animation(.easeInOut(duration: 0.5), value: headerTint)
        }
        .onPreferenceChange(TitleBottom.self) { titleInBar = $0 < 10 }
    }

    /// Home's stripe, opened: the cover from the screen's edge on one plain
    /// colour of its own, and the songs start higher.
    private var bandHeader: some View { Boxed { bandHeaderParts } }
    @ViewBuilder private var bandHeaderParts: some View {
        VStack(spacing: 0) {
            HStack(spacing: 16) {
                ItemCover(item: headerItem, radius: 0)
                    .aspectRatio(1, contentMode: .fit)
                    .containerRelativeFrame(.horizontal) { width, _ in min(width * 0.44, 260) }
                    .editorPart(.cover, "screen-cover")
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Cover")
                    .accessibilityAddTraits(.isImage)
                    .accessibilityIdentifier("pageCover")
                VStack(alignment: .leading, spacing: 8) {
                    pageTitle(theme.title(.title2, .title2, .bold), lines: 3).minimumScaleFactor(0.6)
                    ownerRow
                    // A line each: beside the cover they'd break after a dot.
                    VStack(alignment: .leading, spacing: 2) {
                        if item.kind == .album { Text(info.year.map { "Album · \($0)" } ?? "Album") }
                        if !meta.isEmpty { Text(meta).lineLimit(1).minimumScaleFactor(0.85) }
                    }
                    .font(.footnote).foregroundStyle(bandInk).editorPart(.colours, "screen-albumInfo").monospacedDigit()
                }
                Spacer(minLength: 0)
            }
            .padding(.trailing, 12)
            .background {
                bandGround.padding(.top, -500)
                    .animation(.easeInOut(duration: 0.3), value: own)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
            actionRow.padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 8)
        }
        .onPreferenceChange(TitleBottom.self) { titleInBar = $0 < 10 }
    }

    private var bandGround: Color { Color(uiColor: own?.edge ?? CalmColours.plain(own?.main ?? UIColor(theme.tile))) }
    private var bandInk: Color { own.map { Color(uiColor: CalmColours.lit($0.bright)) } ?? theme.dim }

    /// An artist: their picture across the top with the name over it.
    private var artistHeader: some View { Boxed { artistHeaderParts } }
    @ViewBuilder private var artistHeaderParts: some View {
        let photo = theme.header == .banner, tall: CGFloat = photo ? 250 : 340
        // The picture runs out into the page: on a light one white letters were gone.
        let paged = photo || theme.scheme == .light
        return VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .bottomLeading) {
                Cover(url: info.picture ?? headerItem.cover, radius: 0)
                    .frame(height: tall)
                    .clipped()
                    .accessibilityHidden(true)
                LinearGradient(colors: [.clear, theme.scheme == .light && !photo ? theme.background.opacity(0.75) : .black.opacity(0.15), theme.background.under(theme.foot, 0.3)], startPoint: .center, endPoint: .bottom)
                // Just enough for the clock and the back button to show on any picture.
                LinearGradient(colors: [theme.background.opacity(0.4), .clear], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.35))
                HStack(alignment: .bottom, spacing: 12) {
                    // Banner pages: a round picture beside the name, like a profile.
                    if photo {
                        Cover(url: info.picture ?? headerItem.cover, radius: 1000).frame(width: 92, height: 92)
                            .overlay { Circle().strokeBorder(theme.background, lineWidth: 3) }
                    }
                    Text(item.name)
                        .font(.system(size: photo ? 28 : 44, weight: .black))
                        .foregroundStyle(paged ? theme.text : .white)
                        .lineLimit(2).minimumScaleFactor(0.5)
                        .shadow(color: paged ? .clear : .black.opacity(0.4), radius: 8)
                }
                    .padding(.horizontal, 16).padding(.bottom, 10)
                    .background(GeometryReader { geo in
                        Color.clear.preference(key: TitleBottom.self, value: geo.frame(in: .named("page")).maxY)
                    })
                    .accessibilityAddTraits(.isHeader)
            }
            .frame(height: tall)
            VStack(alignment: .leading, spacing: 0) {
                if let followers = info.followers {
                    Text("\(followers.formatted(.number.notation(.compactName))) followers")
                        .font(.footnote).foregroundStyle(theme.dim)
                        .accessibilityIdentifier("artistFollowers")
                }
                actionRow.padding(.top, 4)
            }
            .padding(.horizontal, 16)
        }
        .padding(.bottom, 8)
        .onPreferenceChange(TitleBottom.self) { titleInBar = $0 < 100 }
    }

    /// The picture from the very top, running out into the page; the name in
    /// the middle of it, then shuffle, a big play button and follow.
    private var middleHeader: some View { Boxed { middleHeaderParts } }
    @ViewBuilder private var middleHeaderParts: some View {
        let following = saved == true, playing = isThisPlaying && model.playing
        VStack(spacing: 18) {
            ZStack(alignment: .bottom) {
                Cover(url: info.picture ?? headerItem.cover, radius: 0)
                    .frame(height: 400).clipped().accessibilityHidden(true)
                LinearGradient(stops: [.init(color: theme.background.opacity(0.35), location: 0), .init(color: .clear, location: 0.3),
                                       .init(color: .clear, location: 0.5), .init(color: theme.background.under(theme.foot, 0.3), location: 0.97)], startPoint: .top, endPoint: .bottom)
                Text(item.name).font(theme.title(.largeTitle, .largeTitle)).titled(theme)
                    .foregroundStyle(theme.text).multilineTextAlignment(.center)
                    .lineLimit(2).minimumScaleFactor(0.6)
                    .padding(.horizontal, 24)
                    .background(GeometryReader { geo in
                        Color.clear.preference(key: TitleBottom.self, value: geo.frame(in: .named("page")).maxY)
                    })
                    .accessibilityAddTraits(.isHeader)
            }
            HStack(spacing: 26) {
                Button(action: shufflePlay) { side("shuffle", lit: isThisPlaying && model.shuffle) }
                    .accessibilityIdentifier("itemShuffleButton").accessibilityLabel("Shuffle")
                    .accessibilityValue(isThisPlaying && model.shuffle ? "On" : "Off")
                    .disabled(tracks.isEmpty)
                Button(action: playOrPause) {
                    Image(systemName: playing ? "pause.fill" : "play.fill").font(.system(size: 30, weight: .bold))
                        .foregroundStyle(theme.background)
                        .frame(width: 72, height: 72).background(theme.text, in: Circle())
                        .contentTransition(.symbolEffect(.replace))
                }
                .accessibilityLabel(playing ? "Pause" : "Play").accessibilityIdentifier("itemPlayButton")
                .disabled(tracks.isEmpty)
                Button { Task { await toggleSaved() } } label: { side(theme.mark.symbol(following), lit: following) }
                    .accessibilityLabel(following ? "Following" : "Follow").accessibilityIdentifier("artistFollow")
                    .disabled(saved == nil)
            }
            .buttonStyle(CleanTapStyle(pressedOpacity: 1))
        }
        .padding(.bottom, 20)
        .onPreferenceChange(TitleBottom.self) { titleInBar = $0 < 100 }
    }

    private func side(_ symbol: String, lit: Bool) -> some View {
        Image(systemName: symbol).font(.body.weight(.semibold))
            .foregroundStyle(lit ? theme.switchOn : theme.text)
            .contentTransition(.symbolEffect(.replace))
            .frame(width: 48, height: 48).background(theme.tile.opacity(0.7), in: Circle())
    }

    private var tint: Color { (theme.tintsFromCover ? headerTint : nil) ?? theme.tile }

    /// "Album · 2024", then the song count and length.
    private var kindLine: String {
        var parts: [String] = []
        switch item.kind {
        case .album: parts.append(info.year.map { "Album · \($0)" } ?? "Album")
        case .playlist, .liked: break
        case .artist: break
        }
        if !meta.isEmpty { parts.append(meta) }
        return parts.joined(separator: " · ")
    }

    /// Who made it: a round photo and the name, each artist opening their page.
    private var ownerRow: some View { Boxed { ownerRowParts } }
    @ViewBuilder private var ownerRowParts: some View {
        let links = artistLinks
        if !links.isEmpty {
            HStack(spacing: 8) {
                Cover(url: info.ownerPhoto, radius: 1000).frame(width: 26, height: 26).accessibilityHidden(true)
                HStack(spacing: 0) {
                    ForEach(Array(links.enumerated()), id: \.offset) { i, artist in
                        if i > 0 { Text(", ").foregroundStyle(theme.dim) }
                        NavigationLink(value: artist.item) {
                            Text(artist.name).foregroundStyle(theme.text).lineLimit(1)
                        }
                        .buttonStyle(CleanTapStyle())
                        .accessibilityHint("Opens the artist")
                        .accessibilityIdentifier("albumArtist-\(artist.id)")
                    }
                }
                .font(.subheadline.weight(.bold))
                .lineLimit(1)
            }
        } else if item.kind == .playlist {
            HStack(spacing: 8) {
                Cover(url: info.ownerPhoto, radius: 1000).frame(width: 26, height: 26).accessibilityHidden(true)
                Text(item.by)
                    .font(.subheadline.weight(.bold)).foregroundStyle(theme.text).lineLimit(1)
            }
        }
    }

    /// Add to library (or Follow), share and more on the left; shuffle and
    /// the big play button on the right.
    private var actionRow: some View { Boxed { actionRowParts } }
    @ViewBuilder private var actionRowParts: some View {
        HStack(spacing: 14) {
            listActions
            Spacer()
            Button(action: shufflePlay) {
                ModeIcon(symbol: "shuffle", on: isThisPlaying && model.shuffle, color: theme.switchOn, off: theme.dim)
                    .font(.title2.weight(.semibold))
            }
            .accessibilityIdentifier("itemShuffleButton")
            .accessibilityLabel("Shuffle")
            .accessibilityValue(isThisPlaying && model.shuffle ? "On" : "Off")
            .disabled(tracks.isEmpty)
            Button(action: playOrPause) {
                let metal = theme.playButton == .metal, square = theme.playButton == .square || theme.oneShape
                Image(systemName: isThisPlaying && model.playing ? "pause.fill" : "play.fill")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(metal ? MetalFace.ink : theme.switchOn.ink(preferring: .black))
                    .frame(width: 56, height: 56)
                    .background { if metal { MetalFace() } else if square { theme.block(56).fill(theme.switchOn) } else { Circle().fill(theme.switchOn) } }
                    .editorPart(.colours, "screen-play")
                    .contentTransition(.symbolEffect(.replace))
            }
            .accessibilityLabel(isThisPlaying && model.playing ? "Pause" : "Play")
            .accessibilityIdentifier("itemPlayButton")
            .disabled(tracks.isEmpty)
        }
        .buttonStyle(CleanTapStyle(pressedOpacity: 1))
    }

    private func playOrPause() {
        if isThisPlaying { model.togglePause() }
        else { model.play(tracks: ordered, start: 0, from: item.name, source: item, more: loadingMore, whole: true) }
    }

    /// Playing this list already: the button is a switch, like the one on
    /// Now Playing, so it can turn shuffle off too.
    private func shufflePlay() {
        if isThisPlaying { model.toggleShuffle() }
        else { model.play(tracks: ordered, start: FreshShuffle.start(in: tracks), shuffled: true, from: item.name, source: item, more: loadingMore, whole: true) }
    }

    /// Follow or save, the "…" and the order: the same on every layout.
    @ViewBuilder private var listActions: some View {
            if item.kind == .artist {
                Button { Task { await toggleSaved() } } label: {
                    Text(saved == true ? "Following" : "Follow")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(theme.text)
                        .padding(.horizontal, 16).frame(height: 32)
                        .overlay(Capsule().stroke(theme.dim, lineWidth: 1))
                        .hitTarget()
                }
                .accessibilityIdentifier("artistFollow")
                .disabled(saved == nil)
            } else if item.kind != .liked, !isMine {
                Button { Task { await toggleSaved() } } label: {
                    Image(systemName: saved == true ? "checkmark.circle.fill" : "plus.circle")
                        .font(.title2)
                        .foregroundStyle(saved == true ? theme.switchOn : theme.dim)
                        .contentTransition(.symbolEffect(.replace))
                        .hitTarget()
                }
                .accessibilityLabel(saved == true ? "Remove from Your Library" : "Add to Your Library")
                .accessibilityIdentifier("itemSave")
                .disabled(saved == nil)
            }
            Menu { pageMenu } label: {
                Image(systemName: "ellipsis").font(.title3.weight(.semibold)).foregroundStyle(theme.dim).hitTarget()
            }
            .accessibilityLabel("More")
            .accessibilityIdentifier("itemMore")
            if shared {
                Menu {
                    Picker("Sort by", selection: Binding(get: { sort }, set: { pickedSort = $0; ListSort.save($0, for: key) })) {
                        ForEach(ListSort.allCases) { Text($0 == .own && item.kind == .liked ? "Last added" : $0.name).tag($0) }
                    }
                } label: {
                    Image(systemName: "arrow.up.arrow.down").font(.title3.weight(.semibold))
                        .foregroundStyle(sort == .own ? theme.dim : theme.switchOn).hitTarget()
                }
                .accessibilityLabel("Sort")
                .accessibilityValue(sort.name)
                .accessibilityIdentifier("itemSort")
                .disabled(tracks.isEmpty)
            }
    }

    @ViewBuilder private var pageMenu: some View {
        if !tracks.isEmpty {
            Button { Haptics.tick(); tracks.forEach { model.addToQueue($0) } } label: { Label("Add to queue", systemImage: "text.badge.plus") }
        }
        if item.kind == .album, let first = artistLinks.first {
            Button { model.openArtist(artistLinks) } label: { Label("Go to artist", systemImage: "music.mic") }
        }
        PinButton(item: item)
        if item.kind == .artist { ArtistAsideButton(artist: ArtistRef(id: item.id, name: item.name)) }
        // Beside this menu there.
        if !middle, let url = ItemPlayer.shareURL(item) {
            ShareLink(item: url) { Label("Share", systemImage: "square.and.arrow.up") }
        }
        if isMine {
            Divider()
            Button { afterMenu { typedName = newName ?? item.name; renaming = true } } label: { Label("Rename", systemImage: "pencil") }
                .accessibilityIdentifier("renamePlaylist")
            Button { afterMenu { ordering = true } } label: { Label("Change order", systemImage: "line.3.horizontal") }
                .disabled(tracks.count < 2)
                .accessibilityIdentifier("orderPlaylist")
            Button(role: .destructive) { afterMenu { confirmDelete = true } } label: { Label("Delete playlist", systemImage: "trash") }
                .accessibilityIdentifier("deletePlaylist")
        }
    }

    private func toggleSaved() async {
        guard let was = saved else { return }
        saved = !was
        Haptics.success()
        do {
            try await api.setSaved(item, !was)
            let what = item.kind == .artist ? (was ? "Unfollowed \(item.name)" : "Following \(item.name)")
                                            : (was ? "Removed from Your Library" : "Added to Your Library")
            model.say(what, icon: was ? "minus.circle" : "checkmark.circle.fill")
            await library.load(api: api, force: true)
        } catch {
            saved = was
            Haptics.warning()
            model.say(AppModel.plain(error), icon: "exclamationmark.circle")
        }
    }

    private func loadTint() async {
        if theme.home == .bands { own = CoverColours.known(headerItem); own = await CoverColours.of(headerItem) ?? own }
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

    private func load(again: Bool = false) async {
        if item.kind == .artist, item.cover == nil, artistCover == nil {
            artistCover = (try? await api.artistInfo(id: item.id))?.cover
        }
        if shared {
            loads.load(item, api: api, again: again)
            return
        }
        if previewing, !api.has(item) {
            // The theme editor's picture: the album's songs already here.
            let here = model.queue.filter { $0.albumId == item.id }
            ownTracks = here.isEmpty ? [model.nowTrack].compactMap { $0 } : here
            ownLoading = false
            return
        }
        ownRun += 1
        let run = ownRun
        ownLoading = true
        ownError = nil
        defer { if run == ownRun { ownLoading = false } }
        do {
            let found = item.kind == .album ? try await api.albumTracks(item) : try await api.artistTracks(item.name)
            if run == ownRun { ownTracks = found }
        } catch {
            if run == ownRun { ownError = error.localizedDescription }
        }
    }
}

/// An artist's releases as rows you swipe sideways: Albums, Singles and
/// EPs, Compilations, Appears On. Empty rows don't show.
struct ArtistShelves: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var api: SpotifyAPI
    let artistId: String
    /// Where the newest record is shown instead of here.
    var newest: Binding<NewestRecord>? = nil
    struct Shelf: Identifiable { let name: String; let items: [MusicItem]; var id: String { name } }
    @State private var shelves: [Shelf] = []
    @State private var loading = true
    @State private var problem: String?
    /// Goes up with each Try again, which starts over.
    @State private var run = 0

    private static let groups = [("Albums", "album"), ("Singles and EPs", "single"), ("Compilations", "compilation"), ("Appears On", "appears_on")]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if loading {
                LoadingNotice { run += 1 }
            } else if let problem {
                Notice(text: problem) { run += 1 }
            }
            if newest == nil, let latest = Self.latest(shelves) { LatestRelease(album: latest) }
            ForEach(shelves) { shelf in
                Heading(shelf.name)
                    .padding(.horizontal, 16).padding(.top, 22).padding(.bottom, 10)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(shelf.items) { album in
                            NavigationLink(value: album) {
                                VStack(alignment: .leading, spacing: 6) {
                                    ItemCover(item: album, radius: 6).frame(width: 140, height: 140)
                                    Text(album.name).font(.footnote.weight(.semibold)).foregroundStyle(theme.text).lineLimit(2)
                                    Text(album.year ?? album.subtitle).font(.caption).foregroundStyle(theme.dim).lineLimit(1)
                                }
                                .frame(width: 140, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(CleanTapStyle())
                            .accessibilityIdentifier("shelf-\(album.id)")
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .accessibilityIdentifier("shelf-\(shelf.name)")
            }
        }
        .task(id: "\(artistId) \(run)") { await load() }
    }

    /// The newest album or single of their own. Dates as Spotify writes them sort as words.
    static func latest(_ shelves: [Shelf]) -> MusicItem? {
        shelves.prefix { $0.name == groups[0].0 || $0.name == groups[1].0 }.flatMap(\.items)
            .filter { $0.released != nil }.max { ($0.released ?? "") < ($1.released ?? "") }
    }

    private func load() async {
        loading = true
        problem = nil
        var found: [Shelf] = []
        for (name, group) in Self.groups {
            do {
                let items = try await api.artistAlbums(id: artistId, groups: group)
                if !items.isEmpty { found.append(Shelf(name: name, items: items)) }
            } catch {
                if Task.isCancelled { return }
                // The same trouble would meet the other rows: show what came.
                problem = error.localizedDescription
                break
            }
        }
        if Task.isCancelled { return }
        shelves = found
        loading = false
        newest?.wrappedValue = Self.latest(found).map { .found($0) } ?? .none
    }
}

enum NewestRecord { case looking, found(MusicItem), none }

/// The newest record in a card of its own. Its room is there from the start,
/// so the songs under it don't jump when it comes.
private struct NewestCard: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var api: SpotifyAPI
    @EnvironmentObject private var library: Library
    let record: NewestRecord
    /// Kept by the button here, before the library is read again.
    @State private var kept = false

    var body: some View {
        switch record {
        case .none: EmptyView()
        case .looking: card(nil)
        case .found(let album): card(album)
        }
    }

    private func card(_ album: MusicItem?) -> some View {
        HStack(spacing: 0) {
            if let album {
                NavigationLink(value: album) { words(album) }
                    .buttonStyle(CleanTapStyle()).itemMenu(album).accessibilityIdentifier("latestRelease")
                keep(album)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 120)
        .background(theme.tile.opacity(0.55), in: RoundedRectangle(cornerRadius: max(theme.tileRadius, 12), style: .continuous))
        .padding(.horizontal, 16).padding(.bottom, 14)
    }

    private func words(_ album: MusicItem) -> some View {
        HStack(spacing: 12) {
            ItemCover(item: album, radius: 10).frame(width: 96, height: 96)
            VStack(alignment: .leading, spacing: 3) {
                if let day = PageInfo.date(album.released ?? "", precision: album.released?.count == 10 ? "day" : album.released?.count == 7 ? "month" : "year") {
                    Text(day).font(.footnote).foregroundStyle(theme.dim)
                }
                Text(album.name).font(.subheadline.weight(.semibold)).foregroundStyle(theme.text).lineLimit(2).multilineTextAlignment(.leading)
                if let songs = album.count { Text("\(songs) song\(songs == 1 ? "" : "s")").font(.footnote).foregroundStyle(theme.dim) }
            }
            Spacer(minLength: 0)
        }
        .padding(12).contentShape(Rectangle())
    }

    private func keep(_ album: MusicItem) -> some View {
        let has = kept || library.albums.contains { $0.id == album.id }
        return Button {
            kept = true
            Haptics.success()
            Task {
                do {
                    try await api.setSaved(album, true)
                    model.say("Added to Your Library", icon: "checkmark.circle.fill")
                    await library.load(api: api, force: true)
                } catch {
                    kept = false
                    Haptics.warning()
                    model.say(AppModel.plain(error), icon: "exclamationmark.circle")
                }
            }
        } label: {
            Image(systemName: has ? "checkmark" : "plus").font(.body.weight(.semibold)).foregroundStyle(theme.text)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 34, height: 34).background(theme.text.opacity(0.12), in: Circle()).hitTarget()
        }
        .buttonStyle(CleanTapStyle(pressedOpacity: 1))
        .disabled(has)
        .padding(.trailing, 12)
        .accessibilityLabel(has ? "In Your Library" : "Add to Your Library")
        .accessibilityIdentifier("keepLatest")
    }
}

/// The artist's newest record, bigger than the rows below it.
private struct LatestRelease: View {
    @Environment(\.theme) private var theme
    let album: MusicItem

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Heading("Latest release").padding(.top, 22).padding(.bottom, 10)
            NavigationLink(value: album) {
                HStack(spacing: 14) {
                    ItemCover(item: album, radius: 6).frame(width: 104, height: 104)
                    VStack(alignment: .leading, spacing: 4) {
                        if let day = PageInfo.date(album.released ?? "", precision: album.released?.count == 10 ? "day" : album.released?.count == 7 ? "month" : "year") {
                            Text(day).font(.caption).foregroundStyle(theme.dim)
                        }
                        Text(album.name).font(.headline).foregroundStyle(theme.text).lineLimit(2)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").accessibilityHidden(true).font(.footnote.weight(.semibold)).foregroundStyle(theme.dim)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(CleanTapStyle())
            .itemMenu(album)
            .accessibilityIdentifier("latestRelease")
        }
        .padding(.horizontal, 16)
    }
}

/// Playlists and Liked Songs can be long: a find field. Albums don't need one.
private struct FindInList: ViewModifier {
    let on: Bool
    @Binding var text: String
    func body(content: Content) -> some View {
        if on { content.searchable(text: $text, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "Find in playlist") }
        else { content }
    }
}

/// Pulling a playlist or Liked Songs down loads all of it again.
private struct PullToReload: ViewModifier {
    let on: Bool
    let reload: () async -> Void
    func body(content: Content) -> some View {
        if on { content.refreshable { await reload() } } else { content }
    }
}

/// Where the page title ends on screen, to know when it scrolls under the bar.
private struct TitleBottom: PreferenceKey {
    static var defaultValue: CGFloat = .infinity
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = min(value, nextValue()) }
}
