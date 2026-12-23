import SwiftUI

struct LibraryView: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var api: SpotifyAPI
    @EnvironmentObject private var auth: SpotifyAuth
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var model: AppModel
    @Binding var showSettings: Bool

    @AppStorage("librarySort") private var sortByName = false
    @AppStorage("librarySortBy") private var sortBy = ""
    /// Covers in columns instead of rows, as Spotify's button does.
    @AppStorage("libraryGrid") private var grid = false
    @ObservedObject private var pins = Pins.shared
    @State private var section = "Playlists"
    @State private var find = ""

    private static let sorts = ["Your order", "Recents", "Name", "Creator"]
    private var sortName: String { sortBy.isEmpty ? (sortByName ? "Name" : "Your order") : sortBy }

    private var items: [MusicItem] {
        var base: [MusicItem]
        switch section {
        case "Albums": base = library.albums
        case "Artists": base = library.artists
        default: base = library.playlists
        }
        switch sortName {
        case "Name": base = base.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case "Creator": base = base.sorted { $0.subtitle.localizedCaseInsensitiveCompare($1.subtitle) == .orderedAscending }
        case "Recents": base = LibraryRecents.sorted(base)
        default: break
        }
        base = pins.first(base)
        let q = find.trimmingCharacters(in: .whitespaces)
        if !q.isEmpty {
            return ([MusicItem.liked] + base).filter { $0.name.localizedCaseInsensitiveContains(q) || $0.subtitle.localizedCaseInsensitiveContains(q) }
                .filter { section == "Playlists" || $0.kind != .liked }
        }
        return section == "Playlists" ? [MusicItem.liked] + base : base
    }

    var body: some View {
        PageStack {
            ScrollView {
                if !auth.connected {
                    ConnectCard(showSettings: $showSettings)
                } else if library.playlists.isEmpty, let error = library.error {
                    Notice(text: error) { Task { await library.load(api: api, force: true) } }
                } else {
                    LazyVStack(spacing: 0) {
                        // Tight, so the chips and both buttons fit the narrowest iPhone.
                        HStack(spacing: 6) {
                            ForEach(["Playlists", "Albums", "Artists"], id: \.self) { name in
                                Chip(title: name, on: section == name) {
                                    section = name
                                    if name != "Playlists" { Task { await library.loadSections(api: api) } }
                                }
                            }
                            Spacer(minLength: 0)
                            Menu {
                                ForEach(Self.sorts, id: \.self) { name in
                                    Button { sortBy = name } label: { Label(name, systemImage: sortName == name ? "checkmark" : "") }
                                }
                            } label: {
                                // On a narrow iPhone only the icon fits beside the chips.
                                ViewThatFits(in: .horizontal) {
                                    Label(sortName, systemImage: "arrow.up.arrow.down").lineLimit(1).fixedSize()
                                    Image(systemName: "arrow.up.arrow.down").frame(width: 36, height: 44).contentShape(Rectangle())
                                }
                                .font(.subheadline.weight(.semibold))
                                .accessibilityLabel("Sort: \(sortName)")
                            }
                            .foregroundStyle(theme.text)
                            Button { grid.toggle() } label: {
                                Image(systemName: grid ? "list.bullet" : "square.grid.2x2")
                                    .font(.subheadline.weight(.semibold)).foregroundStyle(theme.text)
                                    .frame(width: 38, height: 44).contentShape(Rectangle())
                            }
                            .buttonStyle(CleanTapStyle(pressedOpacity: 1))
                            .accessibilityLabel(grid ? "Show as a list" : "Show as a grid")
                            .accessibilityIdentifier("libraryLayout")
                        }
                        .padding(.leading, 16).padding(.trailing, 6).padding(.vertical, 8)
                        if section != "Playlists", items.isEmpty {
                            if let error = library.sectionError {
                                Notice(text: error) { Task { await library.loadSections(api: api, force: true) } }
                            } else {
                                Notice(text: section == "Albums" ? "Albums you save show up here." : "Artists you follow show up here.")
                            }
                        }
                        if library.playlists.isEmpty, library.loading, section == "Playlists" {
                            // Grey rows while your playlists arrive.
                            ForEach(0..<8, id: \.self) { _ in
                                HStack(spacing: 14) {
                                    theme.tile.frame(width: 64, height: 64).clipShape(RoundedRectangle(cornerRadius: 4))
                                    VStack(alignment: .leading, spacing: 6) {
                                        theme.tile.frame(width: 160, height: 12).clipShape(Capsule())
                                        theme.tile.frame(width: 100, height: 10).clipShape(Capsule())
                                    }
                                    Spacer()
                                }
                                .opacity(0.6)
                                .padding(.horizontal, 16).padding(.vertical, 7)
                            }
                        }
                        if !find.isEmpty, items.isEmpty {
                            Notice(text: "Nothing in your library matches \"\(find)\".")
                        }
                        if grid {
                            // Three across on an iPhone, more on an unfolded one or an iPad.
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104, maximum: 170), spacing: 12, alignment: .top)], spacing: 16) {
                                ForEach(items) { LibraryCell(item: $0) }
                            }
                            .padding(.horizontal, 16).padding(.top, 4)
                        } else { ForEach(Array(items.enumerated()), id: \.element.id) { row, item in
                            let isPlaying = model.playingSource?.id == item.id && model.hasTrack
                            NavigationLink(value: item) {
                                HStack(spacing: 14) {
                                    ItemCover(item: item, radius: 4).frame(width: 64, height: 64).editorPart(.cover, "screen-tile")
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.name).font(.body.weight(.semibold)).lineLimit(1)
                                            .foregroundStyle(isPlaying ? theme.switchOn : theme.text)
                                            .editorPart(.title, "screen-text")
                                        HStack(spacing: 5) {
                                            if pins.has(item) { PinMark() }
                                            Text(item.subtitle).font(.subheadline).foregroundStyle(theme.dim).lineLimit(1).editorPart(.buttons, "screen-dim")
                                        }
                                    }
                                    Spacer(minLength: 0)
                                    if isPlaying {
                                        PlayingBars().editorPart(.seek, "screen-accent")
                                    }
                                }
                                .padding(.horizontal, 16).padding(.vertical, 7)
                                .modifier(Striped(row: row))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(CleanTapStyle())
                            .itemMenu(item)
                        } }
                    }
                }
                // Room for the mini player and tab bar, so the last row can scroll clear of them.
                BarSpacer()
            }
            .refreshable {
                await library.load(api: api, force: true)
                if section != "Playlists" { await library.loadSections(api: api, force: true) }
            }
            .background(theme.background)
            .navigationTitle("Your Library")
            .searchable(text: $find, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "Find in your library")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    BarIcon(systemName: "gearshape", label: "Settings") { showSettings = true }
                }
            }
            .hiddenWhenTabAway()
            .navigationDestination(for: MusicItem.self) { ItemView(item: $0).cleanBack() }
        }
    }
}

/// The pin beside what is kept at the top.
private struct PinMark: View {
    @Environment(\.theme) private var theme
    var body: some View {
        Image(systemName: "pin.fill").font(.caption2).rotationEffect(.degrees(45))
            .foregroundStyle(theme.switchOn).accessibilityLabel("Pinned")
    }
}

/// One playlist, album or artist in Library's grid.
private struct LibraryCell: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var pins = Pins.shared
    let item: MusicItem

    var body: some View {
        let isPlaying = model.playingSource?.id == item.id && model.hasTrack
        NavigationLink(value: item) {
            VStack(alignment: item.kind == .artist ? .center : .leading, spacing: 4) {
                ItemCover(item: item, radius: 4).aspectRatio(1, contentMode: .fit).editorPart(.cover, "screen-tile")
                Text(item.name).font(.footnote.weight(.semibold)).lineLimit(2)
                    .multilineTextAlignment(item.kind == .artist ? .center : .leading)
                    .foregroundStyle(isPlaying ? theme.switchOn : theme.text)
                    .editorPart(.title, "screen-text")
                if item.kind != .artist {
                    HStack(spacing: 4) {
                        if pins.has(item) { PinMark() }
                        Text(item.subtitle).font(.caption).foregroundStyle(theme.dim).lineLimit(1).editorPart(.buttons, "screen-dim")
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: item.kind == .artist ? .center : .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(CleanTapStyle())
        .itemMenu(item)
        .accessibilityIdentifier("cell-\(item.id)")
    }
}

/// When you last played each playlist, album or artist from this phone, for
/// Library's Recents order. Only ids and times, the newest 300, on this phone.
enum LibraryRecents {
    static let key = "libraryRecents"
    static let limit = 300

    static func opened(_ id: String, at now: Date = Date(), in defaults: UserDefaults = .standard) {
        var all = defaults.dictionary(forKey: key) as? [String: Double] ?? [:]
        all[id] = now.timeIntervalSince1970
        if all.count > limit {
            for old in all.sorted(by: { $0.value < $1.value }).prefix(all.count - limit) { all[old.key] = nil }
        }
        defaults.set(all, forKey: key)
    }

    /// Played ones first, the latest at the top; the rest keep their order.
    static func sorted(_ items: [MusicItem], in defaults: UserDefaults = .standard) -> [MusicItem] {
        let all = defaults.dictionary(forKey: key) as? [String: Double] ?? [:]
        let played = items.filter { all[$0.id] != nil }.sorted { all[$0.id, default: 0] > all[$1.id, default: 0] }
        return played + items.filter { all[$0.id] == nil }
    }
}
