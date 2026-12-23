import SwiftUI

/// Playlists, albums and artists kept at the top of Library, whatever the
/// sort. Only their ids, on this phone.
@MainActor
final class Pins: ObservableObject {
    static let shared = Pins()
    static let key = "libraryPins"
    private let defaults: UserDefaults
    @Published private(set) var ids: [String]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        ids = defaults.stringArray(forKey: Self.key) ?? []
    }

    func has(_ item: MusicItem) -> Bool { ids.contains(item.id) }

    /// The one pinned last comes first.
    func toggle(_ item: MusicItem) {
        if has(item) { ids.removeAll { $0 == item.id } } else { ids.insert(item.id, at: 0) }
        defaults.set(ids, forKey: Self.key)
    }

    func first(_ items: [MusicItem]) -> [MusicItem] {
        guard !ids.isEmpty else { return items }
        let place = Dictionary(ids.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        let pinned = items.filter { place[$0.id] != nil }.sorted { place[$0.id]! < place[$1.id]! }
        return pinned + items.filter { place[$0.id] == nil }
    }
}

/// "Pin in Library", for what is in your library (Liked Songs is always first).
struct PinButton: View {
    @ObservedObject private var pins = Pins.shared
    let item: MusicItem

    private var inLibrary: Bool {
        guard item.kind != .liked, let library = Library.current else { return false }
        return pins.has(item) || (library.playlists + library.albums + library.artists).contains { $0.id == item.id }
    }

    var body: some View {
        if inLibrary {
            let on = pins.has(item)
            Button { Haptics.tick(); afterMenu { withAnimation(.easeInOut(duration: 0.25)) { pins.toggle(item) } } } label: {
                Label(on ? "Unpin from Library" : "Pin in Library", systemImage: on ? "pin.slash" : "pin")
            }
            .accessibilityIdentifier("pinItem")
        }
    }
}
