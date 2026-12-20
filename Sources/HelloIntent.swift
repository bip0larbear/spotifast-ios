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
        AppShortcut(intent: PlayPauseIntent(), phrases: ["Play or pause \(.applicationName)", "Pause \(.applicationName)", "Resume \(.applicationName)"], shortTitle: "Play or pause", systemImageName: "playpause.fill")
        AppShortcut(intent: NextSongIntent(), phrases: ["Next song on \(.applicationName)", "Skip in \(.applicationName)"], shortTitle: "Next song", systemImageName: "forward.fill")
        AppShortcut(intent: PreviousSongIntent(), phrases: ["Previous song on \(.applicationName)", "Go back in \(.applicationName)"], shortTitle: "Previous song", systemImageName: "backward.fill")
        AppShortcut(intent: SetSpeedIntent(), phrases: ["Set \(.applicationName) speed", "Change \(.applicationName) speed"], shortTitle: "Set speed", systemImageName: "speedometer")
        AppShortcut(intent: SetReverbIntent(), phrases: ["Turn \(.applicationName) reverb \(\.$state)", "\(.applicationName) reverb \(\.$state)"], shortTitle: "Reverb", systemImageName: "waveform.path")
        AppShortcut(intent: SetPresetIntent(), phrases: ["Set \(.applicationName) to \(\.$preset)", "Put \(.applicationName) on \(\.$preset)"], shortTitle: "Speed preset", systemImageName: "dial.medium")
        AppShortcut(intent: PlaySongNextIntent(), phrases: ["Put \(\.$song) next on \(.applicationName)", "Play \(\.$song) next on \(.applicationName)"], shortTitle: "Play next", systemImageName: "text.line.first.and.arrowtriangle.forward")
        AppShortcut(intent: QueueSongIntent(), phrases: ["Queue \(\.$song) on \(.applicationName)", "Add \(\.$song) to the queue on \(.applicationName)"], shortTitle: "Add to queue", systemImageName: "text.badge.plus")
        AppShortcut(intent: PlaySongNowIntent(), phrases: ["Play \(\.$song) on \(.applicationName)"], shortTitle: "Play song", systemImageName: "play.fill")
    }
}
