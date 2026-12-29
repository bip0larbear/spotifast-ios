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
    @AppStorage(Crossfade.key) private var crossfade = 0
    /// The length picked last, so off and on again brings it back.
    @AppStorage("crossfadeLast") private var lastFade = 4
    /// Set when it is part of Now Playing (`QueueInside`), which has the
    /// buttons and the background itself.
    var close: (() -> Void)? = nil
    private var inside: Bool { close != nil }

    var body: some View {
        if model.mirroring { RemoteQueue(close: close) } else { localQueue }
    }

    private var localQueue: some View { Boxed { localQueueParts } }
    @ViewBuilder private var localQueueParts: some View {
        Group {
            if inside { insideQueue } else { page }
        }
        .alert("Save as playlist", isPresented: $naming) {
            TextField("Name", text: $newName)
            Button("Cancel", role: .cancel) {}
            Button("Save") { Task { await saveQueue() } }
        } message: {
            Text("This song and what plays next\(upNext.count == Self.most ? ", the first \(Self.most) songs" : ""), in a private playlist of yours.")
        }
        .asks("Remove every song after this one?", isPresented: $confirmClear) {
            Button("Clear \(max(0, model.queue.count - model.index - 1)) songs", role: .destructive) {
                Haptics.thump()
                model.clearUpcoming()
            }
        }
        .tint(theme.text)
    }

    /// The song, its modes and the list, on Now Playing's own background.
    private var insideQueue: some View {
        VStack(spacing: 8) {
            if model.queue.indices.contains(model.index) {
                TrackRow(track: model.queue[model.index], swipes: false).padding(.horizontal, 20)
                modes.padding(.horizontal, 20)
            }
            HStack(spacing: 4) {
                Text(model.userQueued > 0 ? "Next up" : nextFrom).font(.headline).lineLimit(1)
                Spacer(minLength: 8)
                BarButton(editing ? "Done" : "Edit") { withAnimation { editing.toggle() } }
                Menu {
                    Button("Save as playlist", systemImage: "plus.square.on.square") { askName() }.disabled(!canSave)
                    Button("Clear upcoming", systemImage: "trash", role: .destructive) { confirmClear = true }.disabled(!hasMore)
                } label: { Image(systemName: "ellipsis").font(.title3.weight(.semibold)).hitTarget() }
                    .accessibilityLabel("Queue options").accessibilityIdentifier("queueOptions")
            }
            .padding(.leading, 20).padding(.trailing, 12)
            songs
                // The last rows fade away over the buttons.
                .mask { LinearGradient(stops: [.init(color: .black, location: 0.86), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom) }
        }
    }

    private var nextFrom: String { model.playingFrom.isEmpty ? "Next up" : "Next from \(model.playingFrom)" }
    private var hasMore: Bool { model.index + 1 < model.queue.count }
    private var canSave: Bool { !model.queue.isEmpty && (api.auth.connected || Demo.on) }
    private func askName() { newName = model.playingFrom.isEmpty ? "Queue" : model.playingFrom; naming = true }

    private var songs: some View {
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
                    if !inside, model.queue.indices.contains(model.index) {
                        Section {
                            row(model.queue[model.index], at: model.index, movable: false)
                            // While songs are moved, the room is theirs.
                            if !editing { modes }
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
                        .listSectionSeparator(inside ? .hidden : .automatic)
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
                    } header: { if !inside || model.userQueued > 0 { header(nextFrom) } }
                }
            }
            .listStyle(.plain)
            .environment(\.editMode, .constant(editing ? .active : .inactive))
            .scrollContentBackground(.hidden)
    }

    private var page: some View {
        VStack(spacing: 0) {
            NavigationStack {
            songs
            .background(theme.background)
            .navigationTitle("Queue")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { BarButton(editing ? "Done" : "Edit") { withAnimation { editing.toggle() } } }
                ToolbarItem(placement: .bottomBar) {
                    BarButton("Save as playlist") { askName() }
                        .disabled(!canSave)
                        .accessibilityIdentifier("saveQueue")
                }
                ToolbarItem(placement: .bottomBar) { Spacer() }
                ToolbarItem(placement: .bottomBar) { BarButton("Clear upcoming", role: .destructive) { confirmClear = true }.disabled(!hasMore) }
                ToolbarItem(placement: .topBarTrailing) { if !editing { BarButton("Close") { dismiss() } } }
            }
            }
            if !model.queue.isEmpty, !editing { QueuePlayer().transition(.move(edge: .bottom).combined(with: .opacity)) }
        }
        .background(theme.background.ignoresSafeArea())
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    /// Shuffle and repeat change what comes next, so they are here too.
    private var modes: some View {
        HStack(spacing: 10) {
            mode("Shuffle", "shuffle", on: model.shuffle, value: model.shuffle ? "On" : "Off", id: "queueShuffle") { model.toggleShuffle() }
            mode(model.repeatMode == 2 ? "Repeat song" : "Repeat", model.repeatMode == 2 ? "repeat.1" : "repeat", on: model.repeatMode != 0,
                 value: ["Off", "All", "One"][model.repeatMode], id: "queueRepeat") { model.cycleRepeat() }
            if inside {
                mode("Crossfade", "arrow.triangle.merge", on: crossfade != 0, value: Crossfade.name(crossfade), id: "queueCrossfade") {
                    if crossfade != 0 { lastFade = crossfade; crossfade = 0 } else { crossfade = max(2, lastFade) }
                }
            }
        }
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private func mode(_ title: String, _ symbol: String, on: Bool, value: String, id: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol).font((inside ? Font.caption : .subheadline).weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                .labelStyle(QueueModeLabel(stacked: inside))
                .foregroundStyle(on ? theme.switchOn : theme.text)
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(inside ? theme.text.opacity(on ? 0.24 : 0.12) : theme.tile, in: RoundedRectangle(cornerRadius: inside ? 14 : theme.tileRadius, style: .continuous))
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
            // Inside the player rows can't pass behind it: it blurs them instead.
            .background { if inside { Rectangle().fill(.ultraThinMaterial) } else { theme.background } }
            .listRowInsets(EdgeInsets())
    }

    private func row(_ track: Track, at offset: Int, movable: Bool = true) -> some View {
        HStack(spacing: 4) {
            Button { model.jump(to: offset) } label: { TrackRow(track: track, swipes: false) }
                .buttonStyle(CleanTapStyle(pressedOpacity: 1))
            if movable { DragHandle(color: theme.dim) }
        }
        .listRowBackground(inside ? Color.clear : theme.background)
    }
}

/// Shuffle, Repeat and Crossfade: the icon beside its word, or above it where
/// three have to fit.
struct QueueModeLabel: LabelStyle {
    let stacked: Bool
    func makeBody(configuration: Configuration) -> some View {
        if stacked { VStack(spacing: 2) { configuration.icon.font(.body.weight(.semibold)); configuration.title }.padding(.vertical, 5) }
        else { HStack(spacing: 6) { configuration.icon; configuration.title } }
    }
}


/// The queue of the device the phone is working as a remote: what Spotify
/// says plays next there. Spotify lets an app add to it but not move or
/// remove songs, so this list is to look at.
struct RemoteQueue: View {
    /// Set inside Now Playing, as for `QueueView`.
    var close: (() -> Void)? = nil
    private var ground: Color { close == nil ? theme.background : .clear }
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var api: SpotifyAPI
    @State private var upcoming: [Track] = []
    @State private var loading = true
    @State private var problem: String?
    @State private var tries = 0

    var body: some View {
        Group {
            if close == nil {
                VStack(spacing: 0) {
                    NavigationStack {
                        songs
                            .navigationTitle("Queue")
                            .navigationBarTitleDisplayMode(.inline)
                            .toolbar { ToolbarItem(placement: .topBarTrailing) { BarButton("Close") { dismiss() } } }
                    }
                    QueuePlayer()
                }
                .background(theme.background.ignoresSafeArea())
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
            } else { songs }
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
        .tint(theme.text)
    }

    private var songs: some View {
            List {
                if let now = model.nowTrack {
                    Section { TrackRow(track: now, swipes: false).listRowBackground(ground) } header: { Text("Now playing") }
                }
                Section {
                    if loading {
                        LoadingNotice { tries += 1 }.listRowBackground(ground)
                    } else if let problem {
                        Notice(text: problem) { tries += 1 }.listRowBackground(ground)
                    } else if upcoming.isEmpty {
                        Text("Nothing is queued there.").foregroundStyle(theme.dim).listRowBackground(ground)
                    } else {
                        ForEach(Array(upcoming.enumerated()), id: \.offset) { pair in
                            TrackRow(track: pair.element, swipes: false).listRowBackground(ground)
                        }
                    }
                } header: { Text("Next on \(model.elsewhere?.device ?? "your other device")") }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(ground)
            .accessibilityIdentifier("remoteQueue")
    }
}
