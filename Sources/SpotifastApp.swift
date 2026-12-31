import SwiftUI

@main
struct SpotifastApp: App {
    @UIApplicationDelegateAdaptor private var turning: Turning
    @StateObject private var model = AppModel()
    @StateObject private var auth: SpotifyAuth
    @StateObject private var api: SpotifyAPI
    @StateObject private var library = Library()
    @AppStorage("theme") private var themeId = Theme.midnight.id
    /// Light, dark or Auto for themes with both looks.
    @AppStorage("appearance") private var appearance = Theme.Appearance.auto.rawValue
    /// Bumped when the app comes back, so Auto catches a change to the phone's dark mode.
    @State private var systemCheck = 0
    @Environment(\.scenePhase) private var scenePhase
    /// So a change to the owner's own theme in use shows at once.
    @StateObject private var customThemes = CustomThemes.shared

    @StateObject private var setup = Setup.shared

    init() {
        // Before anything reads a setting or a file.
        if !Demo.on { FreshStart.app.run() }
        Demo.startFresh()
        // Buttons act on a clean tap only; the watcher never blocks a scroll.
        TouchWatch.shared.start()
        SteadyMenus.start()
        if !Demo.on { CrashNotes.shared.start(); LastRun.start(); DayLog.start(); DeviceNotes.shared.start(); LyricsActivity.shared.start(); PlayerLine.noteSettings(); LockCanvas.noteSettings() }
        let auth = SpotifyAuth()
        _auth = StateObject(wrappedValue: auth)
        _api = StateObject(wrappedValue: SpotifyAPI(auth: auth))
    }

    var body: some Scene {
        WindowGroup {
            let _ = systemCheck
            let theme = Theme.current(themeId, appearance: Theme.Appearance(rawValue: appearance) ?? .auto)
            // A theme saved under its old name moves to the new one.
            let _ = Theme.renamed[themeId].map { new in DispatchQueue.main.async { themeId = new } }
            CoverThemed { if setup.showing { if Probe.has("noclean") { SetupView() } else { SetupView().cleanTaps() } } else { RootView() } }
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
                .lettered(theme)
                .onChange(of: theme.barType, initial: true) { _, type in BarTitles.use(type) }
                .onChange(of: scenePhase) { _, phase in if phase == .active { systemCheck += 1 } }
        }
    }
}
