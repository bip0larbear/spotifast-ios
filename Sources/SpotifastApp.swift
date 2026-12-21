import SwiftUI

@main
struct SpotifastApp: App {
    @StateObject private var model = AppModel()
    @StateObject private var auth: SpotifyAuth
    @StateObject private var api: SpotifyAPI
    @StateObject private var library = Library()
    @AppStorage("theme") private var themeId = Theme.midnight.id
    /// So a change to the owner's own theme in use shows at once.
    @StateObject private var customThemes = CustomThemes.shared

    init() {
        // UIKit controls ignore a swipe that starts on them, like the app's buttons.
        SwipeGuard.shared.start()
        let auth = SpotifyAuth()
        _auth = StateObject(wrappedValue: auth)
        _api = StateObject(wrappedValue: SpotifyAPI(auth: auth))
    }

    var body: some Scene {
        WindowGroup {
            let theme = Theme.named(themeId)
            // A theme saved under its old name moves to the new one.
            let _ = Theme.renamed[themeId].map { new in DispatchQueue.main.async { themeId = new } }
            RootView()
                // Buttons act only on a clean tap, never from a swipe that starts on them.
                .buttonStyle(CleanTapStyle(pressedOpacity: 0.6))
                .toggleStyle(CleanSwitchStyle())
                .environmentObject(model)
                .environmentObject(auth)
                .environmentObject(api)
                .environmentObject(library)
                .environment(\.theme, theme)
                .tint(theme.text)
                .preferredColorScheme(theme.scheme)
                .fontDesign(theme.fontDesign)
        }
    }
}
