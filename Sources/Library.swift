import Foundation

/// What Home and Library show: your playlists and what you played lately.
@MainActor
final class Library: ObservableObject {
    @Published var playlists: [MusicItem] = []
    @Published var recent: [Track] = []
    @Published var loading = false
    @Published var error: String?
    @Published var userName = ""

    private var loadedFor: Date?

    func load(api: SpotifyAPI, force: Bool = false) async {
        guard api.auth.connected else {
            playlists = []
            recent = []
            return
        }
        if !force, let at = loadedFor, Date().timeIntervalSince(at) < 120 { return }
        loading = true
        defer { loading = false }
        do {
            async let lists = api.myPlaylists()
            async let played = api.recentlyPlayed()
            playlists = try await lists
            recent = (try? await played) ?? []
            if userName.isEmpty { userName = (try? await api.me()) ?? "" }
            error = nil
            loadedFor = Date()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
