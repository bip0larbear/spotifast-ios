import AppIntents

/// Reports what a player command did, or why it could not.
@MainActor
private func withPlayer(_ work: (AppModel) -> String) -> some IntentResult & ProvidesDialog {
    guard let model = AppModel.current else {
        return .result(dialog: "Open Spotifast once first, then ask again.")
    }
    return .result(dialog: IntentDialog(stringLiteral: work(model)))
}

struct PlayPauseIntent: AppIntent {
    static let title: LocalizedStringResource = "Play or pause"
    static let description = IntentDescription("Plays or pauses what Spotifast is playing.")
    static let openAppWhenRun: Bool = false

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        withPlayer { model in
            model.togglePause()
            return model.playing ? "Pausing." : "Playing."
        }
    }
}

struct NextSongIntent: AppIntent {
    static let title: LocalizedStringResource = "Next song"
    static let description = IntentDescription("Skips to the next song.")
    static let openAppWhenRun: Bool = false

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        withPlayer { model in
            guard model.canNext else { return "There's no next song." }
            model.next()
            return "Next song."
        }
    }
}

struct PreviousSongIntent: AppIntent {
    static let title: LocalizedStringResource = "Previous song"
    static let description = IntentDescription("Goes back to the previous song.")
    static let openAppWhenRun: Bool = false

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        withPlayer { model in
            model.previous()
            return "Previous song."
        }
    }
}

struct SetSpeedIntent: AppIntent {
    static let title: LocalizedStringResource = "Set playback speed"
    static let description = IntentDescription("Sets the playback speed, from 0.25 to 2.")
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Speed", description: "For example 0.85 or 1.25")
    var speed: Double

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        withPlayer { [speed] model in
            let clamped = min(2, max(0.25, speed))
            model.setSpeed(clamped)
            return "Speed \(String(format: "%.2f", clamped))."
        }
    }
}
