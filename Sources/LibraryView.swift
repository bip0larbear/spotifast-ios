import SwiftUI

struct LibraryView: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var api: SpotifyAPI
    @EnvironmentObject private var auth: SpotifyAuth
    @EnvironmentObject private var library: Library
    @Binding var showSettings: Bool

    @AppStorage("librarySort") private var sortByName = false
    @State private var section = "Playlists"

    private var items: [MusicItem] {
        var base: [MusicItem]
        switch section {
        case "Albums": base = library.albums
        case "Artists": base = library.artists
        default: base = library.playlists
        }
        if sortByName { base = base.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending } }
        return section == "Playlists" ? [MusicItem.liked] + base : base
    }

    var body: some View {
        NavigationStack {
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
                                Button { sortByName = false } label: { Label("Your order", systemImage: sortByName ? "" : "checkmark") }
                                Button { sortByName = true } label: { Label("Name", systemImage: sortByName ? "checkmark" : "") }
                            } label: {
                                Label(sortByName ? "Name" : "Your order", systemImage: "arrow.up.arrow.down").font(.subheadline.weight(.semibold))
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
                        ForEach(items) { item in
                            NavigationLink(value: item) {
                                HStack(spacing: 14) {
                                    ItemCover(item: item, radius: 4).frame(width: 64, height: 64)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.name).font(.body.weight(.semibold)).lineLimit(1)
                                        Text(item.subtitle).font(.subheadline).foregroundStyle(theme.dim).lineLimit(1)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 16).padding(.vertical, 7)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .refreshable {
                await library.load(api: api, force: true)
                if section != "Playlists" { await library.loadSections(api: api, force: true) }
            }
            .background(theme.background)
            .navigationTitle("Your Library")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: { Image(systemName: "gearshape").foregroundStyle(theme.text) }
                }
            }
            .navigationDestination(for: MusicItem.self) { ItemView(item: $0) }
        }
    }
}
