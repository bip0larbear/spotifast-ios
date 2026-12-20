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
        return .result(dialog: "I hear you. Siri works here.")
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
        // Each command also starts with the name ("<name> next song"): Siri
        // sends "Play X on <app>" to its own music handling, and hears
        // "Spotifast" as Spotify, so the build's own name (repo variable APP_NAME) leads.
        AppShortcut(intent: PlayPauseIntent(), phrases: ["\(.applicationName) pause", "\(.applicationName) resume", "\(.applicationName) play or pause", "Pause \(.applicationName)", "Resume \(.applicationName)"], shortTitle: "Play or pause", systemImageName: "playpause.fill")
        AppShortcut(intent: NextSongIntent(), phrases: ["\(.applicationName) next song", "\(.applicationName) skip", "\(.applicationName) next", "Next song on \(.applicationName)", "Skip in \(.applicationName)"], shortTitle: "Next song", systemImageName: "forward.fill")
        AppShortcut(intent: PreviousSongIntent(), phrases: ["\(.applicationName) previous song", "\(.applicationName) go back", "\(.applicationName) previous", "Previous song on \(.applicationName)"], shortTitle: "Previous song", systemImageName: "backward.fill")
        AppShortcut(intent: SetSpeedIntent(), phrases: ["\(.applicationName) speed", "\(.applicationName) change speed", "Set \(.applicationName) speed"], shortTitle: "Set speed", systemImageName: "speedometer")
        AppShortcut(intent: SetReverbIntent(), phrases: ["\(.applicationName) reverb \(\.$state)", "Turn \(.applicationName) reverb \(\.$state)"], shortTitle: "Reverb", systemImageName: "waveform.path")
        AppShortcut(intent: SetPresetIntent(), phrases: ["\(.applicationName) \(\.$preset)", "\(.applicationName) set \(\.$preset)", "Set \(.applicationName) to \(\.$preset)"], shortTitle: "Speed preset", systemImageName: "dial.medium")
        AppShortcut(intent: PlaySongNextIntent(), phrases: ["\(.applicationName) play \(\.$song) next", "\(.applicationName) put \(\.$song) next", "Put \(\.$song) next on \(.applicationName)"], shortTitle: "Play next", systemImageName: "text.line.first.and.arrowtriangle.forward")
        AppShortcut(intent: QueueSongIntent(), phrases: ["\(.applicationName) queue \(\.$song)", "\(.applicationName) add \(\.$song) to the queue", "Queue \(\.$song) on \(.applicationName)"], shortTitle: "Add to queue", systemImageName: "text.badge.plus")
        AppShortcut(intent: PlaySongNowIntent(), phrases: ["\(.applicationName) play \(\.$song)", "Play \(\.$song) on \(.applicationName)"], shortTitle: "Play song", systemImageName: "play.fill")
    }
}
