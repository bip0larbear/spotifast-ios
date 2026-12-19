import AppIntents
import Foundation

/// Remembers each Siri run, so the app can show it happened.
enum HelloLog {
    static let countKey = "helloCount"
    static let lastKey = "helloLast"

    static func record() {
        let defaults = UserDefaults.standard
        defaults.set(defaults.integer(forKey: countKey) + 1, forKey: countKey)
        defaults.set(Date().timeIntervalSince1970, forKey: lastKey)
    }
}

/// A command that runs in the background and only speaks a reply. It never
/// opens the app, so Siri should allow it while driving and in CarPlay.
struct HelloIntent: AppIntent {
    static let title: LocalizedStringResource = "Say hello"
    static let description = IntentDescription("Checks that Siri can reach Spotifast hands-free.")
    static let openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        HelloLog.record()
        return .result(dialog: "Spotifast hears you. Siri works here.")
    }
}

/// Ready as soon as the app is installed; nothing to set up in Shortcuts.
struct SpotifastShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: HelloIntent(),
            phrases: [
                "\(.applicationName) hello",
                "Hello \(.applicationName)",
                "Test \(.applicationName)",
                "Say hello to \(.applicationName)",
            ],
            shortTitle: "Hello",
            systemImageName: "waveform"
        )
    }
}
