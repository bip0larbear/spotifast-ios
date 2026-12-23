import AVFoundation
import MediaPlayer
import UIKit
import WatchConnectivity

/// The day log's extra detail, off unless turned on in Settings: what the
/// phone was connected to and what iOS did around the music. Kinds of device
/// only, never their names; nothing about places, people or other apps.
@MainActor final class DeviceNotes: NSObject, WCSessionDelegate {
    static let shared = DeviceNotes()
    static let key = "detailedLog"
    nonisolated static var on: Bool { UserDefaults.standard.bool(forKey: key) }

    nonisolated static func note(_ kind: String, _ text: String = "") { if on { DayLog.note(kind, text) } }

    private var started = false
    private var route = ""
    private var lastBeat: Date?

    /// At launch, and when turned on.
    func start() {
        guard Self.on, !Demo.on else { return }
        noteRoute("now")
        if WCSession.isSupported() {
            WCSession.default.delegate = self
            if WCSession.default.activationState == .activated { noteWatch(WCSession.default.isPaired) } else { WCSession.default.activate() }
        } else {
            Self.note("Watch", "this device can't have one")
        }
        guard !started else { return }
        started = true
        let center = NotificationCenter.default
        center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            MainActor.assumeIsolated { self?.noteRoute(Self.reason(raw.flatMap(AVAudioSession.RouteChangeReason.init))) }
        }
        center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { note in
            Self.note("Interruption", Self.interruption(note.userInfo))
        }
        let told: [(Notification.Name, String)] = [
            (AVAudioSession.mediaServicesWereLostNotification, "iOS's sound system stopped"),
            (AVAudioSession.mediaServicesWereResetNotification, "iOS's sound system restarted"),
            (UIApplication.protectedDataWillBecomeUnavailableNotification, "Phone locked"),
            (UIApplication.protectedDataDidBecomeAvailableNotification, "Phone unlocked"),
            (UIApplication.willResignActiveNotification, "Leaving the screen"),
        ]
        for (name, word) in told {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                // iOS tells some of these once for each of the app's scenes.
                MainActor.assumeIsolated { self?.noteOnce(word) }
            }
        }
        let remote = MPRemoteCommandCenter.shared()
        let buttons: [(MPRemoteCommand, String)] = [
            (remote.playCommand, "play"), (remote.pauseCommand, "pause"), (remote.togglePlayPauseCommand, "play/pause"),
            (remote.nextTrackCommand, "next"), (remote.previousTrackCommand, "previous"), (remote.changePlaybackPositionCommand, "move in the song"),
        ]
        for (command, name) in buttons {
            command.addTarget { _ in Self.note("Button outside the app", name); return .success }
        }
    }

    private var said: [String: Date] = [:]
    private func noteOnce(_ word: String, now: Date = Date()) {
        defer { said[word] = now }
        if let at = said[word], now.timeIntervalSince(at) < 1 { return }
        Self.note(word)
    }

    /// Called several times a second while the app runs: a hole means iOS
    /// had put it to sleep.
    func beat(playing: Bool, now: Date = Date()) {
        if let last = lastBeat, let slept = Self.sleep(from: last, to: now) {
            Self.note("App slept", "\(slept) s\(playing ? ", with music meant to play" : "")")
        }
        lastBeat = now
    }

    nonisolated static func sleep(from last: Date, to now: Date) -> Int? {
        let gap = now.timeIntervalSince(last)
        return gap > 10 ? Int(gap) : nil
    }

    private func noteRoute(_ why: String) {
        let session = AVAudioSession.sharedInstance()
        let kinds = session.currentRoute.outputs.map { Self.kind($0.portType) }.joined(separator: " + ")
        let now = kinds.isEmpty ? "nothing" : kinds
        if route.contains("CarPlay") != now.contains("CarPlay") {
            Self.note(now.contains("CarPlay") ? "CarPlay connected" : "CarPlay disconnected")
        }
        Self.note("Sound goes to", String(format: "%@ (%@), delay %.0f ms, %.0f Hz", now, why, session.outputLatency * 1000, session.sampleRate))
        route = now
    }

    nonisolated static func kind(_ port: AVAudioSession.Port) -> String {
        switch port {
        case .builtInSpeaker, .builtInReceiver: "the phone's speaker"
        case .carAudio: "CarPlay"
        case .airPlay: "AirPlay"
        case .bluetoothA2DP: "Bluetooth"
        case .bluetoothHFP: "Bluetooth in call mode"
        case .bluetoothLE: "Bluetooth LE"
        case .headphones, .lineOut: "wired headphones"
        case .usbAudio: "USB"
        case .HDMI: "HDMI"
        default: "something else"
        }
    }

    nonisolated static func reason(_ reason: AVAudioSession.RouteChangeReason?) -> String {
        switch reason {
        case .newDeviceAvailable: "connected"
        case .oldDeviceUnavailable: "disconnected"
        case .categoryChange: "sound settings changed"
        case .override: "picked by hand"
        case .wakeFromSleep: "woke up"
        case .noSuitableRouteForCategory: "nowhere to play"
        case .routeConfigurationChange: "same device, new settings"
        default: "changed"
        }
    }

    nonisolated static func interruption(_ info: [AnyHashable: Any]?) -> String {
        guard let raw = info?[AVAudioSessionInterruptionTypeKey] as? UInt, let type = AVAudioSession.InterruptionType(rawValue: raw) else { return "?" }
        if type == .began { return "began" }
        let options = (info?[AVAudioSessionInterruptionOptionKey] as? UInt).map(AVAudioSession.InterruptionOptions.init(rawValue:)) ?? []
        return options.contains(.shouldResume) ? "over, music may go on" : "over, iOS says stay paused"
    }

    // MARK: Apple Watch

    private func noteWatch(_ paired: Bool) { Self.note("Watch", paired ? "paired" : "none paired") }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        let paired = session.isPaired
        Task { @MainActor in self.noteWatch(paired) }
    }
    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        let paired = session.isPaired
        Task { @MainActor in self.noteWatch(paired) }
    }
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }
}
