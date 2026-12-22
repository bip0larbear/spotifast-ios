import SwiftUI

/// Which songs are in Liked Songs, for the saved tick on every song row.
/// Rows ask for themselves as they appear; the asks are gathered for a
/// moment and checked 40 at a time, so a long list costs a few requests,
/// not one per song. Saving or unsaving anywhere updates it at once.
@MainActor
final class LikedCache: ObservableObject {
    static let shared = LikedCache()
    @Published private(set) var liked: [String: Bool] = [:]
    private var waiting: Set<String> = []
    private var asking: Set<String> = []
    private var flush: Task<Void, Never>?

    init() {
        // Save in, the swipe, Undo: whatever changed a song, look again.
        NotificationCenter.default.addObserver(forName: .savedPlacesChanged, object: nil, queue: .main) { note in
            guard let uri = note.object as? String else { return }
            Task { @MainActor in LikedCache.shared.refresh(uri) }
        }
    }

    /// Whether the song is saved; nil until known (and starts finding out).
    func isLiked(_ uri: String) -> Bool? {
        if let known = liked[uri] { return known }
        want(uri)
        return nil
    }

    func want(_ uri: String) {
        guard uri.hasPrefix("spotify:track:"), liked[uri] == nil, !asking.contains(uri) else { return }
        waiting.insert(uri)
        guard flush == nil else { return }
        flush = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            await self?.check()
        }
    }

    func set(_ uri: String, _ value: Bool) { liked[uri] = value }

    /// Forgets one song so the next look asks again (after Save in changes it).
    func refresh(_ uri: String) {
        // Keeps showing what it knew while it asks again (no flicker).
        guard uri.hasPrefix("spotify:track:"), !asking.contains(uri) else { return }
        waiting.insert(uri)
        guard flush == nil else { return }
        flush = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            await self?.check()
        }
    }

    /// Forgets everything, e.g. after signing in as someone else.
    func reset() { liked = [:]; waiting = []; asking = [] }

    private func check() async {
        flush = nil
        guard let api = SpotifyAPI.current, api.auth.connected else { waiting = []; return }
        let batch = Array(waiting)
        waiting = []
        asking.formUnion(batch)
        for start in stride(from: 0, to: batch.count, by: 40) {
            let chunk = Array(batch[start..<min(start + 40, batch.count)])
            if let found = try? await api.likedMany(chunk) {
                for (uri, value) in found { liked[uri] = value }
            }
            asking.subtract(chunk)
        }
    }

    /// Batches of 40 and no more, and nothing asked twice: what the tests check.
    nonisolated static func chunks(_ uris: [String], size: Int = 40) -> [[String]] {
        let unique = Array(NSOrderedSet(array: uris)) as? [String] ?? uris
        return stride(from: 0, to: unique.count, by: size).map { Array(unique[$0..<min($0 + size, unique.count)]) }
    }
}

/// The saved tick (or heart, per theme) on a song row: shown only when the
/// song is saved, as Spotify; tapping it opens Save in.
struct SavedMark: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var cache = LikedCache.shared
    let track: Track
    /// On the Liked Songs page every song is saved: shown at once, no check,
    /// until it's unliked.
    var inLiked = false

    private var saved: Bool {
        if inLiked { return cache.liked[track.uri] ?? true }
        return cache.isLiked(track.uri) == true
    }

    var body: some View {
        if saved {
            Button { Haptics.tick(); model.addTarget = track } label: {
                Image(systemName: theme.menus == .sheet ? "checkmark.circle.fill" : "heart.fill")
                    .font(.body)
                    .foregroundStyle(theme.switchOn)
                    .frame(width: 32, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(CleanTapStyle(pressedOpacity: 1))
            .accessibilityLabel("Saved. Change where it's saved")
            .accessibilityIdentifier("savedMark")
        }
    }
}
