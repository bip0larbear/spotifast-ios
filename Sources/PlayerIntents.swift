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
            // What it was before the press: it said the opposite.
            let wasPlaying = model.playing
            model.togglePauseFromOutside()
            return wasPlaying ? "Pausing." : "Playing."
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

enum OnOff: String, AppEnum {
    case on, off
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "On or off"
    static let caseDisplayRepresentations: [OnOff: DisplayRepresentation] = [.on: "on", .off: "off"]
}

struct SetReverbIntent: AppIntent {
    static let title: LocalizedStringResource = "Turn reverb on or off"
    static let description = IntentDescription("Turns the reverb effect on or off.")
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Reverb")
    var state: OnOff

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        withPlayer { [state] model in
            model.setReverb(state == .on)
            return state == .on ? "Reverb on." : "Reverb off."
        }
    }
}

enum BuiltInPreset: String, AppEnum {
    case slowedReverb, normal, nightcore
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Speed preset"
    static let caseDisplayRepresentations: [BuiltInPreset: DisplayRepresentation] = [
        .slowedReverb: "slowed and reverb", .normal: "normal", .nightcore: "nightcore",
    ]
    var name: String {
        switch self {
        case .slowedReverb: "Slowed + reverb"
        case .normal: "Normal"
        case .nightcore: "Nightcore"
        }
    }
}

struct SetPresetIntent: AppIntent {
    static let title: LocalizedStringResource = "Use a speed preset"
    static let description = IntentDescription("Applies Slowed + reverb, Normal or Nightcore.")
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Preset")
    var preset: BuiltInPreset

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        withPlayer { [preset] model in
            // Your own preset of that name, or else the speed it stands for.
            if let found = model.preset(named: preset.name) {
                model.apply(found)
                return "\(found.name)."
            }
            let fallback = SpeedPreset.builtIn.first { $0.name == preset.name }!
            model.apply(fallback)
            return "\(fallback.name)."
        }
    }
}

/// For presets you saved yourself: type its name in the Shortcuts app.
struct SetPresetByNameIntent: AppIntent {
    static let title: LocalizedStringResource = "Use a saved speed preset"
    static let description = IntentDescription("Applies a speed preset by its name.")
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Preset name")
    var name: String

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        withPlayer { [name] model in
            guard let found = model.preset(named: name) else { return "I couldn't find a preset called \(name)." }
            model.apply(found)
            return "\(found.name)."
        }
    }
}

/// Adds the song that's playing to Liked Songs, without unlocking the phone.
struct LikeSongIntent: AppIntent {
    static let title: LocalizedStringResource = "Like this song"
    static let description = IntentDescription("Adds the song that's playing to your Liked Songs.")
    static let openAppWhenRun: Bool = false

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let model = AppModel.current, !model.uri.isEmpty else {
            return .result(dialog: "Nothing is playing.")
        }
        guard let api = SpotifyAPI.current, api.auth.connected else {
            return .result(dialog: "Connect your library in Settings first.")
        }
        do {
            try await api.setLiked(model.uri, true)
            return .result(dialog: IntentDialog(stringLiteral: "Liked \(model.title)."))
        } catch {
            return .result(dialog: IntentDialog(stringLiteral: error.localizedDescription))
        }
    }
}
