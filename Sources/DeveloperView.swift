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
                Text("Sends each song you hear on this device, and how long you really heard it, so it can count for Wrapped, listening time and suggestions. Spotify lists only what you heard for more than 30 seconds, and it may not count at all. Spotify has no official way for other apps to do this, so it uses Spotify’s own private messages, and Spotify could limit or close your account for it.")
            }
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
