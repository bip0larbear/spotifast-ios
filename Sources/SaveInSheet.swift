import SwiftUI

/// "Save in": where a song is kept. Liked Songs first, then your playlists,
/// each with a tick if the song is already there. Tick and untick as many as
/// you like; Done saves them all at once, with Undo. Search, sort and a new
/// playlist sit at the top, as in Spotify.
struct SaveInSheet: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var api: SpotifyAPI
    @EnvironmentObject private var library: Library
    let track: Track

    enum Sort: String, CaseIterable, Identifiable {
        case recent = "Recents", az = "A–Z", recentlyAdded = "Recently added to"
        var id: String { rawValue }
    }

    @State private var query = ""
    @State private var sort: Sort = .recent
    /// Where the song was when the sheet opened, and where it is ticked now.
    @State private var was: Set<String> = []
    @State private var ticked: Set<String> = []
    @State private var checking = true
    @State private var naming = false
    @State private var newName = ""
    @State private var saving = false

    private static let recentKey = "saveInRecent"
    private var recentIds: [String] { UserDefaults.standard.stringArray(forKey: Self.recentKey) ?? [] }

    private var lists: [MusicItem] {
        var all = library.editablePlaylists
        switch sort {
        case .recent: break
        case .az: all.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case .recentlyAdded:
            let order = recentIds
            all.sort { (order.firstIndex(of: $0.id) ?? .max) < (order.firstIndex(of: $1.id) ?? .max) }
        }
        let q = query.trimmingCharacters(in: .whitespaces)
        return q.isEmpty ? all : all.filter { $0.name.localizedCaseInsensitiveContains(q) }
    }

    /// Playlists you saved into lately, shown above the rest.
    private var recentLists: [MusicItem] {
        guard query.isEmpty, sort == .recent else { return [] }
        let all = library.editablePlaylists
        return recentIds.prefix(3).compactMap { id in all.first { $0.id == id } }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    songHeader
                    Button { newName = ""; naming = true } label: {
                        HStack(spacing: 14) {
                            Image(systemName: "plus").accessibilityHidden(true).font(.title3.weight(.semibold))
                                .frame(width: 48, height: 48)
                                .background(theme.tile, in: RoundedRectangle(cornerRadius: 6))
                            Text("New playlist").font(.body.weight(.semibold))
                            Spacer()
                        }
                        .foregroundStyle(theme.text)
                        .contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("newPlaylist")
                }
                .listRowBackground(theme.background)

                Section {
                    row(MusicItem.liked)
                }
                .listRowBackground(theme.background)

                if !recentLists.isEmpty {
                    Section {
                        ForEach(recentLists) { row($0, prefix: "recent-") }
                    } header: {
                        Text("Recently added to").foregroundStyle(theme.dim)
                    }
                    .listRowBackground(theme.background)
                }

                Section {
                    ForEach(lists) { row($0) }
                    if lists.isEmpty {
                        Text(query.isEmpty ? "No playlists you can add to yet. Make one with New playlist." : "No playlists called “\(query)”")
                            .font(.subheadline).foregroundStyle(theme.dim)
                    }
                } header: {
                    HStack {
                        Text("Playlists").foregroundStyle(theme.dim)
                        Spacer()
                        Menu {
                            Picker("Sort by", selection: $sort) {
                                ForEach(Sort.allCases) { Text($0.rawValue).tag($0) }
                            }
                        } label: {
                            Label(sort.rawValue, systemImage: "arrow.up.arrow.down")
                                .font(.footnote.weight(.semibold)).lineLimit(1).fixedSize()
                                .foregroundStyle(theme.text)
                        }
                        .accessibilityIdentifier("saveInSort")
                    }
                }
                .listRowBackground(theme.background)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(theme.background.ignoresSafeArea())
            // Not `.searchable`: in a sheet on iOS 26 its opening animation
            // closed the app now and then (an error inside UIKit).
            .safeAreaInset(edge: .top, spacing: 0) {
                FindField(prompt: "Find playlist", text: $query)
                    .accessibilityIdentifier("saveInSearch")
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .background(theme.background)
            }
            .navigationTitle("Save in")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { BarButton("Cancel") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    BarButton(saving ? "Saving…" : "Done", bold: true) { Task { await save() } }
                        .disabled(saving || checking)
                        .accessibilityIdentifier("saveInDone")
                }
            }
            .alert("New playlist", isPresented: $naming) {
                TextField("Name", text: $newName)
                Button("Create") { Task { await create() } }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("A private playlist of your own, with this song in it.")
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .task { await checkWhereItIs() }
    }

    private var songHeader: some View {
        HStack(spacing: 12) {
            Cover(url: track.cover, radius: 4).frame(width: 48, height: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(track.name).font(.headline).foregroundStyle(theme.text).lineLimit(1)
                Text(track.artists).font(.subheadline).foregroundStyle(theme.dim).lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func row(_ item: MusicItem, prefix: String = "") -> some View {
        let on = ticked.contains(item.id)
        return Button {
            if on { ticked.remove(item.id) } else { ticked.insert(item.id) }
            Haptics.tick()
        } label: {
            HStack(spacing: 14) {
                Group {
                    if item.kind == .liked {
                        LinearGradient(colors: [Color(red: 0.27, green: 0.18, blue: 0.95), Color(red: 0.55, green: 0.85, blue: 0.95)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing)
                            .overlay(Image(systemName: theme.mark.badge).foregroundStyle(.white))
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                    } else {
                        Cover(url: item.cover, radius: 6)
                    }
                }
                .frame(width: 48, height: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name).font(.body).foregroundStyle(theme.text).lineLimit(1)
                    Text(detail(item)).font(.caption).foregroundStyle(theme.dim).lineLimit(1)
                }
                Spacer(minLength: 8)
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(on ? theme.switchOn : theme.dim)
            }
            .contentShape(Rectangle())
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(item.name)
        .accessibilityValue(on ? "Saved here" : "Not saved here")
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("saveIn-\(prefix)\(item.id)")
    }

    private func detail(_ item: MusicItem) -> String {
        if item.kind == .liked { return "Your liked songs" }
        if let n = item.count { return n == 1 ? "1 song" : "\(n) songs" }
        return item.subtitle
    }

    /// Liked Songs is asked; playlists are known from their saved song lists
    /// (pages opened before), so no page of Spotify is loaded just to look.
    private func checkWhereItIs() async {
        var found: Set<String> = []
        if await LikedCache.shared.find(track.uri) == true { found.insert(MusicItem.liked.id) }
        for item in library.editablePlaylists {
            if Demo.on {
                if Demo.saved[item.id, default: []].contains(track.uri) { found.insert(item.id) }
            } else if let songs = TrackStore.shared.read(TrackLoads.key(item)), songs.contains(where: { $0.uri == track.uri }) {
                found.insert(item.id)
            }
        }
        was = found
        ticked = found
        checking = false
    }

    private func create() async {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        do {
            let item = try await api.createPlaylist(named: String(name.prefix(100)))
            library.playlists.insert(item, at: 0)
            ticked.insert(item.id)
        } catch {
            model.say("Couldn't make the playlist: \(Redact.text(error.localizedDescription))", icon: "exclamationmark.circle")
        }
    }

    private func apply(_ id: String, _ on: Bool) async throws {
        if id == MusicItem.liked.id { try await api.setLiked(track.uri, on) }
        else if on { try await api.addToPlaylist(id, uri: track.uri) }
        else { try await api.removeFromPlaylist(id, uri: track.uri) }
    }

    private func name(_ id: String) -> String {
        id == MusicItem.liked.id ? "Liked Songs" : library.playlists.first { $0.id == id }?.name ?? "playlist"
    }

    private func save() async {
        let added = ticked.subtracting(was), removed = was.subtracting(ticked)
        guard !added.isEmpty || !removed.isEmpty else { dismiss(); return }
        saving = true
        defer { saving = false }
        var done: [(String, Bool)] = []
        do {
            for id in added { try await apply(id, true); done.append((id, true)) }
            for id in removed { try await apply(id, false); done.append((id, false)) }
        } catch {
            model.say("Couldn't save everywhere: \(Redact.text(error.localizedDescription))", icon: "exclamationmark.circle")
        }
        let recent = (Array(added.filter { $0 != MusicItem.liked.id }) + recentIds).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        UserDefaults.standard.set(Array(recent.prefix(10)), forKey: Self.recentKey)
        NotificationCenter.default.post(name: .savedPlacesChanged, object: track.uri)

        let text: String
        if done.count == 1, let one = done.first { text = one.1 ? "Saved in \(name(one.0))" : "Removed from \(name(one.0))" }
        else { text = "Saved in \(ticked.count) \(ticked.count == 1 ? "place" : "places")" }
        let undo = done
        model.say(text, icon: "checkmark.circle.fill") { [api, track] in
            Task { @MainActor in
                for (id, on) in undo.reversed() {
                    if id == MusicItem.liked.id { try? await api.setLiked(track.uri, !on) }
                    else if on { try? await api.removeFromPlaylist(id, uri: track.uri) }
                    else { try? await api.addToPlaylist(id, uri: track.uri) }
                }
                NotificationCenter.default.post(name: .savedPlacesChanged, object: track.uri)
            }
        }
        dismiss()
    }
}

extension Notification.Name {
    /// A song was added to or removed from Liked Songs or a playlist.
    static let savedPlacesChanged = Notification.Name("savedPlacesChanged")
}
