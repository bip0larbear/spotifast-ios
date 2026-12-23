import SwiftUI

struct SettingsView: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var auth: SpotifyAuth
    @AppStorage(SpotifyAuth.clientKey) private var clientId = ""
    @AppStorage("pairLink") private var pairLink = ""
    @AppStorage("songLink") private var songLink = ""
    @AppStorage(CrashNotes.key) private var lastClose = ""
    private let closes = UserDefaults.standard.stringArray(forKey: LastRun.key) ?? []
    @AppStorage(DeviceNotes.key) private var detailedLog = false
    @AppStorage("perSongSpeed") private var perSongSpeed = false
    @AppStorage("theme") private var themeId = Theme.midnight.id
    @AppStorage(HelloLog.countKey) private var count = 0
    @AppStorage(HelloLog.lastKey) private var last = 0.0
    @State private var canvas = ""
    @ObservedObject private var waits = Waits.shared
    @Environment(\.testing) private var testing
    @State private var reach = ""
    @State private var showThemes = false
    @State private var showEqualizer = false
    @State private var showPhoneSignIn = false
    @ObservedObject private var loads = TrackLoads.shared
    private var appName: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Spotifast" }

    var body: some View {
        NavigationStack {
            List {
                Section("Appearance") {
                    // A button (with the clean tap) that opens the page, not a list
                    // link: list links ignore the app's button rules.
                    Button { showThemes = true } label: {
                        HStack {
                            Label("Themes", systemImage: "paintpalette").foregroundStyle(theme.text)
                            Spacer()
                            Text(Theme.named(themeId).family == themeId ? Theme.named(themeId).familyName : Theme.named(themeId).name).foregroundStyle(theme.dim)
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                        }
                    }
                    .accessibilityIdentifier("themesRow")
                    // Another theme picked here would be set for real, unseen.
                    .disabled(testing)
                    if testing { Text("Leave Test mode to change themes.").font(.caption).foregroundStyle(theme.dim) }
                }
                Section {
                    if auth.connected {
                        Label("Connected", systemImage: "checkmark.circle.fill").foregroundStyle(theme.switchOn)
                        Button("Disconnect", role: .destructive) { auth.disconnect() }
                    } else {
                        SecureField("Spotify app client ID", text: $clientId)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                        Button(auth.busy ? "Connecting…" : "Connect library") {
                            Task { await auth.connect(clientId: clientId) }
                        }
                        .disabled(auth.busy || clientId.isEmpty)
                    }
                    if !auth.message.isEmpty { Text(Redact.text(auth.message)).font(.footnote).foregroundStyle(.secondary) }
                } header: {
                    Text("Library")
                } footer: {
                    Text("One time: at developer.spotify.com/dashboard open your Spotify app, add this redirect URI and save: \(SpotifyAuth.redirect). Then paste the app's client ID here (the same one Spotifast on the computer uses).\n\nKeep it to yourself: the client ID isn't a password, but it belongs to your own Spotify developer app. Don't post it or show it in videos.")
                }
                Section {
                    Button { showEqualizer = true } label: {
                        HStack {
                            Label("Equalizer", systemImage: "slider.vertical.3").foregroundStyle(theme.text)
                            Spacer()
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                        }
                    }
                    Toggle("Remember speed for each song", isOn: $perSongSpeed)
                } header: {
                    Text("Playback")
                } footer: {
                    Text(perSongSpeed ? "A song you slow down or speed up plays at that speed next time. Other songs use the speed you last picked." : "One speed for everything, like the PC app. Turn on to let a song remember its own.")
                }
                SoundQualitySection()
                CanvasSection()
                StorageSection()
                Section {
                    Text(Redact.text(model.signInStatus))
                    if let user = model.signedInAs { HiddenValue(title: "Account", value: user) }
                    Button("Sign in with Spotify on this phone") { showPhoneSignIn = true }
                        .accessibilityIdentifier("phoneSignIn")
                    // The link holds the computer's address and a key: never shown,
                    // and gone from the field as soon as it's used.
                    SecureField("Set-up link", text: $pairLink)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .accessibilityIdentifier("pairLink")
                    Button(model.busy ? "Signing in…" : "Sign in") {
                        let link = pairLink
                        pairLink = ""
                        Task { await model.pair(link: link) }
                    }
                    .disabled(model.busy || pairLink.isEmpty)
                } header: {
                    Text("Playback sign-in")
                } footer: {
                    Text("No computer needed: “Sign in with Spotify on this phone” gives you a code to approve on Spotify’s page.\n\nOr, at the computer: on the Spotifast page tap “Set up iPhone app”, then paste the link here within 2 minutes.\n\nNever share this link or show it on screen. It holds your computer's address and a one-time key: for those 2 minutes, anyone with it could sign in to Spotify as you. Your account is hidden here; tap it to show it.")
                }
                Section {
                    Text("For testing the app. You don't need anything below to listen, and nothing here changes your account.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("Developer: play a song link") {
                    TextField("Spotify song link", text: $songLink)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button("Play") { model.play(link: songLink); dismiss() }
                        .disabled(model.signedInAs == nil || songLink.isEmpty)
                }
                Section("Developer: engine") {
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
                Section {
                    Toggle("Show on your other devices", isOn: Binding(get: { AppModel.showOnOtherDevices },
                                                                        set: { model.setShowOnOtherDevices($0) }))
                        .accessibilityIdentifier("connectPresence")
                } header: { Text("Spotify Connect") } footer: {
                    Text("“\(AppModel.connectName)” shows up in Spotify’s device list on your PC: pick your PC there and the song carries on from this spot; pick \(AppModel.connectName) and the phone takes it over. Uses a little extra data while playing. Speed, reverb and EQ only work while Spotifast plays.")
                }
                Section {
                    Toggle("Detailed log", isOn: $detailedLog)
                        .accessibilityIdentifier("detailedLog")
                        .onChange(of: detailedLog) { _, _ in DeviceNotes.shared.start() }
                    ShareLink(item: DayReport(summary: reliability), preview: SharePreview("Spotifast log")) {
                        Label("Share the log", systemImage: "square.and.arrow.up")
                    }
                    .accessibilityIdentifier("shareLog")
                } header: { Text("Developer: day log") } footer: {
                    Text("What went slow or wrong over the last days, with times. It stays on this device until you share it, and holds no songs, searches or account. Detailed adds what the sound plays through (CarPlay, Bluetooth, the speaker), calls, locking, buttons pressed outside the app and whether a watch is paired, without any device's name.")
                }
                Section("Developer: reliability") {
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
                Section("Siri") {
                    Text("Start every request with “\(appName)”: “\(appName) next song”, “\(appName) pause”, “\(appName) like this song”, “\(appName) nightcore”, “\(appName) play <song>”. Siri answers without opening the app, even while driving.")
                        .font(.footnote)
                }
            }
            .navigationTitle("Settings")
            .privacyCover()
            .navigationDestination(isPresented: $showThemes) { ThemesView().cleanBack() }
            .navigationDestination(isPresented: $showEqualizer) { EqualizerView().cleanBack() }
            .sheet(isPresented: $showPhoneSignIn) { PhoneSignInSheet() }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { BarButton("Done", bold: true) { dismiss() } } }
        }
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
