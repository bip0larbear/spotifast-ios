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
    @State private var working = false

    @State private var high: CGFloat?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        Image(systemName: model.outputDevice?.icon ?? ThisDevice.icon).accessibilityHidden(true)
                            .font(.title3).foregroundStyle(theme.switchOn).frame(width: 30)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(model.outputDevice?.name ?? Self.thisDevice).font(.body.weight(.semibold)).foregroundStyle(theme.switchOn)
                            Text(model.playing ? "Playing here" : model.elsewhere != nil ? "Not playing here" : "Paused here")
                                .font(.caption).foregroundStyle(theme.dim)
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
                } header: { Text(Self.thisDevice).foregroundStyle(theme.dim).textCase(nil) }
                .listRowBackground(theme.tile)

                // Only when another device really is the one playing: not
                // while the phone plays, and never for Spotifast's own entry.
                if let remote, DevicesSheet.offersContinueHere(remote: remote, playingHere: model.playing) {
                    Section {
                        Button { Task { await takeOver(remote) } } label: {
                            HStack(spacing: 14) {
                                Image(systemName: "arrow.down.forward.circle.fill").accessibilityHidden(true).font(.title2).foregroundStyle(theme.switchOn).frame(width: 30)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Continue here").font(.body.weight(.semibold)).foregroundStyle(theme.text)
                                    Text("\(remote.track.name) · \(remote.track.artists)").font(.caption).foregroundStyle(theme.dim).lineLimit(1)
                                }
                            }
                        }
                        .accessibilityIdentifier("continueHere")
                    } header: { Text("Playing on \(remote.device.name)").foregroundStyle(theme.dim).textCase(nil) }
                    .listRowBackground(theme.tile)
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
                        LoadingNotice { Task { await load() } }
                    } else if let problem {
                        Notice(text: problem) { Task { await load() } }
                    } else if others.isEmpty {
                        Text("No other Spotify devices are on. Open Spotify on your PC and it shows up here.")
                            .font(.footnote).foregroundStyle(theme.dim)
                    } else {
                        ForEach(others) { device in
                            Button { Task { await handOver(to: device) } } label: {
                                HStack(spacing: 14) {
                                    Image(systemName: device.icon).accessibilityHidden(true).font(.title3).foregroundStyle(theme.text).frame(width: 30)
                                    Text(device.name).font(.body).foregroundStyle(theme.text)
                                    Spacer()
                                }
                                .contentShape(Rectangle())
                            }
                            .accessibilityIdentifier("device-\(device.id)")
                        }
                    }
                } header: { Text("Your Spotify devices").foregroundStyle(theme.dim).textCase(nil) }
                .listRowBackground(theme.tile)
            }
            .fitRoom($high)
            .scrollContentBackground(.hidden)
            .background(theme.background.ignoresSafeArea())
            .disabled(working)
            .navigationTitle("Play on")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { BarButton("Done", bold: true) { dismiss() } } }
        }
        .fitSheet(high)
        .task(id: auth.canUseDevices) { await load() }
    }

    /// Spotifast's own entry isn't a place to send the song: alone, it left the list blank.
    private var others: [SpotifyDevice] { devices.filter { !AppModel.isSelf($0.name) } }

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
            let at = model.heardMs, asked = Date()
            try await api.playThere(device, track: track, positionMs: at, context: model.playingSource)
            Waits.shared.note(.device, Date().timeIntervalSince(asked))
            let queued = model.queuedHere
            model.pause()
            model.handedOff(uri: track.uri, atMs: Double(at), to: device)
            Haptics.success()
            model.say("Playing on \(device.name)", icon: device.icon)
            // Your queued songs go along, in order.
            model.sendQueue(queued, to: device)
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
        model.say("Continuing here from \(remote.device.name)", icon: ThisDevice.icon)
        dismiss()
    }
}

extension DevicesSheet {
    static var thisDevice: String { "This \(ThisDevice.name)" }

    /// "Continue here" is for taking a song from another device: only while
    /// one is playing, not while this phone plays, and not Spotifast itself.
    nonisolated static func offersContinueHere(remote: RemotePlayback, playingHere: Bool) -> Bool {
        !playingHere && remote.device.active && remote.playing && !AppModel.isSelf(remote.device.name)
    }
}
