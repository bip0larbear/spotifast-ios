import SwiftUI

/// Phase 2 test screen (rough on purpose): sign in from the PC, play a song.
struct ContentView: View {
    @StateObject private var model = AppModel()
    @AppStorage("pairLink") private var pairLink = ""
    @AppStorage("songLink") private var songLink = ""
    @AppStorage(HelloLog.countKey) private var count = 0
    @AppStorage(HelloLog.lastKey) private var last = 0.0
    @State private var reach = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(model.status)
                    if !model.title.isEmpty {
                        LabeledContent(model.title, value: model.artist)
                    }
                    if let user = model.signedInAs { LabeledContent("Account", value: user) }
                }
                Section("Set up") {
                    Text("On the Spotifast page on this phone, tap “Set up iPhone app”, then paste the link here within 2 minutes.")
                        .font(.footnote).foregroundStyle(.secondary)
                    TextField("Set-up link", text: $pairLink)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button(model.busy ? "Signing in…" : "Sign in") {
                        Task { await model.pair(link: pairLink) }
                    }
                    .disabled(model.busy || pairLink.isEmpty)
                }
                Section("Play a song") {
                    TextField("Spotify song link", text: $songLink)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    HStack {
                        Button("Play") { model.play(link: songLink) }
                            .disabled(model.signedInAs == nil || songLink.isEmpty)
                        Spacer()
                        Button(model.playing ? "Pause" : "Resume") { model.togglePause() }
                            .disabled(model.uri.isEmpty)
                    }
                    .buttonStyle(.borderless)
                    if !model.uri.isEmpty { Text(model.uri).font(.footnote).foregroundStyle(.secondary) }
                }
                Section("Engine") {
                    Text(coreInfo()).font(.footnote)
                    Button("Test the connection to Spotify") {
                        reach = "Checking…"
                        Task { reach = await reachSpotify() }
                    }
                    if !reach.isEmpty { Text(reach) }
                }
                Section("Siri test") {
                    Text("Say “Hey Siri, Spotifast hello” (or “Spotifast hello”). Siri should answer without opening this app, even while driving. If Siri opens Spotify, open the Shortcuts app once and check Spotifast is listed there.")
                    LabeledContent("Times Siri ran it", value: "\(count)")
                    LabeledContent("Last time", value: last == 0 ? "Never" :
                        Date(timeIntervalSince1970: last).formatted(date: .abbreviated, time: .standard))
                }
            }
            .navigationTitle("Spotifast")
        }
    }
}
