import SwiftUI

/// Where to play: this iPhone's outputs (Bluetooth, AirPlay) at the top, your
/// Spotify devices below. Picking a Spotify device hands the song over at the
/// same spot; a song playing on another device can be taken over here.
struct DevicesSheet: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var api: SpotifyAPI
    @EnvironmentObject private var auth: SpotifyAuth
    @State private var devices: [SpotifyDevice] = []
    @State private var remote: RemotePlayback?
    @State private var loading = true
    @State private var problem: String?
    @State private var confirm: SpotifyDevice?
    @State private var working = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        Image(systemName: model.outputDevice?.icon ?? "iphone")
                            .font(.title3).foregroundStyle(theme.switchOn).frame(width: 30)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(model.outputDevice?.name ?? "This iPhone").font(.body.weight(.semibold)).foregroundStyle(theme.switchOn)
                            Text("Playing here. Speed, reverb and EQ work.").font(.caption).foregroundStyle(theme.dim)
                        }
                        Spacer()
                        // Apple's own list of headphones, speakers and AirPlay.
                        ZStack {
                            Image(systemName: "airplayaudio").font(.title3).foregroundStyle(theme.text)
                            ApplePicker()
                        }
                        .frame(width: 44, height: 44)
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("Bluetooth or AirPlay")
                        .accessibilityIdentifier("phoneOutputs")
                    }
                } header: { Text("This iPhone") }

                if let remote, remote.device.active {
                    Section {
                        Button { Task { await takeOver(remote) } } label: {
                            HStack(spacing: 14) {
                                Image(systemName: "arrow.down.forward.circle.fill").font(.title2).foregroundStyle(theme.switchOn).frame(width: 30)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Continue here").font(.body.weight(.semibold)).foregroundStyle(theme.text)
                                    Text("\(remote.track.name) · \(remote.track.artists)").font(.caption).foregroundStyle(theme.dim).lineLimit(1)
                                }
                            }
                        }
                        .accessibilityIdentifier("continueHere")
                    } header: { Text("Playing on \(remote.device.name)") }
                }

                Section {
                    if !auth.connected {
                        Text("Connect your library in Settings to see your Spotify devices.").font(.footnote).foregroundStyle(theme.dim)
                    } else if !auth.canUseDevices {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Spotifast needs your OK once more to see your Spotify devices.")
                                .font(.footnote).foregroundStyle(theme.dim)
                            Button("Connect again") { Task { await reconnect() } }
                                .font(.body.weight(.semibold)).foregroundStyle(theme.switchOn)
                                .accessibilityIdentifier("reconnectDevices")
                        }
                    } else if loading {
                        ProgressView()
                    } else if let problem {
                        Text(problem).font(.footnote).foregroundStyle(theme.dim)
                    } else if devices.isEmpty {
                        Text("No other Spotify devices are on. Open Spotify on your PC and it shows up here.")
                            .font(.footnote).foregroundStyle(theme.dim)
                    } else {
                        ForEach(devices) { device in
                            Button { confirm = device } label: {
                                HStack(spacing: 14) {
                                    Image(systemName: device.icon).font(.title3).foregroundStyle(theme.text).frame(width: 30)
                                    Text(device.name).font(.body).foregroundStyle(theme.text)
                                    Spacer()
                                }
                                .contentShape(Rectangle())
                            }
                            .accessibilityIdentifier("device-\(device.id)")
                        }
                    }
                } header: { Text("Your Spotify devices") }
            }
            .disabled(working)
            .navigationTitle("Play on")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { BarButton("Done", bold: true) { dismiss() } } }
            .confirmationDialog(confirm.map { "Play on \($0.name)?" } ?? "", isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } }),
                                titleVisibility: .visible, presenting: confirm) { device in
                Button("Play on \(device.name)") { Task { await handOver(to: device) } }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("The song carries on there from this spot. Speed, reverb and EQ only work while Spotifast plays.")
            }
        }
        .task(id: auth.canUseDevices) { await load() }
    }

    private func load() async {
        guard auth.connected, auth.canUseDevices else { loading = false; return }
        loading = true
        problem = nil
        do {
            devices = try await api.devices()
            remote = await api.remotePlayback()
        } catch {
            problem = AppModel.plain(error)
        }
        loading = false
    }

    private func reconnect() async {
        guard let id = auth.clientId else { return }
        await auth.connect(clientId: id)
        await load()
    }

    private func handOver(to device: SpotifyDevice) async {
        guard let track = model.nowTrack else { return }
        working = true
        defer { working = false }
        do {
            try await api.playThere(device, track: track, positionMs: model.heardMs, context: model.playingSource)
            model.pause()
            Haptics.success()
            model.say("Playing on \(device.name)", icon: device.icon)
            dismiss()
        } catch {
            Haptics.warning()
            model.say(AppModel.plain(error), icon: "exclamationmark.circle")
        }
    }

    private func takeOver(_ remote: RemotePlayback) async {
        working = true
        defer { working = false }
        await api.pauseThere(remote.device)
        await model.continueHere(remote, api: api)
        Haptics.success()
        model.say("Continuing here from \(remote.device.name)", icon: "iphone")
        dismiss()
    }
}
