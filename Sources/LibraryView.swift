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
    @State private var section = "Playlists"
    @State private var find = ""

    private static let sorts = ["Your order", "Name", "Creator"]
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
        default: break
        }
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
                        HStack {
                            ForEach(["Playlists", "Albums", "Artists"], id: \.self) { name in
                                Chip(title: name, on: section == name) {
                                    section = name
                                    if name != "Playlists" { Task { await library.loadSections(api: api) } }
                                }
                            }
                            Spacer()
                            Menu {
                                ForEach(Self.sorts, id: \.self) { name in
                                    Button { sortBy = name } label: { Label(name, systemImage: sortName == name ? "checkmark" : "") }
                                }
                            } label: {
                                // On a narrow iPhone only the icon fits beside the chips.
                                ViewThatFits(in: .horizontal) {
                                    Label(sortName, systemImage: "arrow.up.arrow.down").lineLimit(1).fixedSize()
                                    Image(systemName: "arrow.up.arrow.down").frame(width: 44, height: 44)
                                }
                                .font(.subheadline.weight(.semibold))
                                .accessibilityLabel("Sort: \(sortName)")
                            }
                            .foregroundStyle(theme.text)
                        }
                        .padding(.horizontal, 16).padding(.vertical, 8)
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
                        ForEach(items) { item in
                            let isPlaying = model.playingSource?.id == item.id && model.hasTrack
                            NavigationLink(value: item) {
                                HStack(spacing: 14) {
                                    ItemCover(item: item, radius: 4).frame(width: 64, height: 64).editorPart(.cover, "screen-tile")
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.name).font(.body.weight(.semibold)).lineLimit(1)
                                            .foregroundStyle(isPlaying ? theme.switchOn : theme.text)
                                            .editorPart(.title, "screen-text")
                                        Text(item.subtitle).font(.subheadline).foregroundStyle(theme.dim).lineLimit(1).editorPart(.buttons, "screen-dim")
                                    }
                                    Spacer(minLength: 0)
                                    if isPlaying {
                                        Image(systemName: "speaker.wave.2.fill").font(.footnote).foregroundStyle(theme.switchOn).editorPart(.seek, "screen-accent")
                                    }
                                }
                                .padding(.horizontal, 16).padding(.vertical, 7)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(CleanTapStyle())
                            .itemMenu(item)
                        }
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
