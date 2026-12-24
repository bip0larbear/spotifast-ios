import SwiftUI

struct QueueView: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var api: SpotifyAPI
    @EnvironmentObject private var library: Library
    @State private var confirmClear = false
    @State private var editing = false
    @State private var naming = false
    @State private var newName = ""

    var body: some View {
        if model.mirroring { RemoteQueue() } else { localQueue }
    }

    private var localQueue: some View { Boxed { localQueueParts } }
    @ViewBuilder private var localQueueParts: some View {
        NavigationStack {
            List {
                if model.queue.isEmpty {
                    Text("Nothing is queued. Play a playlist or an album and its songs show here.")
                        .foregroundStyle(theme.dim).listRowBackground(Color.clear)
                } else {
                    if model.queue.count > model.index + 1 {
                        GestureHint(key: "queue", text: "Touch and hold ≡ to move a song. Swipe left on a song to remove it.")
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }
                    if model.queue.indices.contains(model.index) {
                        Section {
                            row(model.queue[model.index], at: model.index, movable: false)
                            modes
                        } header: { header("Now playing") }
                    }
                    let yours = model.index + 1
                    let rest = yours + model.userQueued
                    if model.userQueued > 0 {
                        Section {
                            ForEach(Array(model.queue.enumerated()).filter { $0.offset >= yours && $0.offset < rest }, id: \.offset) { pair in
                                row(pair.element, at: pair.offset)
                            }
                            .onMove { from, to in
                                model.moveQueue(from: IndexSet(from.map { $0 + yours }), to: to + yours)
                            }
                            .onDelete { offsets in
                                model.removeFromQueue(at: IndexSet(offsets.map { $0 + yours }))
                            }
                        } header: { header("Queued by you") }
                    }
                    Section {
                        ForEach(Array(model.queue.enumerated()).filter { $0.offset >= rest }, id: \.offset) { pair in
                            row(pair.element, at: pair.offset)
                        }
                        .onMove { from, to in
                            model.moveQueue(from: IndexSet(from.map { $0 + rest }), to: to + rest)
                        }
                        .onDelete { offsets in
                            model.removeFromQueue(at: IndexSet(offsets.map { $0 + rest }))
                        }
                    } header: { header(model.playingFrom.isEmpty ? "Next up" : "Next from \(model.playingFrom)") }
                }
            }
            .listStyle(.plain)
            .environment(\.editMode, .constant(editing ? .active : .inactive))
            .scrollContentBackground(.hidden)
            .background(theme.background)
            .navigationTitle("Queue")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { BarButton(editing ? "Done" : "Edit") { withAnimation { editing.toggle() } } }
                ToolbarItem(placement: .bottomBar) {
                    BarButton("Save as playlist") { newName = model.playingFrom.isEmpty ? "Queue" : model.playingFrom; naming = true }
                        .disabled(model.queue.isEmpty || !(api.auth.connected || Demo.on))
                        .accessibilityIdentifier("saveQueue")
                }
                ToolbarItem(placement: .bottomBar) { Spacer() }
                ToolbarItem(placement: .bottomBar) { BarButton("Clear upcoming", role: .destructive) { confirmClear = true }.disabled(model.index + 1 >= model.queue.count) }
                ToolbarItem(placement: .topBarTrailing) { if !editing { BarButton("Close") { dismiss() } } }
            }
        }
        .alert("Save as playlist", isPresented: $naming) {
            TextField("Name", text: $newName)
            Button("Cancel", role: .cancel) {}
            Button("Save") { Task { await saveQueue() } }
        } message: {
            Text("This song and what plays next\(upNext.count == Self.most ? ", the first \(Self.most) songs" : ""), in a private playlist of yours.")
        }
        .confirmationDialog("Remove every song after this one?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Clear \(max(0, model.queue.count - model.index - 1)) songs", role: .destructive) {
                Haptics.thump()
                model.clearUpcoming()
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .tint(theme.text)
    }

    /// Shuffle and repeat change what comes next, so they are here too.
    private var modes: some View {
        HStack(spacing: 10) {
            mode("Shuffle", "shuffle", on: model.shuffle, value: model.shuffle ? "On" : "Off", id: "queueShuffle") { model.toggleShuffle() }
            mode(model.repeatMode == 2 ? "Repeat song" : "Repeat", model.repeatMode == 2 ? "repeat.1" : "repeat", on: model.repeatMode != 0,
                 value: ["Off", "All", "One"][model.repeatMode], id: "queueRepeat") { model.cycleRepeat() }
        }
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private func mode(_ title: String, _ symbol: String, on: Bool, value: String, id: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol).font(.subheadline.weight(.semibold)).lineLimit(1)
                .foregroundStyle(on ? theme.switchOn : theme.text)
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(theme.tile, in: RoundedRectangle(cornerRadius: theme.tileRadius, style: .continuous))
                .contentShape(Rectangle())
        }
        // Of its own, or a list row fires both.
        .buttonStyle(CleanTapStyle())
        .accessibilityValue(value)
        .accessibilityIdentifier(id)
    }

    /// Enough for a day of music, and few requests to Spotify.
    private static let most = 500
    private var upNext: [String] {
        guard model.queue.indices.contains(model.index) else { return [] }
        return model.queue[model.index...].prefix(Self.most).map(\.uri)
    }

    private func saveQueue() async {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines), songs = upNext
        guard !name.isEmpty, !songs.isEmpty else { return }
        do {
            let item = try await api.createPlaylist(named: String(name.prefix(100)))
            library.playlists.insert(item, at: 0)
            try await api.addToPlaylist(item.id, uris: songs)
            Haptics.success()
            model.say("Saved to \(item.name)", icon: "checkmark.circle.fill")
        } catch {
            Haptics.warning()
            model.say(AppModel.plain(error), icon: "exclamationmark.circle")
        }
    }

    /// A section title on a solid background, so rows don't show through it
    /// while it stays pinned at the top.
    private func header(_ title: String) -> some View {
        Text(title)
            .font(.subheadline.weight(.bold))
            .foregroundStyle(theme.text)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16).padding(.vertical, 8)
            .background(theme.background)
            .listRowInsets(EdgeInsets())
    }

    private func row(_ track: Track, at offset: Int, movable: Bool = true) -> some View {
        HStack(spacing: 4) {
            Button { model.jump(to: offset) } label: { TrackRow(track: track, swipes: false) }
                .buttonStyle(CleanTapStyle(pressedOpacity: 1))
            if movable { DragHandle(color: theme.dim) }
        }
        .listRowBackground(theme.background)
    }
}


/// The queue of the device the phone is working as a remote: what Spotify
/// says plays next there. Spotify lets an app add to it but not move or
/// remove songs, so this list is to look at.
struct RemoteQueue: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var api: SpotifyAPI
    @State private var upcoming: [Track] = []
    @State private var loading = true
    @State private var problem: String?
    @State private var tries = 0

    var body: some View {
        NavigationStack {
            List {
                if let now = model.nowTrack {
                    Section { TrackRow(track: now, swipes: false).listRowBackground(theme.background) } header: { Text("Now playing") }
                }
                Section {
                    if loading {
                        LoadingNotice { tries += 1 }.listRowBackground(theme.background)
                    } else if let problem {
                        Notice(text: problem) { tries += 1 }.listRowBackground(theme.background)
                    } else if upcoming.isEmpty {
                        Text("Nothing is queued there.").foregroundStyle(theme.dim).listRowBackground(theme.background)
                    } else {
                        ForEach(Array(upcoming.enumerated()), id: \.offset) { pair in
                            TrackRow(track: pair.element, swipes: false).listRowBackground(theme.background)
                        }
                    }
                } header: { Text("Next on \(model.elsewhere?.device ?? "your other device")") }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(theme.background)
            .navigationTitle("Queue")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { BarButton("Close") { dismiss() } } }
            .accessibilityIdentifier("remoteQueue")
        }
        .task(id: "\(model.uri) \(tries)") {
            if upcoming.isEmpty { loading = true }
            problem = nil
            do { upcoming = try await api.upcomingQueue() } catch {
                if Task.isCancelled { return }
                if upcoming.isEmpty { problem = error.localizedDescription }
            }
            loading = false
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .tint(theme.text)
    }
}
