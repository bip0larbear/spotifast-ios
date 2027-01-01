import SwiftUI

/// Which of Library's lists a page shows.
struct LibraryPart: Hashable {
    let name: String
    static let all = ["Playlists", "Albums", "Artists"]
    var symbol: String { name == "Albums" ? "square.stack" : name == "Artists" ? "music.mic" : "music.note.list" }
}

struct LibraryView: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var api: SpotifyAPI
    @EnvironmentObject private var auth: SpotifyAuth
    @EnvironmentObject private var library: Library
    @Binding var showSettings: Bool
    @State private var section = "Playlists"
    @State private var find = ""
    private var finding: Bool { !find.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        PageStack {
            ScrollView {
                if !auth.connected {
                    ConnectCard()
                } else if library.playlists.isEmpty, let error = library.error {
                    Notice(text: error) { Task { await library.load(api: api, force: true) } }
                } else if theme.library == .tabs {
                    LibraryList(section: $section, find: find)
                } else if finding {
                    // All three lists at once: there are no tabs to choose with.
                    LibraryList(section: .constant(""), find: find)
                        .task { await library.loadSections(api: api) }
                } else {
                    LibraryMenu()
                }
                // Room for the mini player and tab bar, so the last row can scroll clear of them.
                BarSpacer()
            }
            .refreshable {
                await library.load(api: api, force: true)
                if section != "Playlists" { await library.loadSections(api: api, force: true) }
            }
            .background(alignment: .top) { if theme.homeWash { HomeWash().ignoresSafeArea() } }
            .pageBackground()
            .darkBar(theme)
            .navigationTitle("Your Library")
            // On the gear's own line where Home's is: a whole row more of records.
            .toolbarTitleDisplayMode(theme.home == .bands || theme.home == .now ? .inlineLarge : .automatic)
            .searchable(text: $find, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "Find in your library")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    BarIcon(systemName: "gearshape", label: "Settings") { showSettings = true }
                }
            }
            .hiddenWhenTabAway()
            .navigationDestination(for: MusicItem.self) { ItemView(item: $0).cleanBack().modifier(OwnColours(item: $0)) }
            .navigationDestination(for: LibraryPart.self) { LibraryPage(part: $0).cleanBack() }
        }
    }
}

/// Library as a menu: a row for each list, then your playlists.
private struct LibraryMenu: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var library: Library
    private var icons: Bool { theme.library == .menu }

    var body: some View {
        let lists = Pins.shared.first(LibraryRecents.sorted(library.playlists))
        LazyVStack(alignment: .leading, spacing: 0) {
            NavigationLink(value: MusicItem.liked) { row("Liked Songs", theme.mark == .plus ? "heart" : theme.mark.symbol(false)) }.buttonStyle(CleanTapStyle())
            ForEach(LibraryPart.all, id: \.self) { name in
                let part = LibraryPart(name: name)
                NavigationLink(value: part) { row(name, part.symbol) }.buttonStyle(CleanTapStyle())
                    .accessibilityIdentifier("libraryMenu-\(name)")
            }
            if !lists.isEmpty { ShelfTitle("Your playlists") }
            if icons {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 220), spacing: 14, alignment: .top)], spacing: 18) {
                    ForEach(lists.prefix(12)) { LibraryCell(item: $0) }
                }
                .padding(.horizontal, 16)
            } else {
                ForEach(Array(lists.prefix(12).enumerated()), id: \.element.id) { row, item in
                    NavigationLink(value: item) { ItemRow(item: item, row: row, known: true) }.buttonStyle(CleanTapStyle()).itemMenu(item)
                }
            }
        }
    }

    private func row(_ name: String, _ symbol: String) -> some View {
        HStack(spacing: 16) {
            if icons { Image(systemName: symbol).accessibilityHidden(true).font(.title3).foregroundStyle(theme.switchOn).frame(width: 30) }
            Text(name).font(icons ? .title3 : theme.title(.title3, .title3, grows: false)).textCase(icons ? nil : theme.titleCase)
                .fontDesign(icons ? theme.fontDesign : theme.titleDesign).fontWidth(icons ? theme.fontWidth : theme.titleWidth).foregroundStyle(theme.text)
                .editorPart(.title, "screen-text")
            Spacer()
            Image(systemName: "chevron.right").accessibilityHidden(true).font(.footnote.weight(.semibold)).foregroundStyle(theme.dim)
        }
        .padding(.horizontal, 16).frame(minHeight: 52)
        .overlay(alignment: .bottom) {
            if icons { theme.dim.opacity(0.3).frame(height: 0.5).padding(.leading, 62).accessibilityHidden(true) }
        }
        .contentShape(Rectangle())
    }
}

/// One of the lists on a page of its own, opened from the menu.
private struct LibraryPage: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var api: SpotifyAPI
    @EnvironmentObject private var library: Library
    let part: LibraryPart

    var body: some View {
        ScrollView {
            LibraryList(section: .constant(part.name), find: "", tabs: false)
            BarSpacer()
        }
        .pageBackground()
        .navigationTitle(part.name)
        .navigationBarTitleDisplayMode(.inline)
        .task { if part.name != "Playlists" { await library.loadSections(api: api) } }
    }
}

/// Your playlists, albums or artists, sorted, as rows or covers.
private struct LibraryList: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var api: SpotifyAPI
    @EnvironmentObject private var library: Library
    /// Empty: all of them, for finding.
    @Binding var section: String
    let find: String
    var tabs = true

    @AppStorage("librarySort") private var sortByName = false
    @AppStorage("librarySortBy") private var sortBy = ""
    /// Covers in columns instead of rows, as Spotify's button does.
    @AppStorage("libraryGrid") private var grid = false
    @ObservedObject private var pins = Pins.shared

    private static let sorts = ["Your order", "Recents", "Name", "Creator"]
    private var sortName: String { sortBy.isEmpty ? (sortByName ? "Name" : "Your order") : sortBy }

    private var items: [MusicItem] {
        var base: [MusicItem]
        switch section {
        case "Albums": base = library.albums
        case "Artists": base = library.artists
        case "": base = library.playlists + library.albums + library.artists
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
                .filter { section == "Playlists" || section.isEmpty || $0.kind != .liked }
        }
        return section == "Playlists" ? [MusicItem.liked] + base : base
    }

    private var chips: some View {
        HStack(spacing: 6) {
            ForEach(["Playlists", "Albums", "Artists"], id: \.self) { name in
                Chip(title: name, on: section == name) {
                    section = name
                    if name != "Playlists" { Task { await library.loadSections(api: api) } }
                }
            }
        }
    }

    var body: some View {
        LazyVStack(spacing: 0) {
            // Tight, so the chips and both buttons fit the narrowest iPhone.
            HStack(spacing: 6) {
                if tabs, !section.isEmpty {
                    // A wide font or large text: the chips scroll rather than push the row off the edge.
                    ViewThatFits(in: .horizontal) {
                        // All of them before the order's name, which has its icon too.
                        chips
                        ScrollView(.horizontal, showsIndicators: false) { chips.padding(.trailing, 18) }
                            // Fading, not cut off: there's more that way.
                            .mask { HStack(spacing: 0) { Color.black; LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 18) } }
                    }
                    .layoutPriority(1)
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
            if section != "Playlists", !section.isEmpty, items.isEmpty {
                if let error = library.sectionError {
                    Notice(text: error) { Task { await library.loadSections(api: api, force: true) } }
                } else {
                    Notice(text: section == "Albums" ? "Albums you save show up here."
                           : api.auth.canFollow ? "Artists you follow show up here." : "To see the artists you follow, connect your library again in Settings.")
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
            } else if theme.home == .bands {
                // As on Home: every one in its own cover's colour.
                ForEach(items) { CoverBand(item: $0, tall: false, quiet: true) }
            } else { ForEach(Array(items.enumerated()), id: \.element.id) { row, item in
                    NavigationLink(value: item) { ItemRow(item: item, row: row, known: true) }
                .buttonStyle(CleanTapStyle())
                .itemMenu(item)
            } }
        }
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
                        Text(item.by).font(.caption).foregroundStyle(theme.dim).lineLimit(1).editorPart(.colours, "screen-dim")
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
