import SwiftUI

/// Settings > Developer: the day log, timings and tests, for when something
/// goes wrong. Nothing here is needed to listen.
struct DeveloperView: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage("songLink") private var songLink = ""
    @AppStorage(CrashNotes.key) private var lastClose = ""
    private let closes = UserDefaults.standard.stringArray(forKey: LastRun.key) ?? []
    @AppStorage(DeviceNotes.key) private var detailedLog = false
    @AppStorage(AppModel.tellPlaysKey) private var tellPlays = false
    @State private var canvas = ""
    @ObservedObject private var waits = Waits.shared
    @State private var reach = ""
    @ObservedObject private var loads = TrackLoads.shared
    @State private var asked: FreshStart.Wish?
    private let away = FreshStart.app.isAway

    var body: some View {
        List {
            Section {
                Text("For testing the app. You don't need anything below to listen.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section {
                Toggle("Detailed log", isOn: $detailedLog)
                    .accessibilityIdentifier("detailedLog")
                    .onChange(of: detailedLog) { _, _ in DeviceNotes.shared.start() }
                ShareLink(item: DayReport(summary: reliability), preview: SharePreview("Spotifast log")) {
                    Label("Share the log", systemImage: "square.and.arrow.up")
                }
                .accessibilityIdentifier("shareLog")
            } header: { Text("Day log") } footer: {
                Text("What went slow or wrong over the last days, with times. It stays on this device until you share it, and holds no songs, searches or account. Detailed adds what the sound plays through (CarPlay, Bluetooth, the speaker), calls, locking, buttons pressed outside the app and whether a watch is paired, without any device's name.")
            }
            Section("Reliability") {
                ForEach(Waits.Kind.allCases, id: \.self) { kind in
                    if let line = waits.line(kind) { LabeledContent(kind.rawValue, value: line) }
                }
                LabeledContent("Last songs took to start", value: model.startTimes.isEmpty ? "None yet" :
                    model.startTimes.suffix(5).map { String(format: "%.1f s", $0) }.joined(separator: ", "))
                if !model.startSteps.isEmpty {
                    Text(model.startSteps.joined(separator: "\n")).font(.footnote.monospaced()).textSelection(.enabled)
                }
                LabeledContent("Last playlist's first page", value: loads.lastFirstPage.map { String(format: "%.1f s", $0) } ?? "None yet")
                ForEach(closes, id: \.self) { Text($0).font(.footnote).textSelection(.enabled) }
                if !lastClose.isEmpty {
                    LabeledContent("Last time it closed by itself", value: lastClose)
                    if FileManager.default.fileExists(atPath: CrashNotes.report.path) {
                        ShareLink("Share the crash report", item: CrashNotes.report)
                    }
                }
                LabeledContent("Music picked up after stalling", value: "\(model.rescues) times")
                LabeledContent("Gaps in the sound", value: model.gapLog.isEmpty ? "None" : "\(model.gapLog.count) recent")
                    .accessibilityIdentifier("gapCount")
                ForEach(model.gapLog, id: \.self) { line in
                    Text(line).font(.footnote).foregroundStyle(.secondary)
                }
            }
            Section {
                Toggle("Tell Spotify what you play", isOn: $tellPlays)
                    .accessibilityIdentifier("tellPlays")
                    .onChange(of: tellPlays) { _, on in model.tellPlays(on) }
                if tellPlays {
                    TimelineView(.periodic(from: .now, by: 3)) { _ in
                        LabeledContent("Since the app opened", value: model.playsTold)
                    }
                    .accessibilityIdentifier("playsTold")
                    TimelineView(.periodic(from: .now, by: 3)) { _ in
                        LabeledContent("In Recently played", value: model.playsListed ?? "After a full song")
                    }
                    .accessibilityIdentifier("playsListed")
                }
            } header: { Text("Experiment") } footer: {
                Text("Sends Spotify each song you hear here and for how long. In our tests Spotify accepts them but never lists them in Recently played, so don’t count on this for Wrapped or suggestions. Spotify has no official way for other apps to do this: it uses Spotify’s own private messages, and Spotify could limit or close your account for it.")
            }
            newUser
            Section("Play a song link") {
                TextField("Spotify song link", text: $songLink)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("Play") { model.play(link: songLink) }
                    .disabled(model.signedInAs == nil || songLink.isEmpty)
            }
            Section("Engine") {
                Text(coreInfo()).font(.footnote)
                Button("Test the connection to Spotify") {
                    reach = "Checking…"
                    Task { reach = await reachSpotify() }
                }
                if !reach.isEmpty { Text(Redact.text(reach)) }
                Button("Test Canvas for the song playing") {
                    canvas = "Checking…"
                    Task { canvas = await model.canvasCheck() }
                }
                .accessibilityIdentifier("canvasTest")
                if !canvas.isEmpty { Text(canvas).accessibilityIdentifier("canvasResult") }
            }
        }
        .navigationTitle("Developer")
        .navigationBarTitleDisplayMode(.inline)
        .privacyCover()
    }

    /// The app as someone new sees it, and back.
    private var newUser: some View {
        Section {
            if away {
                Button("Bring my things back") { asked = .back }.accessibilityIdentifier("freshBack")
            } else {
                Button("Start as a new user") { asked = .aside }.accessibilityIdentifier("freshStart")
                Button("Erase everything", role: .destructive) { asked = .erase }.accessibilityIdentifier("freshErase")
            }
        } header: { Text("New user") } footer: {
            Text(away ? "You’re trying the app as someone new. Your sign-in, themes, presets and history are kept on this \(ThisDevice.word)."
                 : "Shows the app as someone new sees it. Your sign-in, themes, presets and history are put aside; bring them back here any time.")
        }
        .alert(asked == .erase ? "Erase everything?" : "Spotifast will close", isPresented: Binding(get: { asked != nil }, set: { if !$0 { asked = nil } }), presenting: asked) { wish in
            Button(wish == .erase ? "Erase" : "Close Spotifast", role: wish == .erase ? .destructive : nil) { restart(for: wish) }
            Button("Cancel", role: .cancel) {}
        } message: { wish in
            switch wish {
            case .aside: Text("Open it again to start as a new user.")
            case .back: Text("Open it again and your things are back. What you set up as a new user goes away.")
            case .erase: Text("Your sign-in, themes, presets and history go from this \(ThisDevice.word). This can’t be undone. Your Spotify playlists stay. Spotifast closes; open it again to start over.")
            }
        }
    }

    /// iOS lets no app start itself again.
    private func restart(for wish: FreshStart.Wish) {
        guard !Demo.on else { return }
        guard FreshStart.app.ask(wish) else { return model.say("Couldn’t do that. Is this \(ThisDevice.word) full?", icon: "exclamationmark.circle") }
        LastRun.forget()
        exit(0)
    }

    /// The reliability section in words, for the shared log.
    private var reliability: String {
        var lines = Waits.Kind.allCases.compactMap { kind in waits.line(kind).map { "\(kind.rawValue): \($0)" } }
        lines += closes.map { "Closed by itself: \($0)" }
        if !lastClose.isEmpty { lines.append("iOS said: \(lastClose)") }
        lines.append("Picked up after stalling: \(model.rescues) times")
        lines += ["Quality: Wi-Fi \(SoundQuality.saved(SoundQuality.wifiKey).name), cellular \(SoundQuality.saved(SoundQuality.cellularKey).name)"]
        return lines.joined(separator: "\n")
    }
}
