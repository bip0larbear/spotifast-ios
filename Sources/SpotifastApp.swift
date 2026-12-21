import SwiftUI

@main
struct SpotifastApp: App {
    @StateObject private var model = AppModel()
    @StateObject private var auth: SpotifyAuth
    @StateObject private var api: SpotifyAPI
    @StateObject private var library = Library()
    @AppStorage("theme") private var themeId = Theme.spotify.id

    init() {
        let auth = SpotifyAuth()
        _auth = StateObject(wrappedValue: auth)
        _api = StateObject(wrappedValue: SpotifyAPI(auth: auth))
    }

    var body: some Scene {
        WindowGroup {
            let theme = Theme.named(themeId)
            RootView()
                .environmentObject(model)
                .environmentObject(auth)
                .environmentObject(api)
                .environmentObject(library)
                .environment(\.theme, theme)
                .tint(theme.text)
                .preferredColorScheme(theme.scheme)
        }
    }
}
