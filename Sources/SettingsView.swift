import SwiftUI

/// Settings, grouped as iOS's own: the account first, then what you see, what
/// you hear, what it stores. Setting-up details and the Developer tools have
/// pages of their own.
struct SettingsView: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var auth: SpotifyAuth
    @AppStorage("perSongSpeed") private var perSongSpeed = false
    @AppStorage("theme") private var themeId = Theme.midnight.id
    @Environment(\.testing) private var testing
    @State private var showThemes = false
    @State private var showIcons = false
    @State private var showEqualizer = false
    @State private var showPhoneSignIn = false
    @State private var showAccount = false
    @State private var showDeveloper = false
    private var appName: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Spotifast" }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if let user = model.signedInAs { HiddenValue(title: "Account", value: user) }
                    else {
                        Text(Redact.text(model.signInStatus))
                        Button("Sign in with Spotify on this phone") { showPhoneSignIn = true }
                            .accessibilityIdentifier("phoneSignIn")
                    }
                    SettingsRow(title: "Sign-in and library", icon: "person.crop.circle",
                                detail: auth.connected ? "Connected" : "Library not connected") { showAccount = true }
                        .accessibilityIdentifier("accountRow")
                } header: { Text("Account") } footer: {
                    if model.signedInAs != nil { Text("Your account is hidden; tap it to show it.") }
                    else { Text("No computer needed: you get a code to approve on Spotify’s page.") }
                }
                Section("Appearance") {
                    SettingsRow(title: "Themes", icon: "paintpalette",
                                detail: Theme.named(themeId).family == themeId ? Theme.named(themeId).familyName : Theme.named(themeId).name) { showThemes = true }
                    .accessibilityIdentifier("themesRow")
                    // Another theme picked here would be set for real, unseen.
                    .disabled(testing)
                    SettingsRow(title: "App icon", icon: "app") { showIcons = true }
                        .accessibilityIdentifier("appIconRow")
                    if testing { Text("Leave Test mode to change themes.").font(.caption).foregroundStyle(theme.dim) }
                }
                Section {
                    SettingsRow(title: "Equalizer", icon: "slider.vertical.3") { showEqualizer = true }
                    Toggle("Remember speed for each song", isOn: $perSongSpeed)
                } header: {
                    Text("Playback")
                } footer: {
                    Text(perSongSpeed ? "A song you slow down or speed up plays at that speed next time. Other songs use the speed you last picked." : "One speed for everything, like the PC app. Turn on to let a song remember its own.")
                }
                Section {
                    Toggle("Play explicit songs", isOn: $model.playsExplicit)
                        .accessibilityIdentifier("playExplicit")
                } footer: {
                    Text(model.playsExplicit ? "Turn off to skip songs Spotify marks as explicit." : "Songs Spotify marks as explicit are greyed out and skipped. Music you bring over from another device plays as it is.")
                }
                if LyricsActivity.built { LyricsActivitySection() }
                SoundQualitySection()
                CanvasSection()
                Section {
                    Toggle("Show on your other devices", isOn: Binding(get: { AppModel.showOnOtherDevices },
                                                                        set: { model.setShowOnOtherDevices($0) }))
                        .accessibilityIdentifier("connectPresence")
                } header: { Text("Spotify Connect") } footer: {
                    Text("“\(AppModel.connectName)” shows up in Spotify’s device list on your PC: pick your PC there and the song carries on from this spot; pick \(AppModel.connectName) and the phone takes it over. Uses a little extra data while playing. Speed, reverb and EQ only work while Spotifast plays.")
                }
                StorageSection()
                Section("Siri") {
                    Text("Start every request with “\(appName)”: “\(appName) next song”, “\(appName) pause”, “\(appName) like this song”, “\(appName) nightcore”, “\(appName) play <song>”. Siri answers without opening the app, even while driving.")
                        .font(.footnote)
                }
                Section {
                    SettingsRow(title: "Developer", icon: "hammer") { showDeveloper = true }
                        .accessibilityIdentifier("developerRow")
                } footer: {
                    Text("Logs and tests for when something goes wrong. You don't need it to listen.")
                }
            }
            .navigationTitle("Settings")
            .privacyCover()
            .navigationDestination(isPresented: $showThemes) { ThemesView().cleanBack() }
            .navigationDestination(isPresented: $showIcons) { AppIconView().cleanBack() }
            .navigationDestination(isPresented: $showEqualizer) { EqualizerView().cleanBack() }
            .navigationDestination(isPresented: $showAccount) { AccountView().cleanBack() }
            .navigationDestination(isPresented: $showDeveloper) { DeveloperView().cleanBack() }
            .sheet(isPresented: $showPhoneSignIn) { PhoneSignInSheet() }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { BarButton("Done", bold: true) { dismiss() } } }
        }
    }
}

/// Only in the app file with widgets.
struct LyricsActivitySection: View {
    @AppStorage(LyricsActivity.key) private var on = false

    var body: some View {
        Section {
            Toggle("Lyrics on the Lock Screen", isOn: Binding(get: { on }, set: { LyricsActivity.shared.set($0) }))
                .accessibilityIdentifier("lyricsActivity")
        } footer: {
            Text("Shows the line being sung on the Lock Screen and in the Dynamic Island, beside Apple’s player. It takes room there from timers of other apps, so it is off until you want it.")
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

/// Settings > Sign-in and library: signing in again, the set-up link from the
/// computer, and the Spotify app behind the library.
struct AccountView: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var auth: SpotifyAuth
    @AppStorage(SpotifyAuth.clientKey) private var clientId = ""
    @AppStorage("pairLink") private var pairLink = ""
    @State private var showPhoneSignIn = false

    var body: some View {
        List {
            Section {
                Text(Redact.text(model.signInStatus))
                Button("Sign in with Spotify on this phone") { showPhoneSignIn = true }
                    .accessibilityIdentifier("phoneSignInAgain")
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
                Text("No computer needed: “Sign in with Spotify on this phone” gives you a code to approve on Spotify’s page.\n\nOr, at the computer: on the Spotifast page tap “Set up iPhone app”, then paste the link here within 2 minutes.\n\nNever share this link or show it on screen. It holds your computer's address and a one-time key: for those 2 minutes, anyone with it could sign in to Spotify as you.")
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
        }
        .navigationTitle("Sign-in and library")
        .navigationBarTitleDisplayMode(.inline)
        .privacyCover()
        .sheet(isPresented: $showPhoneSignIn) { PhoneSignInSheet() }
    }
}
