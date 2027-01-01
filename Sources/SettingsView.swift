import SwiftUI

/// Settings, as short as iOS's own: one row for each thing, and its switches
/// on a page behind it. Nothing on the first page needs explaining.
struct SettingsView: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var auth: SpotifyAuth
    @AppStorage("theme") private var themeId = Theme.midnight.id
    @Environment(\.testing) private var testing
    @State private var showThemes = false
    @State private var showIcons = false
    @State private var showEqualizer = false
    @State private var showAside = false
    @State private var showPhoneSignIn = false
    @State private var showAccount = false
    @State private var showDeveloper = false
    @State private var page: SettingsPage?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    SettingsRow(title: "Account", icon: "person.crop.circle",
                                detail: model.signedInAs == nil ? "Signed out" : auth.connected ? "" : "Library not connected") { showAccount = true }
                        .accessibilityIdentifier("accountRow")
                    if model.signedInAs == nil {
                        Button("Sign in with Spotify on this \(ThisDevice.word)") { showPhoneSignIn = true }
                            .accessibilityIdentifier("phoneSignIn")
                    }
                }
                Section {
                    SettingsRow(title: "Themes", icon: "paintpalette",
                                detail: Theme.named(themeId).family == themeId ? Theme.named(themeId).familyName : Theme.named(themeId).name) { showThemes = true }
                    .accessibilityIdentifier("themesRow")
                    // Another theme picked here would be set for real, unseen.
                    .disabled(testing)
                    SettingsRow(title: "App icon", icon: "app.badge") { showIcons = true }
                        .accessibilityIdentifier("appIconRow")
                    row(.nowPlaying)
                } footer: {
                    if testing { Text("Leave Test mode to change themes.") }
                }
                Section {
                    SettingsRow(title: "Equalizer", icon: "slider.vertical.3") { showEqualizer = true }
                    row(.sound)
                    row(.playback)
                    // Only for those who use it.
                    if !model.aside.isEmpty {
                        SettingsRow(title: "Skipped in lists", icon: "archivebox", detail: "\(model.aside.count)") { showAside = true }
                            .accessibilityIdentifier("asideRow")
                    }
                }
                Section {
                    row(.lyrics)
                    row(.car)
                    row(.devices)
                    row(.siri)
                }
                Section {
                    row(.storage)
                    SettingsRow(title: "Developer", icon: "hammer") { showDeveloper = true }
                        .accessibilityIdentifier("developerRow")
                }
            }
            .navigationTitle("Settings")
            .privacyCover()
            .navigationDestination(isPresented: $showThemes) { ThemesView().cleanBack() }
            .navigationDestination(isPresented: $showIcons) { AppIconView().cleanBack() }
            .navigationDestination(isPresented: $showAside) { SongsAsideView().cleanBack() }
            .navigationDestination(isPresented: $showEqualizer) { EqualizerView().cleanBack() }
            .navigationDestination(isPresented: $showAccount) { AccountView().cleanBack() }
            .navigationDestination(isPresented: $showDeveloper) { DeveloperView().cleanBack() }
            .navigationDestination(item: $page) { SettingsPageView(page: $0).cleanBack() }
            .sheet(isPresented: $showPhoneSignIn) { PhoneSignInSheet() }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { BarButton("Done", bold: true) { dismiss() } } }
        }
    }

    private func row(_ one: SettingsPage) -> some View {
        SettingsRow(title: one.title, icon: one.icon) { page = one }.accessibilityIdentifier("settings-\(one.rawValue)")
    }
}

/// A page of switches behind a row of Settings.
enum SettingsPage: String, CaseIterable, Identifiable {
    case nowPlaying, sound, playback, lyrics, car, devices, siri, storage
    var id: String { rawValue }
    var title: String {
        switch self {
        case .nowPlaying: "Canvas and visualizer"
        case .sound: "Sound quality"
        case .playback: "Playback"
        case .lyrics: "Lyrics outside the app"
        case .car: "Car display"
        case .devices: "Spotify Connect"
        case .siri: "Siri"
        case .storage: "Storage"
        }
    }
    var icon: String {
        switch self {
        case .nowPlaying: "play.rectangle"
        case .sound: "waveform"
        case .playback: "play.circle"
        case .lyrics: "quote.bubble"
        case .car: "car"
        case .devices: "hifispeaker"
        case .siri: "mic"
        case .storage: "internaldrive"
        }
    }
}

struct SettingsPageView: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage("perSongSpeed") private var perSongSpeed = false
    @AppStorage(FreshShuffle.key) private var freshShuffle = false
    let page: SettingsPage
    private var appName: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Spotifast" }

    var body: some View {
        List {
            switch page {
            case .nowPlaying: VisualizerPeek(); VisualizerSection(); CanvasSection()
            case .sound: SoundQualitySection()
            case .playback: playback
            case .lyrics: PlayerPeek(); LyricsOutsideSection()
            case .car: CarPeek(); CarDisplaySection()
            case .devices: devices
            case .siri: siri
            case .storage: StorageSection()
            }
        }
        .navigationTitle(page.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private var playback: some View {
        Section {
            Toggle("Remember speed for each song", isOn: $perSongSpeed).accessibilityIdentifier("perSongSpeed")
        } footer: {
            Text(perSongSpeed ? "A song you slow down or speed up plays at that speed next time. Other songs use the speed you last picked." : "One speed for everything, like the PC app. Turn on to let a song remember its own.")
        }
        Section {
            Toggle("Fresh shuffle", isOn: $freshShuffle).accessibilityIdentifier("freshShuffle")
        } footer: {
            Text(freshShuffle ? "Shuffle leaves songs you heard in the last week for last." : "Shuffle is fully random. Turn on to leave songs you heard in the last week for last.")
        }
        Section {
            Toggle("Play explicit songs", isOn: $model.playsExplicit)
                .accessibilityIdentifier("playExplicit")
        } footer: {
            Text(model.playsExplicit ? "Turn off to skip songs Spotify marks as explicit." : "Songs Spotify marks as explicit are grayed out and skipped. Music you bring over from another device plays as it is.")
        }
    }

    private var devices: some View {
        Section {
            Toggle("Show on your other devices", isOn: Binding(get: { AppModel.showOnOtherDevices },
                                                                set: { model.setShowOnOtherDevices($0) }))
                .accessibilityIdentifier("connectPresence")
        } footer: {
            Text("Pick \(AppModel.connectName) in Spotify on your PC and this \(ThisDevice.word) takes the song over. Pick your PC here and it carries on there. Speed, reverb and EQ only work while Spotifast plays.")
        }
    }

    private var siri: some View {
        Section {
            ForEach(["next song", "pause", "like this song", "nightcore", "play <song>"], id: \.self) { Text("“\(appName) \($0)”") }
        } header: {
            Text("Things to say").textCase(nil)
        } footer: {
            Text("Siri answers without opening the app, even while driving.")
        }
    }
}

/// Apple's player as the switches under it leave it: changes as you change them.
struct PlayerPeek: View {
    @AppStorage(PlayerLine.key) private var inPlayer = false
    @AppStorage(PlayerLine.nextKey) private var nextLine = false

    var body: some View {
        Section {
            VStack(spacing: 14) {
                HStack(spacing: 12) {
                    SampleCover().frame(width: 52, height: 52).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(inPlayer ? "The line being sung" : "Song name").font(.headline)
                        Text(inPlayer && nextLine ? "The line after it" : "Artist").font(.subheadline).foregroundStyle(.secondary)
                    }
                    .contentTransition(.opacity)
                    Spacer(minLength: 0)
                }
                Capsule().fill(.primary.opacity(0.18)).frame(height: 5)
                    .overlay(alignment: .leading) { Capsule().fill(.primary.opacity(0.7)).frame(width: 96, height: 5) }
                HStack(spacing: 44) { Image(systemName: "backward.fill"); Image(systemName: "pause.fill").font(.title); Image(systemName: "forward.fill") }.font(.title3)
            }
            .padding(.vertical, 8)
            .animation(.easeInOut(duration: 0.25), value: [inPlayer, nextLine])
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Apple’s player shows " + (inPlayer ? "the line being sung" + (nextLine ? " and the line after it" : " and the artist") : "the song’s name and the artist"))
            .accessibilityIdentifier("playerPeek")
        }
    }
}

/// A long name on a car's screen, cut as the setting under it says.
struct CarPeek: View {
    @AppStorage(CarText.key) private var width = CarText.standard
    private static let long = "A song with a really long name that goes on and on, live"

    var body: some View {
        Section {
            HStack(spacing: 14) {
                SampleCover().frame(width: 64, height: 64).clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(width == 0 ? Self.long : CarText.cut(Self.long, width)).font(.headline).lineLimit(1)
                    Text("Artist").font(.subheadline).foregroundStyle(.white.opacity(0.7))
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(.white)
            .padding(.vertical, 10)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("On the car’s screen: " + (width == 0 ? Self.long : CarText.cut(Self.long, width)))
            .accessibilityIdentifier("carPeek")
        }
        .listRowBackground(Color.black)
    }
}

/// The chosen visualizer, in the theme's own colours.
struct VisualizerPeek: View {
    @Environment(\.theme) private var theme
    @AppStorage(VisualizerStyle.key) private var choice: String?

    var body: some View {
        let style = VisualizerStyle.chosen(choice, theme: theme)
        Section {
            ZStack {
                if style != .none {
                    VisualizerView(style: style, strength: 0.9).environment(\.previewing, true)
                        .frame(width: style == .ring ? 64 * VisualizerStyle.ringRoom : nil, height: style == .ring ? 64 * VisualizerStyle.ringRoom : 110)
                }
                HStack(spacing: 40) {
                    Image(systemName: "backward.fill").font(.title2)
                    Image(systemName: "pause.fill").font(.title2).foregroundStyle(theme.switchOn.ink(preferring: .black))
                        .frame(width: 64, height: 64).background(theme.switchOn, in: Circle())
                    Image(systemName: "forward.fill").font(.title2)
                }
                .foregroundStyle(theme.text)
            }
            .frame(maxWidth: .infinity).frame(height: 116)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(style == .none ? "No visualizer" : "\(style.name) visualizer")
            .accessibilityIdentifier("visualizerPeek")
        }
        .listRowInsets(EdgeInsets())
    }
}

/// The app's own photo, as on the setup's sample song.
private struct SampleCover: View {
    var body: some View {
        if let link = Sample.cover?.link { Cover(url: link, radius: 0) } else { Color.secondary.opacity(0.3) }
    }
}

/// The line being sung, outside the app. The card is only in the app file with widgets.
struct LyricsOutsideSection: View {
    @AppStorage(LyricsActivity.key) private var on = false
    @AppStorage(PlayerLine.key) private var inPlayer = false
    @AppStorage(PlayerLine.carKey) private var inCar = false
    @AppStorage(PlayerLine.nextKey) private var nextLine = false
    @AppStorage(PlayerLine.Below.key) private var below = PlayerLine.Below.song
    @AppStorage(BetweenLines.key) private var between = BetweenLines.song
    @AppStorage(BetweenLines.ownKey) private var ownWords = ""

    var body: some View {
        Section {
            Toggle("Lyrics in Apple’s player", isOn: $inPlayer)
                .accessibilityIdentifier("lyricsInPlayer")
                .onChange(of: inPlayer) { PlayerLine.noteSettings() }
            if inPlayer {
                Toggle("Next line under it", isOn: $nextLine)
                    .accessibilityIdentifier("nextLineInPlayer")
                Picker("In the album’s place", selection: $below) {
                    ForEach(PlayerLine.Below.allCases) { Text($0.name).tag($0) }
                }
                .accessibilityIdentifier("albumPlaceInPlayer")
                Picker("When nobody sings", selection: $between) {
                    ForEach(BetweenLines.allCases) { Text($0.name).tag($0) }
                }
                .accessibilityIdentifier("betweenLyrics")
                if between == .own {
                    TextField("Your words, or emoji", text: $ownWords)
                        .onChange(of: ownWords) { if ownWords.count > BetweenLines.longest { ownWords = String(ownWords.prefix(BetweenLines.longest)) } }
                        .accessibilityIdentifier("betweenLyricsOwn")
                }
                Toggle("In CarPlay too", isOn: $inCar)
                    .accessibilityIdentifier("lyricsInCar")
                    .onChange(of: inCar) { PlayerLine.noteSettings() }
            }
            if LyricsActivity.built {
                Toggle("Lyrics on their own card", isOn: Binding(get: { on }, set: { LyricsActivity.shared.set($0); PlayerLine.noteSettings() }))
                    .accessibilityIdentifier("lyricsActivity")
            }
        } footer: {
            Text("The line being sung takes the place of the song’s name on the Lock Screen, in Control Center and in the Dynamic Island when you hold it. CarPlay keeps the song’s name unless you switch it on for passengers."
                 + (LyricsActivity.built ? "\n\nThe card sits beside Apple’s player. iOS often stops it while another app is open; the line then moves to Apple’s player." : ""))
        }
    }
}

/// A row that opens a page. A button (with the clean tap), not a list link:
/// list links ignore the app's button rules.
struct SettingsRow: View {
    @Environment(\.theme) private var theme
    let title: String
    let icon: String
    var detail = ""
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack {
                Label(title, systemImage: icon).foregroundStyle(theme.text)
                Spacer()
                if !detail.isEmpty { Text(detail).foregroundStyle(theme.dim).lineLimit(1) }
                Image(systemName: "chevron.right").accessibilityHidden(true).font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
        }
    }
}

/// Settings > Account: signing in again, the set-up link from the
/// computer, and the Spotify app behind the library.
struct AccountView: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var auth: SpotifyAuth
    @AppStorage("pairLink") private var pairLink = ""
    @State private var showPhoneSignIn = false
    @State private var showKey = false

    var body: some View {
        List {
            Section {
                if let user = model.signedInAs { HiddenValue(title: "Account", value: user) }
                else { Text(Redact.text(model.signInStatus)) }
                Button(model.signedInAs == nil ? "Sign in with Spotify on this \(ThisDevice.word)" : "Sign in again") { showPhoneSignIn = true }
                    .accessibilityIdentifier("phoneSignInAgain")
            }
            Section {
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
                Text("With your computer").textCase(nil)
            } footer: {
                Text("On the Spotifast page on your computer, “Set up iPhone app” makes this link. It works for 2 minutes. Never share it or show it on screen: with it, anyone could sign in to Spotify as you.")
            }
            Section {
                if auth.connected {
                    Label("Connected", systemImage: "checkmark.circle.fill").foregroundStyle(theme.switchOn)
                    Button("Disconnect", role: .destructive) { auth.disconnect() }
                } else {
                    Button("Connect your library") { showKey = true }.accessibilityIdentifier("connectLibrary")
                }
                if !auth.message.isEmpty { Text(Redact.text(auth.message)).font(.footnote).foregroundStyle(.secondary) }
            } header: {
                Text("Library").textCase(nil)
            } footer: {
                Text("Your playlists, liked songs and search need a key from Spotify. It’s free, and you only do it once.")
            }
        }
        .navigationTitle("Account")
        .navigationBarTitleDisplayMode(.inline)
        .privacyCover()
        .sheet(isPresented: $showPhoneSignIn) { PhoneSignInSheet() }
        .sheet(isPresented: $showKey) { KeySheet().cleanTaps() }
    }
}
