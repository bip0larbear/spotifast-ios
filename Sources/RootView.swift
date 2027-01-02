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
    @Environment(\.testing) private var testing
    @Environment(\.testCanSave) private var canSave
    @ObservedObject private var test = TestMode.shared
    /// With a theme test on top of the app, only the copy in front answers.
    private var inFront: Bool { testing == test.on }
    @State private var tab: RootTab = .home
    @State private var showNow = false
    @State private var showSettings = false
    /// Tapping the tab you're on starts it over at its top, as in Spotify.
    @State private var resets: [RootTab: Int] = [:]
    /// Height of the mini player plus tab bar, for the lists' bottom room.
    @State private var barHeight: CGFloat = 0
    @Namespace private var growing

    var body: some View {
        ZStack {
            theme.foot.ignoresSafeArea()
            ResourceMeter().frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            ForEach(RootTab.allCases, id: \.self) { item in
                Group {
                    switch item {
                    case .home: HomeView(showSettings: $showSettings).environment(\.openPlayer) { showNow = true }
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
            RootBars(tab: $tab, height: $barHeight, open: { showNow = true }) { resets[$0, default: 0] += 1 }
                .environment(\.playerOpen, showNow)
                .environment(\.growing, Growing.on(theme) ? growing : nil)
        }
        .overlay { if theme.grain { Grain(wear: theme.wear) } }
        .overlay(alignment: .bottom) {
            // The player on top says it itself.
            if !showNow, let text = model.toast ?? model.loadNote {
                ToastLabel(text: text, icon: model.toast == nil ? "hourglass" : model.toastIcon)
                    .font(.footnote.weight(.semibold))
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(.regularMaterial, in: Capsule())
                    .padding(.bottom, model.hasTrack ? 150 : 100)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: model.toast ?? model.loadNote)
        // The keyboard goes away when you leave what you were typing in:
        // another tab, Now Playing, a sheet, or by scrolling.
        .scrollDismissesKeyboard(.immediately)
        .onChange(of: tab) { Keyboard.hide() }
        .onChange(of: showNow, initial: true) { Keyboard.hide(); Turning.allow(showNow) }
        .onChange(of: showSettings) { Keyboard.hide() }
        .onChange(of: model.addTarget) { Keyboard.hide() }
        .fullScreenCover(isPresented: $showNow) { NowPlayingView().modifier(OnPaper()).testHeader(canSave: canSave, show: testing).cleanTaps(ownMessages: true).growsFrom(growing, on: Growing.on(theme)) }
        .sheet(item: Binding(get: { inFront ? model.creditsOf : nil }, set: { model.creditsOf = $0 })) { track in
            CreditsView(track: track) { artist in DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { model.openItem = artist } }.cleanTaps().roomySheet()
        }
        .sheet(isPresented: $showSettings) {
            SettingsView().cleanTaps().roomySheet()
                // Themes change while it's open: without this iOS's own words
                // in it (titles, pickers) stay as they were, white on white.
                .preferredColorScheme(theme.scheme)
        }
        // The idle look is Now Playing's.
        .onChange(of: test.idle) { _, idle in if testing, idle { showNow = true } }
        .sheet(item: Binding(get: { inFront ? model.addTarget : nil }, set: { model.addTarget = $0 })) { track in SaveInSheet(track: track).cleanTaps().roomySheet() }
        .asks("Go to artist", isPresented: Binding(get: { inFront && model.artistChoice != nil }, set: { if !$0 { model.artistChoice = nil } })) {
            ForEach(model.artistChoice ?? []) { artist in
                Button(artist.name) { model.artistChoice = nil; model.openItem = artist.item }
            }
        }
        .onAppear {
            Waits.shared.appShown()
            if Demo.on, let name = UserDefaults.standard.string(forKey: "demoLink"), let link = WidgetLink(rawValue: name) { follow(link) }
        }
        .onOpenURL { url in
            guard !testing else { return }
            if let link = WidgetLink(url) { follow(link) } else if ThemeCode.isOne(url) { ThemeArrival.show(ThemeCode.read(url), wearing: theme, model, auth, api, library) }
        }
        .task(id: auth.connected) { await library.load(api: api) }
    }
}

extension RootView {
    /// A widget was tapped.
    private func follow(_ link: WidgetLink) {
        showNow = false
        showSettings = false
        switch link {
        case .resume:
            if !model.hasTrack { tab = .home } else if !model.playing, !model.loading { model.togglePause() }
        case .liked: Task { await ItemPlayer.play(.liked, shuffled: model.shuffle, api: api, model: model) }
        case .search: tab = .search
        case .library: tab = .library
        }
    }
}

/// The mini player and the tabs, over the foot of every tab.
struct RootBars: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @Binding var tab: RootTab
    /// How tall they are, for the lists' bottom room.
    @Binding var height: CGFloat
    var open: () -> Void = {}
    var again: (RootTab) -> Void = { _ in }
    @Environment(\.previewing) private var previewing
    @Environment(\.growing) private var growing
    @ObservedObject private var fold = BarFold.shared
    @ObservedObject private var home = HomeSong.shared
    /// The small player's own room, kept for the lists while it's away.
    @State private var miniRoom: CGFloat = 68
    /// Home shows the same song big, with its own pause. Another device's name is only on the small player.
    private var away: Bool { home.big && tab == .home && !previewing && !model.mirroring && !folds && !Growing.on(theme) }
    /// One small bar: the tab you're on and a short mini player.
    private var folds: Bool { theme.barFolds || Demo.folds }
    private var small: Bool { fold.folded && folds && model.hasTrack && !model.offline && !previewing }

    var body: some View {
        let layout = small ? AnyLayout(HStackLayout(spacing: 8)) : AnyLayout(VStackLayout(spacing: 0))
        layout {
            if small { FoldedTab(tab: tab).padding(.bottom, 6).transition(.scale(scale: 0.6).combined(with: .opacity)) }
            // Another device playing shows here too (`mirroring`), with
            // the device's name in place of the artist, like Spotify.
            if model.hasTrack, !away {
                MiniPlayer(open: { open() }, small: small).modifier(OnPaper())
                    .growsInto(growing)
                    .editorPart(.background, PreviewPart.miniId)
                    // Of colour from edge to edge, as the lists over it.
                    .padding(.horizontal, small || theme.coverEdges ? 0 : 8).padding(.bottom, theme.coverEdges && !small ? 0 : 6)
                    .background(GeometryReader { geo in Color.clear.onChange(of: geo.size.height, initial: true) { _, high in if !small, high > 30 { miniRoom = high } } })
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            if small, tab != .search { FoldedTab(tab: .search) { tab = .search }.padding(.bottom, 6).transition(.scale(scale: 0.6).combined(with: .opacity)) }
            if model.offline {
                Label("No internet connection", systemImage: "wifi.slash")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(theme.text)
                    .frame(maxWidth: .infinity).padding(.vertical, 5)
                    .background(theme.tile)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("offlineBar")
                    .transition(.opacity)
            }
            if !small {
                TabBar(tab: $tab, again: again)
                    .editorPart(.background, PreviewPart.tabsId)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(.horizontal, small ? 12 : 0)
        .onChange(of: folds, initial: true) { if !previewing { fold.on = folds } }
        .onChange(of: tab) { if !previewing { fold.open() } }
        .animation(.easeInOut(duration: 0.25), value: model.offline)
        .animation(.snappy(duration: 0.28), value: away)
        .background(alignment: .bottom) {
            // Lists fade out behind the mini player instead of showing through the gap.
            LinearGradient(stops: [.init(color: theme.foot.opacity(0), location: 0), .init(color: theme.foot.opacity(0.9), location: 0.3), .init(color: theme.foot, location: 0.48)],
                           startPoint: .top, endPoint: .bottom)
                // With only the tabs there it starts over them: no hard edge.
                .padding(.top, away ? -36 : 0)
                .allowsHitTesting(false)
                .ignoresSafeArea(edges: .bottom)
        }
        .background(GeometryReader { geo in
            Color.clear.preference(key: BarHeightKey.self, value: geo.size.height)
        })
        .onPreferenceChange(BarHeightKey.self) { [small, away, miniRoom] in
            // Lists keep the room of the whole bar, so nothing in them jumps.
            if !small { height = $0 + (away ? miniRoom : 0) }
        }
    }
}

struct TabBar: View {
    @Environment(\.theme) private var theme
    @Binding var tab: RootTab
    var again: (RootTab) -> Void = { _ in }
    var body: some View {
        switch theme.bar {
        case .labels:
            row.padding(.top, 8).padding(.bottom, 4)
                .background(theme.tabBar.background(.bar).ignoresSafeArea(edges: .bottom))
        case .floating:
            row.padding(5)
                .surface(theme.glass, theme.tile, in: Capsule())
                .overlay { Capsule().strokeBorder(theme.text.opacity(0.1), lineWidth: 0.5) }
                .padding(.horizontal, 28).padding(.bottom, 4)
        case .metal:
            row.padding(.horizontal, 6).padding(.vertical, 4)
                .background {
                    LinearGradient(colors: [theme.tile.under(.white, theme.scheme == .dark ? 0.12 : 0.6), theme.tile.under(.black, theme.scheme == .dark ? 0.25 : 0.12)],
                                   startPoint: .top, endPoint: .bottom)
                        .ignoresSafeArea(edges: .bottom)
                }
                .overlay(alignment: .top) { theme.dim.opacity(0.5).frame(height: 0.5) }
        case .words:
            row.background(theme.foot.ignoresSafeArea(edges: .bottom))
                .overlay(alignment: .top) { theme.text.frame(height: 3) }
        }
    }

    private var row: some View {
        HStack(spacing: theme.bar == .words ? 0 : 8) {
            ForEach(RootTab.allCases, id: \.self) { item in
                Button {
                    if tab == item { again(item) } else { tab = item }
                } label: {
                    face(item, on: tab == item)
                        .contentShape(Rectangle())
                        .animation(.spring(duration: 0.25), value: tab)
                }
                .buttonStyle(CleanTapStyle(pressedOpacity: 1))
                .accessibilityLabel(item.rawValue)
                .accessibilityIdentifier("tab-\(item.rawValue)")
                .accessibilityAddTraits(tab == item ? .isSelected : [])
            }
        }
    }

    @ViewBuilder private func face(_ item: RootTab, on: Bool) -> some View {
        let icon = Image(systemName: theme.outlineIcons && !on ? item.symbol.replacingOccurrences(of: ".fill", with: "") : item.symbol)
        let words = Text(item.rawValue).font(.system(size: 10, weight: .medium))
        switch theme.bar {
        case .labels:
            VStack(spacing: 2) {
                icon.font(.system(size: 22, weight: theme.outlineIcons ? .light : .regular))
                words
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .foregroundStyle(on ? theme.text : theme.dim)
            .scaleEffect(on ? 1 : 0.94)
        case .floating:
            VStack(spacing: 1) { icon.font(.system(size: 19)); words }
                .frame(maxWidth: .infinity, minHeight: 46)
                .foregroundStyle(on ? theme.switchOn : theme.text)
                .background(theme.text.opacity(on ? 0.1 : 0), in: Capsule())
        case .metal:
            VStack(spacing: 1) { icon.font(.system(size: 18)); words }
                .frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(on ? theme.switchOn : theme.text.opacity(0.8))
                .background {
                    // Pressed in: darker, with a shade along its top edge.
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(LinearGradient(colors: [.black.opacity(0.28), .black.opacity(0.1)], startPoint: .top, endPoint: .bottom))
                        .opacity(on ? 1 : 0)
                }
        case .words:
            Text(item.rawValue).font(.system(size: 15, weight: .heavy))
                .frame(maxWidth: .infinity, minHeight: 48)
                .foregroundStyle(on ? theme.background : theme.text)
                .background(on ? theme.text : .clear)
        }
    }
}

struct MiniPlayer: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var api: SpotifyAPI
    @EnvironmentObject private var auth: SpotifyAuth
    let open: () -> Void
    /// Drawn together with the tabs: the cover, the song and play. The rest
    /// comes back with the whole bar, so the title has room to be read.
    var small = false
    private var ink: Color { theme.miniInk }
    /// The theme itself while the small player is on a pale cover's paper.
    @Environment(\.themeBelow) private var below
    @State private var showSpeed = false
    @State private var showBubble = false
    @State private var showDevices = false
    /// Whether the song is in Liked Songs; nil until known.
    @ObservedObject private var likes = LikedCache.shared
    private var liked: Bool? { auth.connected ? model.nowLiked : nil }
    /// How far the mini player is dragged sideways: past a little, it shows
    /// the song a swipe would change to.
    @State private var peek: CGFloat = 0
    @State private var slide = TitleSlide()
    @GestureState private var touched = false
    private var offSpeed: Bool { abs(model.speed - 1) > 0.001 }
    private var peeked: Track? { abs(peek) > 30 ? model.beside(next: peek < 0) : nil }

    var body: some View {
        // `pillMini`: a pill with the play button in a ring of progress, and
        // no cover. Otherwise a card with the cover and a line under it.
        let band = theme.coverEdges && !small, pill = theme.pillMini, lit = theme.litRoom, marked = theme.playButton == .mark || lit, skips = theme.chrome == .handset && !marked
        let shape = RoundedRectangle(cornerRadius: theme.oneShape && !pill ? theme.coverRadius : pill || theme.bar == .floating ? 30 : band ? 0 : theme.glass || marked ? 16 : theme.bar == .words ? 0 : 8, style: .continuous)
        HStack(spacing: 10) {
            if pill { ringPlay } else {
            Cover(url: peeked?.cover ?? model.coverUrl, radius: band ? 0 : marked ? 9 : 4).frame(width: marked ? 44 : 40, height: marked ? 44 : 40)
                .offset(x: peek * 0.25)
                .accessibilityIdentifier(peeked == nil ? "miniCover" : "miniPeekCover")
            }
            LapsTogether { VStack(alignment: .leading, spacing: 1) {
                Marquee(text: model.title, font: .footnote.weight(.semibold), laps: theme.titleLaps)
                if model.mirroring, let e = model.elsewhere {
                    Label(e.device, systemImage: "desktopcomputer")
                        .font(.caption.weight(.semibold)).foregroundStyle(theme.switchOn).lineLimit(1)
                        .labelStyle(.titleAndIcon)
                        .accessibilityLabel("Playing on \(e.device)")
                        .accessibilityIdentifier("miniElsewhere")
                } else if !small, theme.coverEdges || lit, let device = model.outputDevice {
                    // Who sings stays; where it plays is the picture before it.
                    HStack(spacing: 5) {
                        Image(systemName: device.icon).accessibilityLabel("Playing on \(device.name)")
                        Text(model.artist)
                    }
                    .font(.caption).foregroundStyle(ink.opacity(0.85)).lineLimit(1)
                } else if !small, let device = model.outputDevice {
                    // Like Spotify: the device in green instead of the artist.
                    Label(device.name, systemImage: device.icon)
                        // On the cover's colour, small letters in its other one are hard to read.
                        .font(.caption.weight(.semibold)).foregroundStyle(marked ? ink.opacity(0.85) : theme.switchOn).lineLimit(1)
                        .labelStyle(.titleAndIcon)
                        .accessibilityLabel("Playing on \(device.name)")
                } else if theme.titleLaps {
                    // Goes round along with the title.
                    Marquee(text: model.artist, font: .caption, laps: true).foregroundStyle(ink.opacity(0.72))
                } else {
                    Text(model.artist).font(.caption).foregroundStyle(ink.opacity(0.72)).lineLimit(1)
                }
            } }
            .frame(maxWidth: .infinity, alignment: .leading)
            .modifier(SlidingNames(slide: slide) { track in
                VStack(alignment: .leading, spacing: 1) {
                    Text(track.name).font(.footnote.weight(.semibold)).lineLimit(1).fixedSize()
                    Text(track.artists).font(.caption).foregroundStyle(ink.opacity(0.72)).lineLimit(1).fixedSize()
                }
            })
            if pill, !small {
                Button { Haptics.tick(); showDevices = true } label: {
                    Image(systemName: model.outputDevice?.icon ?? ThisDevice.icon).font(.body)
                        .foregroundStyle(model.outputDevice == nil ? ink : theme.switchOn).hitTarget()
                }
                .buttonStyle(CleanTapStyle(pressedOpacity: 1))
                .accessibilityLabel("Choose where to play").accessibilityIdentifier("miniDevices")
            }
            if auth.connected, !small, !marked {
                // As Spotify's mini player: saves to Liked Songs and opens
                // "Save in", where the song's playlists are ticked.
                Button { Task { await save() } } label: {
                    LikeIcon(liked: liked, mark: theme.mark)
                        .font(.title3)
                        .foregroundStyle(liked == true ? theme.switchOn : ink)
                        .hitTarget()
                }
                .buttonStyle(CleanTapStyle(pressedOpacity: 1))
                .accessibilityLabel(LikeIcon.label(liked, saved: "Saved. Change where it's saved", unsaved: "Save"))
                .accessibilityIdentifier("miniSave")
            }
            // On the pill and beside Next only when it isn't the usual speed: there is less room.
            if !small, (!model.mirroring && !(pill || skips || marked)) || offSpeed || showBubble { SpeedOpener(open: $showBubble, id: "miniSpeed", more: { showSpeed = true }) {
                Text(String(format: "%.2f", model.speed).replacingOccurrences(of: #"0$"#, with: "", options: .regularExpression) + "×")
                    .font(.caption.weight(.bold)).monospacedDigit()
                    .lineLimit(1).fixedSize()
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(offSpeed ? theme.switchOn : ink.opacity(0.18), in: Capsule())
                    .foregroundStyle(offSpeed ? theme.switchOn.ink(preferring: .black) : ink)
                    .hitTarget()
            } }
            if !pill { Button { model.togglePause() } label: {
                Group {
                    if marked, !lit { MarkFace(colour: theme.switchOn, pause: model.audible, waits: model.loading, flat: theme.coverEdges) }
                    else if model.loading { ProgressView().tint(ink) } else { Image(systemName: model.audible ? "pause.fill" : "play.fill").font(.title3) }
                }
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(CleanTapStyle(pressedOpacity: 1))
            .accessibilityLabel(model.audible ? "Pause" : "Play").accessibilityIdentifier("miniPlay") }
            if skips, !pill, !small {
                Button { model.next() } label: { Image(systemName: "forward.fill").font(.title3).frame(width: 40, height: 44).contentShape(Rectangle()) }
                    .buttonStyle(CleanTapStyle(pressedOpacity: 1))
                    .disabled(!model.canNext).opacity(model.canNext ? 1 : 0.4)
                    .accessibilityLabel("Next song").accessibilityIdentifier("miniNext")
            }
        }
        .foregroundStyle(ink)
        .padding(.leading, 8).padding(.trailing, 12).padding(.vertical, 8)
        .background { PlayerVisualizer(onMini: true).clipShape(shape) }
        .background { if lit, !theme.glass { CoverLight(url: model.coverUrl, place: .bar).clipShape(shape) } }
        .surface(theme.glass, theme.miniLight ? (theme.coverEdges ? theme.background : theme.tile) : (theme.tintsFromCover && !lit ? markGround ?? model.tint : nil) ?? theme.playerBase,
                 in: shape)
        .overlay(alignment: band ? .top : .bottom) { if !pill { MiniProgress(clock: model.clock, ink: marked && !lit ? theme.switchOn : ink, inset: band ? 0 : marked ? 16 : 8) } }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("miniPlayer")
        .shadow(color: .black.opacity(band ? 0 : theme.miniLight ? 0.2 : 0.45), radius: 10, y: 4)
        .sheet(isPresented: $showSpeed) { SpeedSheet().cleanTaps().overPlayer(below ?? theme) }
        .sheet(isPresented: $showDevices) { DevicesSheet().cleanTaps().environment(\.theme, below ?? theme) }
        .contentShape(Rectangle())
        // A tap only if the finger didn't move: a short sideways swipe (too
        // short to skip) used to open Now Playing.
        .onTapGesture { if !TouchWatch.shared.moved { open() } }
        .gesture(
            DragGesture(minimumDistance: 24)
                .updating($touched) { _, touching, _ in touching = true }
                .onChanged { value in
                    let w = value.translation.width, h = value.translation.height
                    let across = abs(w) > abs(h)
                    peek = across ? w : 0
                    if across { slide.move(w, model: model) } else { slide.letGo() }
                }
                .onEnded { value in
                    let w = value.translation.width, h = value.translation.height
                    let across = abs(w) > abs(h)
                    let goes = across && TitleSlide.way(across: w, thrown: value.predictedEndTranslation.width) != .stay
                    // The cover it peeked at stays until the song is there.
                    if goes { DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { peek = 0 } } else { withAnimation(.spring(duration: 0.25)) { peek = 0 } }
                    if across { slide.end(w, thrown: value.predictedEndTranslation.width, model: model) } else { slide.letGo() }
                    if !across, h < -40 { open() }
                }
        )
        // iOS took the touch over.
        .onChange(of: touched) { _, on in if !on, !slide.busy { slide.letGo(); withAnimation(.spring(duration: 0.25)) { peek = 0 } } }
    }

    /// The same colour the player opens in.
    private var markGround: Color? {
        guard theme.playButton == .mark, let colour = theme.ground(of: .shared) else { return nil }
        if theme.coverEdges { return Color(uiColor: CoverTint.shared.edge ?? CalmColours.plain(colour)) }
        return Color(uiColor: CalmColours.ground(colour, rich: true).top)
    }

    private var ringPlay: some View {
        Button { model.togglePause() } label: {
            ZStack {
                MiniRing(clock: model.clock, ink: ink)
                if model.loading { ProgressView().tint(ink) }
                else { Image(systemName: model.audible ? "pause.fill" : "play.fill").font(.body.weight(.semibold)) }
            }
            .frame(width: 44, height: 44)
            .contentShape(Circle())
        }
        .buttonStyle(CleanTapStyle(pressedOpacity: 1))
        .accessibilityLabel(model.audible ? "Pause" : "Play").accessibilityIdentifier("miniPlay")
    }
}

/// How far the song is, as a ring round the pill's play button.
private struct MiniRing: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @ObservedObject var clock: PlaybackClock
    let ink: Color
    var body: some View {
        Circle().stroke(ink.opacity(0.22), lineWidth: 3)
            .overlay {
                Circle().trim(from: 0, to: model.durationMs > 0 ? min(1, max(0, clock.ms / model.durationMs)) : 0)
                    .stroke(theme.switchOn, style: StrokeStyle(lineWidth: 3, lineCap: .round)).rotationEffect(.degrees(-90))
            }
            .padding(2)
    }
}

struct MiniProgress: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var clock: PlaybackClock
    let ink: Color
    /// Clear of the card's round corners.
    var inset: CGFloat = 8
    var body: some View {
        GeometryReader { geo in
            let fraction = model.durationMs > 0 ? min(1, max(0, clock.ms / model.durationMs)) : 0
            ZStack(alignment: .leading) {
                // While a song loads, the whole line shows and a glow sweeps along it.
                if model.loading {
                    Capsule().fill(ink.opacity(0.2)).frame(height: 2)
                        .overlay { LoadingSweep(active: true).clipShape(Capsule()) }
                }
                Capsule().fill(ink).frame(width: geo.size.width * fraction, height: 2)
            }
        }
        .frame(height: 2).padding(.horizontal, inset)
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

private struct GrowingEnvironment: EnvironmentKey {
    static let defaultValue: Namespace.ID? = nil
}

private struct TabShownEnvironment: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    /// Where Now Playing grows from; nil when it slides up.
    var growing: Namespace.ID? {
        get { self[GrowingEnvironment.self] }
        set { self[GrowingEnvironment.self] = newValue }
    }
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
    /// Saves to Liked Songs if it isn't there yet, then opens "Save in".
    func save() async {
        guard let track = model.nowTrack else { return }
        Haptics.success()
        if liked != true {
            do { try await api.setLiked(track.uri, true) }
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
    @Environment(\.testing) private var testing
    @State private var path = NavigationPath()
    let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        NavigationStack(path: $path) { content }
            .onChange(of: path.count) { Keyboard.hide() }
            .onChange(of: model.openItem) { _, item in
                guard shown, testing == TestMode.shared.on, let item else { return }
                path.append(item)
                model.openItem = nil
            }
    }
}
