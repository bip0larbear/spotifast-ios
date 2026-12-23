import SwiftUI

/// A playlist being put in another order: what it looks like now, and the
/// moves that make it so, as Spotify wants them (take the song at `from`,
/// put it before the song at `to`; the same way a SwiftUI list says it).
struct ListOrder {
    struct Slot: Identifiable { let id: Int; let track: Track }
    struct Move: Equatable { let from: Int; let to: Int }

    private(set) var slots: [Slot]
    private(set) var moves: [Move] = []

    init(_ tracks: [Track]) { slots = tracks.enumerated().map { Slot(id: $0.offset, track: $0.element) } }

    var tracks: [Track] { slots.map(\.track) }

    /// Where a song ends up, counted without itself.
    private static func landing(_ move: Move) -> Int { move.to > move.from ? move.to - 1 : move.to }

    mutating func move(from: Int, to: Int) {
        guard slots.indices.contains(from), (0...slots.count).contains(to) else { return }
        let move = Move(from: from, to: to)
        let end = Self.landing(move)
        guard end != from else { return }
        let slot = slots.remove(at: from)
        slots.insert(slot, at: end)
        // The song just moved, moved again: one step, not two.
        if let last = moves.last, Self.landing(last) == from {
            moves.removeLast()
            if end != last.from { moves.append(Move(from: last.from, to: end > last.from ? end + 1 : end)) }
        } else {
            moves.append(move)
        }
    }

    /// Spotify made the first of the moves.
    mutating func firstDone() { if !moves.isEmpty { moves.removeFirst() } }
}

/// Puts the songs of a playlist of yours in another order, on Spotify too.
/// Nothing changes there until Save.
struct PlaylistOrderSheet: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var api: SpotifyAPI
    let item: MusicItem
    var saved: () -> Void = {}
    @State private var order: ListOrder?
    /// The state of the playlist on Spotify that the places are counted in.
    @State private var version = ""
    @State private var problem: String?
    @State private var saving = false
    /// Some of the moves are on Spotify already.
    @State private var begun = false
    @State private var tries = 0

    private var changed: Bool { order?.moves.isEmpty == false }

    var body: some View {
        NavigationStack {
            Group {
                if let order {
                    List {
                        ForEach(order.slots) { slot in
                            HStack(spacing: 12) {
                                Cover(url: slot.track.cover, radius: 4).frame(width: 44, height: 44)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(slot.track.name).foregroundStyle(theme.text).lineLimit(1)
                                    Text(slot.track.artists).font(.footnote).foregroundStyle(theme.dim).lineLimit(1)
                                }
                            }
                            .accessibilityElement(children: .combine)
                            .listRowBackground(theme.background)
                        }
                        .onMove { from, to in
                            guard !saving, let from = from.first else { return }
                            self.order?.move(from: from, to: to)
                        }
                    }
                    .listStyle(.plain)
                    .environment(\.editMode, .constant(.active))
                } else if let problem {
                    Notice(text: problem) { tries += 1 }.frame(maxHeight: .infinity)
                } else {
                    LoadingNotice { tries += 1 }.frame(maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity)
            .scrollContentBackground(.hidden)
            .background(theme.background)
            .navigationTitle("Change order")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { BarButton("Cancel") { cancel() }.disabled(saving) }
                ToolbarItem(placement: .topBarTrailing) {
                    BarButton("Save", bold: true) { Task { await save() } }
                        .disabled(!changed || saving).opacity(changed && !saving ? 1 : 0.4)
                }
            }
        }
        .tint(theme.text)
        // A slip of the finger must not throw the new order away.
        .interactiveDismissDisabled(changed || saving)
        .task(id: tries) { await load() }
    }

    private func load() async {
        problem = nil
        do {
            let now = try await api.playlistNow(item)
            guard now.hidden == 0 else {
                problem = "Spotify keeps \(now.hidden) of these songs from apps, such as files from a computer. Without knowing where they are, the order can’t be changed safely here."
                return
            }
            version = now.version
            order = ListOrder(now.tracks)
        } catch {
            if !Task.isCancelled { problem = AppModel.plain(error) }
        }
    }

    private func save() async {
        saving = true
        defer { saving = false }
        do {
            while let move = order?.moves.first {
                version = try await api.moveInPlaylist(item.id, from: move.from, to: move.to, version: version)
                begun = true
                order?.firstDone()
            }
        } catch {
            // What is left stays here, for Save to try again.
            Haptics.warning()
            model.say(AppModel.plain(error), icon: "exclamationmark.circle")
            return
        }
        TrackLoads.shared.reorder(item, order?.tracks ?? [], version: version)
        Haptics.success()
        saved()
        dismiss()
    }

    private func cancel() {
        if begun { TrackLoads.shared.load(item, api: api, again: true) }
        dismiss()
    }
}
