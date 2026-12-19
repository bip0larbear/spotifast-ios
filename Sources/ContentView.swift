import SwiftUI

/// Phase 1 test screen: shows whether Siri ran the hello command, and when.
struct ContentView: View {
    @AppStorage(HelloLog.countKey) private var count = 0
    @AppStorage(HelloLog.lastKey) private var last = 0.0
    @State private var reach = ""

    var body: some View {
        NavigationStack {
            List {
                Section("Siri test") {
                    Text("Say “Hey Siri, Spotifast hello”. Siri should answer without opening this app, even while driving.")
                    LabeledContent("Times Siri ran it", value: "\(count)")
                    LabeledContent("Last time", value: last == 0 ? "Never" :
                        Date(timeIntervalSince1970: last).formatted(date: .abbreviated, time: .standard))
                }
                Section("Engine") {
                    Text(coreInfo()).font(.footnote)
                    Button("Test the connection to Spotify") {
                        reach = "Checking…"
                        Task { reach = await reachSpotify() }
                    }
                    if !reach.isEmpty { Text(reach) }
                }
                Section("Other phrases that should work") {
                    Text("“Test Spotifast”")
                    Text("“Say hello to Spotifast”")
                }
                Section {
                    Text("Phase 1 test build: Spotifast's engine runs on this phone. Music playback comes next.")
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Spotifast")
        }
    }
}
