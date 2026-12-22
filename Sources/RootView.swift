import SwiftUI

enum RootTab: String, CaseIterable {
    case home = "Home", search = "Search", library = "Library"
    var symbol: String {
        switch self {
        case .home: return "house.fill"
        case .search: return "magnifyingglass"
        case .library: return "books.vertical.fill"
        }
    }
}

/// Home / Search / Library, the mini player above the tabs, and Now Playing.
struct RootView: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var api: SpotifyAPI
    @EnvironmentObject private var auth: SpotifyAuth
    @EnvironmentObject private var library: Library
    @State private var tab: RootTab = .home
    @State private var showNow = false
    @State private var showSettings = false
    /// Tapping the tab you're on starts it over at its top, as in Spotify.
    @State private var resets: [RootTab: Int] = [:]
    /// Height of the mini player plus tab bar, for the lists' bottom room.
    @State private var barHeight: CGFloat = 0

    var body: some View {
        ZStack {
            theme.background.ignoresSafeArea()
            ResourceMeter().frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            ForEach(RootTab.allCases, id: \.self) { item in
                Group {
                    switch item {
                    case .home: HomeView(showSettings: $showSettings)
                    case .search: SearchView()
                    case .library: LibraryView(showSettings: $showSettings)
                    }
                }
                .environment(\.barHeight, barHeight)
                .environment(\.tabShown, tab == item)
                .id(resets[item, default: 0])
                .opacity(tab == item ? 1 : 0)
                .allowsHitTesting(tab == item)
                // Kept alive so each tab stays where you left it, but out of
                // VoiceOver's reach (and the tests') while you can't see it.
                .accessibilityHidden(tab != item)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                if let elsewhere = model.elsewhere, !model.playing {
                    // Another device is playing: show it live, like Spotify.
                    ElsewhereBar(elsewhere: elsewhere)
                        .padding(.horizontal, 8).padding(.bottom, 6)
                } else if model.hasTrack {
                    MiniPlayer { showNow = true }
                        .padding(.horizontal, 8).padding(.bottom, 6)
                }
                TabBar(tab: $tab) { resets[$0, default: 0] += 1 }
            }
            .background(alignment: .bottom) {
                // Lists fade out behind the mini player instead of showing through the gap.
                LinearGradient(colors: [theme.background.opacity(0), theme.background.opacity(0.92), theme.background],
                               startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea(edges: .bottom)
            }
            .background(GeometryReader { geo in
                Color.clear.preference(key: BarHeightKey.self, value: geo.size.height)
            })
            .onPreferenceChange(BarHeightKey.self) { barHeight = $0 }
        }
        .overlay(alignment: .bottom) {
            if let text = model.toast {
                ToastLabel(text: text, icon: model.toastIcon)
                    .font(.footnote.weight(.semibold))
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(.regularMaterial, in: Capsule())
                    .padding(.bottom, model.hasTrack ? 150 : 100)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: model.toast)
        // The keyboard goes away when you leave what you were typing in:
        // another tab, Now Playing, a sheet, or by scrolling.
        .scrollDismissesKeyboard(.immediately)
        .onChange(of: tab) { Keyboard.hide() }
        .onChange(of: showNow) { Keyboard.hide() }
        .onChange(of: showSettings) { Keyboard.hide() }
        .onChange(of: model.addTarget) { Keyboard.hide() }
        .fullScreenCover(isPresented: $showNow) { NowPlayingView().cleanTaps() }
        .sheet(isPresented: $showSettings) { SettingsView().cleanTaps() }
        .sheet(item: $model.addTarget) { track in SaveInSheet(track: track).cleanTaps() }
        .confirmationDialog("Go to artist", isPresented: Binding(get: { model.artistChoice != nil }, set: { if !$0 { model.artistChoice = nil } }),
                            titleVisibility: .visible) {
            ForEach(model.artistChoice ?? []) { artist in
                Button(artist.name) { model.artistChoice = nil; model.openItem = artist.item }
            }
        }
        .task(id: auth.connected) { await library.load(api: api, force: true) }
    }
}

struct TabBar: View {
    @Environment(\.theme) private var theme
    @Binding var tab: RootTab
    var again: (RootTab) -> Void = { _ in }
    var body: some View {
        HStack {
            ForEach(RootTab.allCases, id: \.self) { item in
                Button {
                    if tab == item { again(item) } else { tab = item }
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: item.symbol).font(.system(size: 22))
                        Text(item.rawValue).font(.system(size: 10, weight: .medium))
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
                    .foregroundStyle(tab == item ? theme.text : theme.dim)
                    .scaleEffect(tab == item ? 1 : 0.94)
                    .animation(.spring(duration: 0.25), value: tab)
                }
                .buttonStyle(CleanTapStyle(pressedOpacity: 1))
                .accessibilityIdentifier("tab-\(item.rawValue)")
            }
        }
        .padding(.top, 8).padding(.bottom, 4)
        .background(theme.tabBar.background(.bar).ignoresSafeArea(edges: .bottom))
    }
}

struct MiniPlayer: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var api: SpotifyAPI
    @EnvironmentObject private var auth: SpotifyAuth
    let open: () -> Void
    @State private var showSpeed = false
    /// Whether the song is in Liked Songs; nil until known.
    @State private var liked: Bool?
    /// How far the mini player is dragged sideways: past a little, it shows
    /// the song a swipe would change to.
    @State private var peek: CGFloat = 0
    private var offSpeed: Bool { abs(model.speed - 1) > 0.001 }
    private var peeked: Track? { peek < -30 ? model.upNext : peek > 30 ? model.upPrevious : nil }

    var body: some View {
        HStack(spacing: 10) {
            Cover(url: peeked?.cover ?? model.coverUrl, radius: 4).frame(width: 40, height: 40)
                .offset(x: peek * 0.25)
                .accessibilityIdentifier(peeked == nil ? "miniCover" : "miniPeekCover")
            VStack(alignment: .leading, spacing: 1) {
                Marquee(text: peeked?.name ?? model.title, font: .footnote.weight(.semibold))
                if let peeked {
                    Text(peeked.artists).font(.caption).foregroundStyle(.white.opacity(0.72)).lineLimit(1)
                } else if let device = model.outputDevice {
                    // Like Spotify: the device in green instead of the artist.
                    Label(device.name, systemImage: device.icon)
                        .font(.caption.weight(.semibold)).foregroundStyle(theme.switchOn).lineLimit(1)
                        .labelStyle(.titleAndIcon)
                        .accessibilityLabel("Playing on \(device.name)")
                } else {
                    Text(model.artist).font(.caption).foregroundStyle(.white.opacity(0.72)).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if auth.connected {
                // As Spotify's mini player: saves to Liked Songs and opens
                // "Save in", where the song's playlists are ticked.
                Button { Task { await save() } } label: {
                    Image(systemName: liked == true ? (theme.menus == .sheet ? "checkmark.circle.fill" : "heart.fill")
                                                    : (theme.menus == .sheet ? "plus.circle" : "heart"))
                        .font(.title3)
                        .foregroundStyle(liked == true ? theme.switchOn : .white)
                        .hitTarget()
                }
                .buttonStyle(CleanTapStyle(pressedOpacity: 1))
                .accessibilityLabel(liked == true ? "Saved. Change where it's saved" : "Save")
                .accessibilityIdentifier("miniSave")
            }
            Button { showSpeed = true } label: {
                Text(String(format: "%.2f", model.speed).replacingOccurrences(of: #"0$"#, with: "", options: .regularExpression) + "×")
                    .font(.caption.weight(.bold)).monospacedDigit()
                    .lineLimit(1).fixedSize()
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(offSpeed ? theme.switchOn : Color.white.opacity(0.18), in: Capsule())
                    .foregroundStyle(offSpeed ? theme.switchOn.ink(preferring: .black) : Color.white)
                    .hitTarget()
            }
            .buttonStyle(CleanTapStyle(pressedOpacity: 1))
            Button { model.togglePause() } label: {
                Group {
                    if model.loading { ProgressView().tint(.white) } else { Image(systemName: model.playing ? "pause.fill" : "play.fill").font(.title3) }
                }
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(CleanTapStyle(pressedOpacity: 1))
        }
        .task(id: model.uri) { await loadLiked() }
        .onReceive(NotificationCenter.default.publisher(for: .savedPlacesChanged)) { _ in Task { await loadLiked() } }
        .foregroundStyle(.white)
        .padding(.leading, 8).padding(.trailing, 12).padding(.vertical, 8)
        .surface(theme.glass, (theme.tintsFromCover ? model.tint : nil) ?? theme.playerBase,
                 in: RoundedRectangle(cornerRadius: theme.glass ? 16 : 8, style: .continuous))
        .overlay(alignment: .bottom) { MiniProgress(clock: model.clock) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("miniPlayer")
        .shadow(color: .black.opacity(0.45), radius: 10, y: 4)
        .sheet(isPresented: $showSpeed) { SpeedSheet().cleanTaps().environment(\.theme, theme.scheme == .dark ? theme : .midnight) }
        .contentShape(Rectangle())
        // A tap only if the finger didn't move: a short sideways swipe (too
        // short to skip) used to open Now Playing.
        .onTapGesture { if !TouchWatch.shared.moved { open() } }
        .gesture(
            DragGesture(minimumDistance: 24)
                .onChanged { value in
                    let w = value.translation.width, h = value.translation.height
                    peek = abs(w) > abs(h) ? w : 0
                }
                .onEnded { value in
                    let w = value.translation.width, h = value.translation.height
                    withAnimation(.spring(duration: 0.25)) { peek = 0 }
                    if abs(w) > abs(h), abs(w) > 60 { if w < 0 { model.next() } else { model.previous() } }
                    else if h < -40 { open() }
                }
        )
    }

}

struct MiniProgress: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var clock: PlaybackClock
    var body: some View {
        GeometryReader { geo in
            let fraction = model.durationMs > 0 ? min(1, max(0, clock.ms / model.durationMs)) : 0
            ZStack(alignment: .leading) {
                // While a song loads, the whole line shows and a glow sweeps along it.
                if model.loading {
                    Capsule().fill(.white.opacity(0.2)).frame(height: 2)
                        .overlay { LoadingSweep(active: true).clipShape(Capsule()) }
                }
                Capsule().fill(.white).frame(width: geo.size.width * fraction, height: 2)
            }
        }
        .frame(height: 2).padding(.horizontal, 8)
    }
}

/// Pick a playlist to add a song to.
private struct BarHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

private struct BarHeightEnvironment: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

private struct TabShownEnvironment: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    /// False on a tab kept alive behind the one you're on.
    var tabShown: Bool {
        get { self[TabShownEnvironment.self] }
        set { self[TabShownEnvironment.self] = newValue }
    }
    /// Height of the mini player and tab bar over the tabs (0 in sheets).
    var barHeight: CGFloat {
        get { self[BarHeightEnvironment.self] }
        set { self[BarHeightEnvironment.self] = newValue }
    }
}

/// Hiding a whole tab from VoiceOver doesn't reach inside its navigation
/// stack (UIKit hosts each page), so every page hides itself.
struct HiddenWhenTabAway: ViewModifier {
    @Environment(\.tabShown) private var shown
    func body(content: Content) -> some View { content.accessibilityHidden(!shown) }
}

extension View {
    func hiddenWhenTabAway() -> some View { modifier(HiddenWhenTabAway()) }
}

/// Empty room at the end of a tab's list, as tall as the mini player and tab
/// bar, so its last row can always be scrolled above them and tapped.
struct BarSpacer: View {
    @Environment(\.barHeight) private var barHeight
    var body: some View {
        Color.clear.frame(height: barHeight + 12).accessibilityHidden(true)
    }
}


extension MiniPlayer {
    func loadLiked() async {
        let uri = model.uri
        guard auth.connected, !uri.isEmpty else { liked = nil; return }
        let found = try? await api.isLiked(uri)
        if model.uri == uri { liked = found }
    }

    /// Saves to Liked Songs if it isn't there yet, then opens "Save in".
    func save() async {
        guard let track = model.nowTrack else { return }
        Haptics.success()
        if liked != true {
            do { try await api.setLiked(track.uri, true); liked = true }
            catch { model.say(AppModel.plain(error)); return }
        }
        model.addTarget = track
    }
}


/// A tab's page stack. Album, artist and playlist pages opened from
/// elsewhere (Now Playing's Go to album, Go to artist) open here as full
/// pages with a back button, in the tab you're on, as in Spotify.
struct PageStack<Content: View>: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.tabShown) private var shown
    @State private var path = NavigationPath()
    let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        NavigationStack(path: $path) { content }
            .onChange(of: path.count) { Keyboard.hide() }
            .onChange(of: model.openItem) { _, item in
                guard shown, let item else { return }
                path.append(item)
                model.openItem = nil
            }
    }
}


/// What another Spotify device is playing, live: its song, cover and
/// progress, play/pause there, and a tap to carry on here.
struct ElsewhereBar: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var api: SpotifyAPI
    let elsewhere: Elsewhere
    @State private var showPlayer = false

    var body: some View {
        HStack(spacing: 10) {
            Cover(url: elsewhere.track?.cover, radius: 4).frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 1) {
                Text(elsewhere.track?.name ?? "Playing elsewhere").font(.footnote.weight(.semibold)).lineLimit(1)
                Label(elsewhere.device, systemImage: "hifispeaker.and.homepod")
                    .font(.caption.weight(.semibold)).foregroundStyle(theme.switchOn).lineLimit(1)
                    .accessibilityLabel("Playing on \(elsewhere.device)")
            }
            Spacer(minLength: 0)
            Button { Task { await model.takeOverElsewhere() } } label: {
                Image(systemName: "iphone.and.arrow.forward").font(.title3).hitTarget()
            }
            .buttonStyle(CleanTapStyle(pressedOpacity: 1))
            .accessibilityLabel("Continue here")
            .accessibilityIdentifier("elsewhereHere")
            Button { model.playPauseElsewhere() } label: {
                Image(systemName: elsewhere.playing ? "pause.fill" : "play.fill").font(.title3)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(CleanTapStyle(pressedOpacity: 1))
            .accessibilityIdentifier("elsewherePlayPause")
        }
        .foregroundStyle(.white)
        .padding(.leading, 8).padding(.trailing, 12).padding(.vertical, 8)
        .surface(theme.glass, theme.playerBase, in: RoundedRectangle(cornerRadius: theme.glass ? 16 : 8, style: .continuous))
        .overlay(alignment: .bottom) {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                GeometryReader { geo in
                    let f = elsewhere.durationMs > 0 ? elsewhere.positionMs(at: context.date) / elsewhere.durationMs : 0
                    Capsule().fill(Color.white).frame(width: geo.size.width * min(1, max(0, f)), height: 2)
                }
                .frame(height: 2).padding(.horizontal, 10)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("elsewhereBar")
        .shadow(color: .black.opacity(0.45), radius: 10, y: 4)
        .contentShape(Rectangle())
        .onTapGesture { showPlayer = true }
        .sheet(isPresented: $showPlayer) { ElsewherePlayer() }
    }
}


/// Now Playing for another device, like Spotify's: its song, cover and
/// progress live, and play/pause, skip and seek working that device.
struct ElsewherePlayer: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: AppModel
    @State private var dragMs: Double?
    /// Shown inside Now Playing (which stays open when this phone takes
    /// over), rather than as a sheet of its own.
    var embedded = false

    var body: some View {
        VStack(spacing: 22) {
            if embedded {
                HStack {
                    Button { dismiss() } label: { Image(systemName: "chevron.down").font(.title3.weight(.semibold)).frame(width: 44, height: 44) }
                        .accessibilityLabel("Close")
                    Spacer()
                }
            } else {
                Capsule().fill(.white.opacity(0.3)).frame(width: 36, height: 5).padding(.top, 8)
            }
            if let e = model.elsewhere {
                Cover(url: e.track?.cover, radius: 10)
                    .aspectRatio(1, contentMode: .fit).frame(maxWidth: 420)
                    .shadow(color: .black.opacity(0.4), radius: 18, y: 8)
                VStack(alignment: .leading, spacing: 4) {
                    Text(e.track?.name ?? "Playing elsewhere").font(.title2.weight(.bold)).lineLimit(1)
                    Text(e.track?.artists ?? "").font(.body).foregroundStyle(theme.dim).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                TimelineView(.periodic(from: .now, by: 0.5)) { context in
                    let now = dragMs ?? e.positionMs(at: context.date)
                    VStack(spacing: 4) {
                        Slider(value: Binding(get: { now }, set: { dragMs = $0 }), in: 0...max(1, e.durationMs)) { editing in
                            if !editing, let ms = dragMs { model.seekElsewhere(ms: ms); dragMs = nil }
                        }
                        .tint(.white)
                        .accessibilityIdentifier("elsewhereSeek")
                        HStack {
                            Text(Self.time(now)); Spacer(); Text(Self.time(e.durationMs))
                        }
                        .font(.caption.monospacedDigit()).foregroundStyle(theme.dim)
                    }
                }
                HStack(spacing: 44) {
                    Button { model.skipElsewhere(next: false) } label: { Image(systemName: "backward.fill").font(.title) }
                        .accessibilityIdentifier("elsewherePrevious")
                    Button { model.playPauseElsewhere() } label: {
                        Image(systemName: e.playing ? "pause.circle.fill" : "play.circle.fill").font(.system(size: 66))
                    }
                    .accessibilityIdentifier("elsewherePlayerPlayPause")
                    Button { model.skipElsewhere(next: true) } label: { Image(systemName: "forward.fill").font(.title) }
                        .accessibilityIdentifier("elsewhereNext")
                }
                .buttonStyle(CleanTapStyle(pressedOpacity: 0.6))
                Label("Playing on \(e.device)", systemImage: "hifispeaker.and.homepod")
                    .font(.footnote.weight(.semibold)).foregroundStyle(theme.switchOn)
                Button { Task { await model.takeOverElsewhere(); if !embedded { dismiss() } } } label: {
                    Label("Continue here", systemImage: "iphone.and.arrow.forward").font(.headline)
                        .frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent).tint(theme.switchOn).foregroundStyle(.black)
                .accessibilityIdentifier("elsewherePlayerHere")
            } else {
                // The other device stopped, or this phone took over.
                Text("Nothing is playing on your other devices.").foregroundStyle(theme.dim)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24)
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.playerBase.ignoresSafeArea())
        .onChange(of: model.playing) { _, now in if now, !embedded { dismiss() } }
        .accessibilityIdentifier("elsewherePlayer")
    }

    static func time(_ ms: Double) -> String {
        let s = max(0, Int(ms / 1000))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
