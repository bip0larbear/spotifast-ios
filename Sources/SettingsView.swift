import SwiftUI

struct SettingsView: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var auth: SpotifyAuth
    @AppStorage(SpotifyAuth.clientKey) private var clientId = ""
    @AppStorage("pairLink") private var pairLink = ""
    @AppStorage("songLink") private var songLink = ""
    @AppStorage("perSongSpeed") private var perSongSpeed = false
    @AppStorage("theme") private var themeId = Theme.spotify.id
    @AppStorage(HelloLog.countKey) private var count = 0
    @AppStorage(HelloLog.lastKey) private var last = 0.0
    @State private var reach = ""
    @ObservedObject private var loads = TrackLoads.shared
    private var appName: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Spotifast" }

    var body: some View {
        NavigationStack {
            List {
                Section("Appearance") {
                    ForEach(Theme.all) { item in
                        Button { themeId = item.id } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(item.name)
                                    Text(item.detail).font(.footnote).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if themeId == item.id { Image(systemName: "checkmark").foregroundStyle(theme.link) }
                            }
                        }
                        .foregroundStyle(.primary)
                    }
                }
                Section {
                    if auth.connected {
                        Label("Connected", systemImage: "checkmark.circle.fill").foregroundStyle(theme.switchOn)
                        Button("Disconnect", role: .destructive) { auth.disconnect() }
                    } else {
                        TextField("Spotify app client ID", text: $clientId)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                        Button(auth.busy ? "Connecting…" : "Connect library") {
                            Task { await auth.connect(clientId: clientId) }
                        }
                        .disabled(auth.busy || clientId.isEmpty)
                    }
                    if !auth.message.isEmpty { Text(auth.message).font(.footnote).foregroundStyle(.secondary) }
                } header: {
                    Text("Library")
                } footer: {
                    Text("One time: at developer.spotify.com/dashboard open your Spotify app, add this redirect URI and save: \(SpotifyAuth.redirect). Then paste the app's client ID here (the same one Spotifast on the computer uses).")
                }
                Section {
                    NavigationLink { EqualizerView() } label: { Label("Equalizer", systemImage: "slider.vertical.3") }
                    Toggle("Remember speed for each song", isOn: $perSongSpeed)
                } header: {
                    Text("Playback")
                } footer: {
                    Text(perSongSpeed ? "A song you slow down or speed up plays at that speed next time. Other songs use the speed you last picked." : "One speed for everything, like the PC app. Turn on to let a song remember its own.")
                }
                Section("Playback sign-in") {
                    Text(model.status)
                    if let user = model.signedInAs { LabeledContent("Account", value: user) }
                    Text("On the Spotifast page on the computer, tap “Set up iPhone app”, then paste the link here within 2 minutes.")
                        .font(.footnote).foregroundStyle(.secondary)
                    TextField("Set-up link", text: $pairLink)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button(model.busy ? "Signing in…" : "Sign in") {
                        Task { await model.pair(link: pairLink) }
                    }
                    .disabled(model.busy || pairLink.isEmpty)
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
                    if !reach.isEmpty { Text(reach) }
                }
                Section("Developer: reliability") {
                    LabeledContent("Last songs took to start", value: model.startTimes.isEmpty ? "None yet" :
                        model.startTimes.suffix(5).map { String(format: "%.1f s", $0) }.joined(separator: ", "))
                    LabeledContent("Last playlist's first page", value: loads.lastFirstPage.map { String(format: "%.1f s", $0) } ?? "None yet")
                    LabeledContent("Music picked up after stalling", value: "\(model.rescues) times")
                }
                Section("Developer: Siri test") {
                    Text("Say “Hey Siri, \(appName) hello”. Start every request with “\(appName)”, for example “\(appName) next song”. Siri should answer without opening this app, even while driving.")
                        .font(.footnote)
                    LabeledContent("Times Siri ran it", value: "\(count)")
                    LabeledContent("Last time", value: last == 0 ? "Never" :
                        Date(timeIntervalSince1970: last).formatted(date: .abbreviated, time: .standard))
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() }.fontWeight(.semibold) } }
        }
    }
}
