import AVKit
import SwiftUI

struct NowPlayingView: View {
    @Environment(\.theme) private var theme
    @Environment(\.themeBelow) private var below
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: AppModel
    @State private var showSpeed = false
    /// The small bubble on the speed's number.
    @State private var showBubble = false
    @State private var showQueue = false
    @State private var showDevices = false
    @State private var showActions = false
    /// The song whose "Save in" sheet is open over Now Playing.
    @State private var savingTrack: Track?
    @State private var creditsOf: Track?
    @State private var showArt = false
    @State private var showLyrics = false
    @State private var sharingLyrics = false
    @State private var drag: CGFloat = 0
    /// How far the screen has been pulled down to close.
    @State private var pull: CGFloat = 0
    /// Which way the current touch goes, decided once per touch: sideways skips,
    /// down closes, never both (a skip swipe that drifts down stays a skip).
    @State private var lock: (start: CGPoint, axis: Axis)?
    /// The start of a touch that is working a control (seek bar, ring): the
    /// screen's own swipes leave it alone.
    @State private var blocked: CGPoint?
    /// The page is scrolled down toward the Lyrics card: pulling down then
    /// scrolls back up instead of closing.
    @State private var scrolledDown = false
    /// How much of the Lyrics card shows at the bottom before scrolling.
    static let lyricsPeek: CGFloat = 64
    /// The names on their way to another song's; not watched here.
    @State private var slide = TitleSlide()
    /// True while the cover is sliding to the next song.
    @State private var skipping = false
    @State private var closing = false
    /// Reset by SwiftUI when a touch ends or is cancelled, so nothing stays half-moved.
    @GestureState private var coverTouch = false
    @GestureState private var pullTouch = false
    @ObservedObject private var control = ControlDrag.state
    @Environment(\.previewing) private var previewing
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var canvas = CanvasStore.shared
    @AppStorage(CanvasStore.onKey) private var canvasOn = true
    /// The video or the cover, for songs that have both; remembered.
    @AppStorage("canvasShown") private var canvasShown = true
    /// Tapping the video hides the controls; tapping again brings them back.
    @State private var bare = false
    @AppStorage(CanvasRest.key) private var restAfter = CanvasRest.usual
    /// On a wide screen the video stands beside the controls: they stay.
    @State private var wideNow = false
    /// The app's own themes too have pages of their own on their side.
    @AppStorage(SideLook.key) private var sideLooks = false
    private var sideLook: SideLook {
        let look = SideLook.of(theme, own: sideLooks)
        return look.needsCover && video != nil ? .split : look
    }
    /// The other songs on the shelf, while you look through them.
    @State private var looking: ShelfSong?
    /// A phone on its side: `sidePage`.
    @State private var sideNow = false
    /// The queue or the lyrics in the cover's place: what is there, whether
    /// it's up, and the cover on its way between its two places.
    @State private var inside: InsidePage?
    @State private var insideUp = false
    @State private var coverFlying = false
    @State private var insideTurn = 0
    /// Not watched here: only the list redraws while it's scrolled.
    @State private var insideScroll = QueueScroll()
    @State private var shown = PlayerPage()
    private var opensInside: Bool { (sideNow || QueueInside.fits(theme) && !wideNow) && !previewing }
    private var insideWanted: InsidePage? { opensInside ? (showLyrics ? .lyrics : showQueue ? .queue : nil) : nil }
    /// The smallest iPhones (SE): less air around the title and controls, so
    /// the cover keeps its size.
    @State private var short = false

    /// This song's Canvas, when there is one to show.
    private var canvasFile: URL? {
        if testing, test.canvas != .song { return test.canvas == .sample ? test.sampleVideo : nil }
        return canvasOn ? canvas.file(for: model.uri) : nil
    }
    private var video: URL? { showsCanvas ? canvasFile : nil }
    /// The same where it fills the page: on its side it has the cover's place.
    private var behind: URL? { sideNow ? nil : video }
    /// A theme test leaves the choice remembered alone.
    private var showsCanvas: Bool { testing ? !test.cover : canvasShown }
    @Environment(\.testing) private var testing
    @ObservedObject private var test = TestMode.shared
    /// How this theme shows the Canvas; nil with none to show, and on the
    /// Disc, whose disc keeps its place over the video.
    private var canvasLook: CanvasLook? { behind == nil || theme.layout == .disc ? nil : theme.canvasLook }
    private var videoRate: Float {
        guard model.audible, !model.loading, scenePhase == .active else { return 0 }
        return model.mirroring ? 1 : CanvasStore.rate(speed: model.speed)
    }
    @ObservedObject private var likes = LikedCache.shared
    private var liked: Bool? { auth.connected || model.uri == AppModel.sampleUri ? model.nowLiked : nil }
    @EnvironmentObject private var api: SpotifyAPI
    @EnvironmentObject private var auth: SpotifyAuth

    /// White on the dark player; a theme's own words where the player is as
    /// light as its pages (never over a Canvas).
    private var light: Bool { theme.lightPlaying && behind == nil }
    private var ink: Color { light ? theme.text : .white }
    /// The calm player: the cover's average colour, not over a Canvas.
    private var calm: Bool { (theme.calmPlayer || theme.coverEdges || theme.litRoom) && behind == nil && theme.layout != .fullArt }
    @ObservedObject private var coverTint = CoverTint.shared
    @AppStorage(VisualizerStyle.key) private var visualizerChoice: String?
    /// The quieter words and lines.
    private var softInk: Color {
        guard calm else { return ink }
        if light {
            let c = CalmColours.parts(UIColor(theme.switchOn))
            return Color(uiColor: CalmColours.deep(c.hue, c.strong, on: UIColor(theme.background), clear: 4.8))
        }
        return Color(uiColor: theme.coverEdges ? CalmColours.lit(UIColor(theme.switchOn)) : CalmColours.words(theme.ground(of: coverTint) ?? .white))
    }
    /// The cover from edge to edge, up behind the clock. Not over a Canvas, nor beside the controls.
    private var toEdges: Bool { theme.coverEdges && theme.layout == .classic && !theme.noCover && theme.coverPlace == nil && theme.titleSpot == .belowCover && video == nil && !wideNow }
    @State private var pageTop: CGFloat = 0
    @State private var pageWide: CGFloat = 390
    /// Under a whole cover there's room for a line more: on the largest phones.
    @State private var roomy = false
    /// The clock and the handle lie over it only on a small phone, which has no
    /// Dynamic Island and no room to spare; elsewhere it starts under them.
    private var overCover: CGFloat { underClock ? pageTop + (handset ? 36 : 48) : 0 }
    /// By the clock's room, not the page's height: a short preview of a phone with an Island has one too.
    private var underClock: Bool { short && pageTop < 40 }
    /// The title's: white over the cover and on the black strips.
    private var titleInk: Color {
        if theme.titleTags || theme.titleSpot == .onCover && !theme.noCover { return .white }
        return theme.colouredTitle && behind == nil ? theme.text : ink
    }

    /// The direction of this touch, fixed by its first clear movement.
    private func axis(for value: DragGesture.Value) -> Axis? {
        if blocked == value.startLocation { return nil }
        if ControlDrag.active { blocked = value.startLocation; return nil }
        if ControlDrag.asking { return nil }
        if let lock, lock.start == value.startLocation { return lock.axis }
        let picked: Axis = abs(value.translation.width) > abs(value.translation.height) ? .horizontal : .vertical
        lock = (value.startLocation, picked)
        return picked
    }

    // In steps: as one expression it was more than the compiler takes in.
    var body: some View {
        pulledPage
        .onChange(of: insideWanted) { _, page in turnInside(to: page) }
        .modifier(HoldsStill(scroll: insideScroll, page: inside, side: sideNow))
        .overlay(alignment: .top) {
            if let text = model.toast ?? model.loadNote, !previewing {
                ToastLabel(text: text, icon: model.toast == nil ? "hourglass" : model.toastIcon).font(.footnote.weight(.semibold))
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(.regularMaterial, in: Capsule())
                    .padding(.top, 60).transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: model.toast ?? model.loadNote)
        // Sheets over the dark Now Playing use dark colours (white text) even
        // on a light theme; reading the light theme's dark text there made
        // rows look disabled.
        .sheet(isPresented: $showSpeed) { SpeedSheet().cleanTaps().sheetOnItsSide().overPlayer(below ?? theme) }
        // This phone's outputs and your Spotify devices, in one list.
        .sheet(isPresented: $showDevices) { DevicesSheet().cleanTaps().sheetOnItsSide().overPlayer(below ?? theme) }
        .sheet(isPresented: Binding(get: { showQueue && !opensInside }, set: { if $0 || !sideNow { showQueue = $0 } })) { QueueView().cleanTaps().roomySheet().tellsTurn(turned).overPlayer(below ?? theme) }
        .fullScreenCover(isPresented: $showArt) {
            ArtViewer(url: model.coverUrl, goToAlbum: currentTrack?.albumId == nil ? nil : { goToAlbum() })
        }
        .sheet(item: $savingTrack) { track in
            SaveInSheet(track: track).cleanTaps().sheetOnItsSide().roomySheet().overPlayer(below ?? theme)
        }
        .sheet(item: $creditsOf) { track in
            CreditsView(track: track) { artist in showGo { model.openItem = artist } }.cleanTaps().sheetOnItsSide().roomySheet().overPlayer(below ?? theme)
        }
        .sheet(isPresented: $showActions) {
            if let track = currentTrack {
                SongActionsSheet(track: track, coverUrl: model.coverUrl, actions: songActions(track))
                    .cleanTaps().sheetOnItsSide().overPlayer(below ?? theme)
            }
        }
        .fullScreenCover(isPresented: Binding(get: { showLyrics && !opensInside }, set: { if $0 || !sideNow { showLyrics = $0 } })) { LyricsView().cleanTaps().tellsTurn(turned) }
        .sheet(isPresented: $sharingLyrics) {
            LyricsShareView(lines: LyricsStore.shared.lines, current: LyricsStore.shared.current(at: model.clock.ms), base: (theme.tintsFromCover ? model.tint : nil) ?? theme.playerBase)
                .cleanTaps().sheetOnItsSide().overPlayer(below ?? theme)
        }
    }

    /// Turned with the words or the queue over it: they go on in the page. (iOS
    /// says they closed; that isn't you closing them.)
    private func turned() { sideNow = true; wideNow = true }

    /// A pull that should close a growing player, and iOS isn't closing it.
    private func leftByIOS(_ value: DragGesture.Value) -> Bool {
        guard Growing.on(theme), !sideNow, !previewing, !scrolledDown, shown.beganAtTop(value.startLocation, now: false),
              PullDown.closes(value), !shown.moving else { return false }
        // Over a list only from its top, and never while its words are scrolled.
        return inside == nil || value.startLocation.y < insideScroll.top || inside == .queue && insideScroll.stretched > 16
    }

    /// Every way out: the app stands up again with it.
    private func leave() {
        if !previewing { Turning.closing() }
        dismiss()
    }

    /// The cover flies to its small place and back; everything under it stays.
    private func turnInside(to page: InsidePage?) {
        insideTurn += 1
        let turn = insideTurn, open = page != nil
        if inside != nil, insideUp, let page {
            withAnimation(.easeInOut(duration: 0.25)) { inside = page }
            return
        }
        coverFlying = true
        if let page { inside = page }
        // The next frame: it has to be there, still big, before it can move.
        DispatchQueue.main.async {
            withAnimation(.smooth(duration: 0.38)) { insideUp = open }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.44) {
            guard turn == insideTurn else { return }
            coverFlying = false
            if !open { inside = nil }
        }
    }

    private func closeInside() { showQueue = false; showLyrics = false }
    private func toggleQueue() { if opensInside { showLyrics = false; showQueue.toggle() } else { showQueue = true } }
    private func toggleLyrics() { if opensInside { showQueue = false; showLyrics.toggle() } else { showLyrics = true } }

    /// The plain cover flies; any other picture only fades.
    private var coverFlies: Bool {
        video == nil && theme.layout == .classic && !theme.noCover && theme.coverPlace == nil && !(model.mirroring && inside == .queue)
    }

    private func insidePage(_ page: InsidePage, _ places: [PlayerPlaces.Part: Anchor<CGRect>]) -> some View {
        Boxed {
            QueueInside(page: page, places: places,
                        parts: QueueParts(scroll: insideScroll, ink: ink, soft: softInk, coverComes: coverFlying && coverFlies,
                                          pulled: handset ? leave : nil,
                                          like: AnyView(likeButton), more: AnyView(nativeMenu), close: closeInside),
                        on: insideUp, flies: coverFlies,
                        toEdges: toEdges,
                        coverInsets: toEdges ? EdgeInsets(top: -overCover, leading: 0, bottom: 0, trailing: 0) : EdgeInsets(top: short ? 4 : 20, leading: 24, bottom: theme.reflection ? (short ? 18 : 30) : 0, trailing: 24))
        }
        .background { if video != nil { Color.black.opacity(insideUp ? 0.55 : 0).ignoresSafeArea().allowsHitTesting(false) } }
        .cleanTaps(ownMessages: true).environment(\.theme, darkTheme)
    }

    /// The page over its background, following a pull down.
    private var pulledPage: some View {
        page
        .background { ground }
        .background(floor.ignoresSafeArea())
        // Now Playing is dark like Spotify's (white text, light status bar),
        // whatever the phone's setting; light only on a theme that asks for it.
        .preferredColorScheme(previewing ? nil : light ? .light : .dark)
        // The "…" menu's icons are in it: a light theme's dark text on a dark menu.
        .tint(light ? theme.text : darkTheme.text)
        .preference(key: PlaysVideo.self, value: behind != nil)
        // The rounded corners while pulling down; the mask reaches the top edge so
        // the background stays behind the status bar and Dynamic Island.
        .mask { RoundedRectangle(cornerRadius: pull > 0 ? 28 : 0, style: .continuous).ignoresSafeArea() }
        // While pulled down, the app shows behind, not a white page.
        .modifier(ClearBehind(on: !previewing && !Growing.on(theme)))
        .background { PlayerPageMark(page: shown).allowsHitTesting(false).accessibilityHidden(true) }
        .offset(y: pull)
        .simultaneousGesture(
            // The screen follows your finger down, and closes if you pull far enough.
            DragGesture(minimumDistance: 20, coordinateSpace: .global)
                .updating($pullTouch) { _, touching, _ in touching = true }
                .onChanged { value in
                    // Growing themes: iOS shrinks the page after the finger itself.
                    let top = shown.beganAtTop(value.startLocation, now: !scrolledDown && (inside != .queue || insideScroll.atTop))
                    guard !Growing.on(theme) || sideNow, axis(for: value) == .vertical, top, !scrolledDown,
                          inside == nil || value.startLocation.y < insideScroll.top || sideNow && value.startLocation.x < insideScroll.left else { return }
                    pull = max(0, value.translation.height)
                }
                .onEnded { value in
                    guard axis(for: value) == .vertical else {
                        withAnimation(.spring(duration: 0.3)) { pull = 0 }
                        return
                    }
                    if PullDown.closes(value, pulled: pull) {
                        closing = true
                        leave()
                    } else if leftByIOS(value) {
                        leave()
                    } else {
                        withAnimation(.spring(duration: 0.3)) { pull = 0 }
                    }
                }
        )
        // A touch that ended or was cancelled without its own end (iOS took it
        // over): put the cover and the screen back where they belong.
        .onChange(of: coverTouch || pullTouch) { _, touching in
            guard !touching else { return }
            slide.letGo()
            if !skipping, drag != 0 { withAnimation(.spring(duration: 0.3)) { drag = 0 } }
            if pull != 0, !closing { withAnimation(.spring(duration: 0.3)) { pull = 0 } }
        }
    }

    /// Everything on the page, and the Canvas right behind it.
    private var page: some View {
        arranged
        .foregroundStyle(ink)
        .environment(\.playerInk, softInk)
        // Not over a Canvas: the video is the picture then.
        .overlay { if video == nil, inside == nil, !sideNow { LayerArt(look: theme, place: .overPlayer).ignoresSafeArea().environment(\.songNames, SongNames(title: model.title, artist: model.artist)) } }
        .overlayPreferenceValue(PlayerPlaces.self) { places in if let inside, !sideNow { insidePage(inside, places) } }
        .overlay { if theme.grain { Grain(wear: theme.wear) } }
        .background {
            ZStack {
                Color.clear
                videoBackdrop
            }
            .animation(.easeInOut(duration: 0.4), value: canvasFile)
            .task(id: "\(model.uri) \(canvasOn) \(model.signedInAs != nil)") {
                if canvasOn { await canvas.load(model: model) }
            }
            // The Lyrics card gets the words; a theme without the card still
            // shows the line being sung.
            .task(id: "\(model.uri) \(handset || quiet || theme.tapsArt) \(theme.liveLyric) \(video != nil)") {
                if handset || quiet || theme.tapsArt, theme.liveLyric || video != nil { await LyricsStore.shared.load(model: model) }
            }
            // Left alone, only the top bar and one row at the bottom stay, as in
            // Spotify; the next song keeps it that way when it has a video too.
            .onChange(of: video) { _, now in if now == nil { bare = false } }
            .modifier(TestIdle(bare: $bare, hasVideo: video != nil, never: wideNow || theme.layout == .disc))
            .task(id: "\(video?.path ?? "") \(restAfter)") {
                guard video != nil, !previewing, theme.layout != .disc else { return }
                let since = Date()
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(0.5))
                    guard !Task.isCancelled else { return }
                    let quiet = CanvasRest.isDue(alone: Date().timeIntervalSince(max(since, TouchWatch.shared.lastTouch)), after: restAfter)
                    if quiet, !bare, !wideNow, model.playing, !scrolledDown, !showSpeed, !showBubble, !showQueue, inside == nil, !showDevices, !showActions, !showLyrics, !showArt,
                       savingTrack == nil, creditsOf == nil, !UIAccessibility.isVoiceOverRunning {
                        withAnimation(.easeInOut(duration: 0.5)) { bare = true }
                    }
                }
            }
        }
        // Set out for an upright page: on its side they'd lie over the words.
        .background { if !sideNow, video == nil, theme.sideLook.hasPaper { SidePaper(look: theme.sideLook, theme: theme).ignoresSafeArea() } }
        .background { OpenMark(name: sideNow ? "player on its side" : "player, \(theme.layout.rawValue)").id(sideNow) }
        .background { if !sideNow { LayerArt(look: theme, place: .behindPlayer).ignoresSafeArea().environment(\.songNames, SongNames(title: model.title, artist: model.artist)) } }
    }

    /// The theme's own background.
    private var ground: some View { Boxed { groundParts } }
    @ViewBuilder private var groundParts: some View {
        let faded = theme.fadeTo != nil && !theme.tintsFromCover && (light || theme.scheme == .dark)
        let base = faded ? theme.background : light ? theme.background.under(theme.tile, 0.6) : (theme.tintsFromCover ? model.tint : nil) ?? theme.playerBase
        if calm {
            CalmBackground().ignoresSafeArea()
        } else if theme.artBlur && theme.layout != .fullArt || sideNow && theme.layout == .fullArt {
            BlurredArtBackground(url: model.coverUrl, floor: floor).ignoresSafeArea()
        } else if theme.layout == .fullArt && theme.chrome == .uploadPage {
            // The art in a rounded card, a little in from the edges.
            DriftingArt(clock: model.clock, url: model.coverUrl, floor: floor, on: theme.artDrift, durationMs: model.durationMs, fills: tapsArt)
                .overlay { Color.black.opacity(showsTransport ? 0.4 : 0).animation(.easeInOut(duration: 0.2), value: showsTransport) }
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .neighborCover(drag: drag, gap: 12, radius: 18, fill: true)
                .padding(6).padding(.bottom, tapsArt ? Self.uploadRowHeight : 0)
                .offset(x: drag)
                .background(floor.ignoresSafeArea())
        } else if theme.layout == .fullArt {
            DriftingArt(clock: model.clock, url: model.coverUrl, floor: floor, on: theme.artDrift, durationMs: model.durationMs)
                .neighborCover(drag: drag, gap: 0, radius: 0, fill: true)
                .offset(x: drag)
                .ignoresSafeArea()
        } else if let image = theme.ownPicture {
            PhotoBehind(look: theme, image: image, base: floor).ignoresSafeArea()
        } else {
            LinearGradient(colors: [base, floor], startPoint: .top, endPoint: .init(x: 0.5, y: faded ? 1 : 0.8))
                .ignoresSafeArea()
        }
    }

    /// The cover, the title and the controls: under each other, or side by side.
    private var arranged: some View {
        GeometryReader { geo in
            // Sideways or on a wide screen (iPad, an unfolded phone), the cover
            // sits beside the controls instead of above them. AnyLayout keeps
            // the same views, so turning mid-song doesn't reload anything.
            let side = SidePlaces.fits(geo.size), wide = side || CanvasBackdrop.isWide(geo.size)
            let layout = wide ? AnyLayout(HStackLayout(alignment: .center, spacing: 8)) : AnyLayout(VStackLayout(spacing: 0))
            if side {
                sidePage(SidePlaces(size: geo.size, insets: geo.safeAreaInsets))
            } else if wide {
                VStack(spacing: 0) {
                    topBar
                    layout {
                        coverArea(wide: true).frame(maxHeight: geo.size.height - 120)
                        VStack(spacing: 0) {
                            lowerStack(wide: true).background { visualizer }
                            Spacer(minLength: 8)
                            LyricsPreview(clock: model.clock) { showLyrics = true }
                                .padding(.horizontal, 12).padding(.bottom, 12)
                        }
                        .frame(maxWidth: 520)
                    }
                }
            } else {
                // Upright, as Spotify: the player fills the screen with a big
                // cover, and the Lyrics card only peeks at the bottom; scroll
                // down to it.
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 0) {
                        VStack(spacing: 0) {
                            // Over what follows: its lower buttons hang down into it.
                            topBar.playerPlace(.bar).background { if canvasLook == .slab { CanvasSlab(ruleOnTop: false).padding(.top, -400) } }.zIndex(1)
                            // Upload-page themes put the title at the top, over
                            // the art; there it stays over a Canvas left alone.
                            if theme.titleSpot == .top {
                                titleRow.modifier(Faded(on: canvasLook == .card ? .constant(false) : $bare)).modifier(GivesWay(away: insideUp))
                            }
                            coverArea(wide: false)
                                .playerPlace(.cover)
                                // Flying, it's drawn over the page; else it fades like the title.
                                .opacity(inside != nil && coverFlies ? 0 : insideUp ? 0 : 1)
                                .allowsHitTesting(inside == nil).accessibilityHidden(inside != nil)
                                .overlay(alignment: .bottom) { if theme.titleSpot == .onCover { titleOnCover.modifier(GivesWay(away: insideUp)) } }
                                // Sized first, from what the title and controls leave.
                                .layoutPriority(1)
                            lowerStack(wide: false).background { visualizer.opacity(insideUp ? 0 : 1) }.modifier(CanvasGround(look: canvasLook)).modifier(Faded(on: $bare)).modifier(StepsBack(scroll: insideScroll, page: inside))
                            if theme.tapsArt { uploadRow.modifier(Faded(on: $bare)) } else if spread { Color.clear.frame(height: 4) } else { Spacer(minLength: 4) }
                        }
                        .frame(height: max(420, geo.size.height - (theme.tapsArt || handset || quiet ? 0 : Self.lyricsPeek)))
                        // Some themes open the words from a button instead.
                        if !theme.tapsArt, !handset, !quiet { LyricsPreview(clock: model.clock) { showLyrics = true }
                            // Under the panel it lies right on the video.
                            .background(.black.opacity(canvasLook == .panel ? 0.45 : 0), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .padding(.horizontal, 12).padding(.bottom, 24)
                            .accessibilityIdentifier("lyricsCard")
                            .modifier(Faded(on: $bare)) }
                    }
                    .background(GeometryReader { g in
                        Color.clear.preference(key: PlayerScrollKey.self, value: g.frame(in: .named("playerScroll")).minY)
                    })
                }
                // Rolled up, the page ends below the clock, not under it.
                .clipShape(BelowClock(on: scrolledDown))
                .overlay(alignment: .top) { if canvasLook == .slab, scrolledDown { Color.black.frame(height: 200).offset(y: -200).allowsHitTesting(false) } }
                .scrollDisabled(control.on || bare || inside != nil)
                // A page that fits has nothing to scroll: a pull moves the player,
                // not what is in it.
                .scrollBounceBehavior(.basedOnSize)
                .overlay(alignment: .bottom) { if bare { idleRow.transition(.opacity) } }
                .coordinateSpace(name: "playerScroll")
                .onPreferenceChange(PlayerScrollKey.self) { scrolledDown = $0 < -2 }
            }
            Color.clear.allowsHitTesting(false)
                .onChange(of: wide, initial: true) { wideNow = wide; if wide { bare = false } }
                .onChange(of: side, initial: true) { _, now in sideNow = now; showBubble = false; if now { scrolledDown = false } }
                .onChange(of: geo.size.height < 680, initial: true) { _, small in short = small }
                .onChange(of: geo.safeAreaInsets.top, initial: true) { _, top in pageTop = top }
                .onChange(of: geo.size.width, initial: true) { _, across in pageWide = across }
                // The handle's 26, and 327 for the title, the timeline and both rows.
                .onChange(of: geo.size.height - geo.size.width >= 26 + 327 + 60, initial: true) { _, now in roomy = now }
        }
    }

    /// The Canvas over the theme's own background, in the same frame as its art.
    private var videoBackdrop: some View { Boxed { videoBackdropParts } }
    @ViewBuilder private var videoBackdropParts: some View {
        if let video {
            let card = theme.layout == .fullArt && theme.chrome == .uploadPage
            let backdrop = CanvasBackdrop(file: video, rate: videoRate, clock: model.clock, drifts: theme.artDrift, durationMs: model.durationMs, idle: bare,
                                          look: canvasLook ?? .spotify, base: floor)
                .transition(.opacity)
            if card {
                backdrop
                    .overlay { Color.black.opacity(showsTransport ? 0.4 : 0).animation(.easeInOut(duration: 0.2), value: showsTransport) }
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .neighborCover(drag: drag, gap: 12, radius: 18, fill: true)
                    .padding(6).padding(.bottom, tapsArt ? Self.uploadRowHeight : 0).offset(x: drag)
            } else if theme.layout == .disc {
                // The disc itself goes along with the swipe.
                backdrop.ignoresSafeArea()
            } else {
                backdrop.neighborCover(drag: drag, gap: 0, radius: 0, fill: true).offset(x: drag).ignoresSafeArea()
            }
        }
    }

    /// All that stays over a Canvas left alone, in the theme's manner.
    private var idleRow: some View { Boxed { idleRowParts } }
    @ViewBuilder private var idleRowParts: some View {
        CanvasIdle { likeButton.buttonStyle(CleanTapStyle(pressedOpacity: 1)) }
        .contentShape(Rectangle())
        .onTapGesture {
            guard !TouchWatch.shared.moved else { return }
            withAnimation(.easeInOut(duration: 0.25)) { bare = false }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("canvasIdle")
    }

    /// Switches between a song's Canvas and its cover.
    private var canvasSwitch: some View { Boxed { canvasSwitchParts } }
    @ViewBuilder private var canvasSwitchParts: some View {
        if canvasFile != nil {
            Button {
                Haptics.tick()
                withAnimation(.easeInOut(duration: 0.3)) { if testing { test.cover.toggle() } else { canvasShown.toggle() }; bare = false }
            } label: {
                if showsCanvas, theme.layout != .disc {
                    Cover(url: model.coverUrl, radius: 4).frame(width: 46, height: 46)
                } else {
                    Image(systemName: showsCanvas ? "play.rectangle.fill" : "play.rectangle").font(.title3).hitTarget()
                }
            }
            .buttonStyle(CleanTapStyle(pressedOpacity: 0.7))
            .accessibilityLabel(showsCanvas ? "Show the album cover" : "Show the Canvas video")
            .accessibilityIdentifier("canvasSwitch")
        }
    }

    private var topBar: some View { Boxed { topBarParts } }
    @ViewBuilder private var topBarParts: some View {
        if theme.chrome == .uploadPage {
            // Just a round close button at the top right; the title sits
            // under it, over the art.
            HStack {
                Spacer()
                Button { leave() } label: {
                    Image(systemName: "chevron.down").font(.body.weight(.bold))
                        .frame(width: 36, height: 36)
                        .background(Color.black.opacity(0.55), in: Circle())
                        .hitTarget()
                }
                .accessibilityLabel("Close").accessibilityIdentifier("closeNowPlaying")
            }
            .overlay(alignment: .topTrailing) {
                // Where the sound goes, under the close button.
                VStack(spacing: 10) {
                    RoutePicker(showDevices: $showDevices).frame(width: 36, height: 36)
                        .background(Color.black.opacity(0.55), in: Circle())
                    if tapsArt, !model.mirroring { roundSpeed.modifier(Faded(on: $bare)) }
                }
                .offset(y: 46)
            }
            .padding(.horizontal, 14).padding(.top, 8)
        } else if handset {
            // A handle: pull it down, or tap it.
            Button { leave() } label: {
                Capsule().fill(ink.opacity(0.45)).frame(width: 40, height: 5)
                    .frame(maxWidth: .infinity).frame(height: toEdges && !underClock ? 26 : 36)
                    // As easy to hit as where it has more room.
                    .contentShape(Rectangle().inset(by: -6))
            }
            .buttonStyle(CleanTapStyle(pressedOpacity: 1))
            .accessibilityLabel("Close").accessibilityIdentifier("closeNowPlaying")
        } else {
            standardTopBar
        }
    }

    private var standardTopBar: some View { Boxed { standardTopBarParts } }
    @ViewBuilder private var standardTopBarParts: some View {
        HStack {
            Button { leave() } label: { Image(systemName: "chevron.down").font(.title3.weight(.semibold)).frame(width: 44, height: 44) }
                .accessibilityLabel("Close").accessibilityIdentifier("closeNowPlaying")
            Spacer()
            VStack(spacing: 1) {
                // Over a Canvas only the name, as in Spotify.
                if video == nil || model.playingFrom.isEmpty {
                    Text(model.playingFrom.isEmpty ? "NOW PLAYING" : "PLAYING FROM").font(.caption2)
                        // Over a photo or shapes, pale letters were lost.
                        .foregroundStyle(ink.opacity(theme.layers.isEmpty && theme.ownPicture == nil ? 0.7 : 1))
                }
                if !model.playingFrom.isEmpty { Text(model.playingFrom).font(.footnote.weight(.bold)).lineLimit(1) }
            }
            .modifier(ReadableOverStickers(theme: theme, ink: ink, from: 0.02, to: 0.11))
            .contentShape(Rectangle())
            .onTapGesture {
                guard !TouchWatch.shared.moved else { return }
                if let source = model.playingSource, source.kind != .liked { showGo { model.openItem = source } }
            }
            Spacer()
            moreMenu
        }
        .padding(.horizontal, 12).padding(.top, 4)
    }

    private var titleRow: some View { Boxed { LapsTogether { titleRowParts } } }
    @ViewBuilder private var titleRowParts: some View {
        HStack(alignment: .center) {
            if video != nil, theme.layout != .disc { canvasSwitch.padding(.trailing, 4) }
            VStack(alignment: theme.titleSide.stack, spacing: theme.titleTags ? 4 : theme.ruledRow ? 6 : wideTitle ? 8 : 2) {
                Group {
                    // Set big somewhere else on the page; over a Canvas there are no layers.
                    if theme.noTitle, video == nil {
                        Color.clear.frame(height: 1).accessibilityElement().accessibilityLabel(model.title)
                    } else if theme.titleWraps {
                        // Big letters over several lines, as on a poster.
                        Text(model.title).font(theme.title(.title2, .title2)).textCase(theme.titleCase).lineLimit(theme.pictureLit && theme.noCover || theme.layout == .disc ? 2 : 3)
                            // Two over a photo, whose face is right above, and under a record, which three made tiny. Smaller rather than cut off with dots.
                            .minimumScaleFactor(0.45).allowsTightening(true)
                            .multilineTextAlignment(theme.titleSide.text).fixedSize(horizontal: false, vertical: true)
                    } else {
                        Marquee(text: model.title, font: theme.title(.title2, .title2), ticker: theme.titleTicker, laps: theme.titleLaps, hug: theme.titleTags || markFollows,
                                caps: theme.titleCaps, side: theme.titleSide.frame)
                            .overlay(alignment: .trailing) { if markFollows { ExplicitMark(ink: softInk, ground: light ? theme.background : .black.opacity(0.75)).offset(x: 21) } }
                            .padding(.trailing, markFollows ? 21 : 0)
                    }
                }
                    .fontDesign(theme.titleDesign).fontWidth(theme.titleWidth)
                    .tagged(theme.titleTags)
                Button {
                    if let track = currentTrack, track.artistId != nil { showGo { model.goToArtist(track) } }
                } label: {
                    HStack(spacing: 6) {
                        if currentTrack?.explicit == true, !markFollows { ExplicitMark(ink: theme.coverEdges ? softInk : titleInk.opacity(0.72), ground: titleInk == .white ? .black : theme.background) }
                        SongLine(model.artist, font: theme.titleTags ? theme.artist(.subheadline, .subheadline) : theme.artist(.body, .body)).artistNamed(theme)
                            .foregroundStyle(calm && theme.titleSpot != .onCover ? softInk : titleInk.opacity(theme.titleTags ? 0.85 : 0.72))
                    }
                    .tagged(theme.titleTags)
                    .fixedSize(horizontal: theme.titleTags, vertical: false)
                }
                .buttonStyle(CleanTapStyle(pressedOpacity: 1))
                .padding(.trailing, wideTitle ? (canvasFile != nil && video == nil ? 148 : 104) : 0)
                // As much on the left, so the name stays in the middle.
                .padding(.horizontal, middleTitle ? (handset ? 96 : 48) + (canvasFile != nil && video == nil ? 44 : 0) : 0)
                if theme.tapsArt, !model.playingFrom.isEmpty {
                    // Where the music comes from; the top bar has no room for it.
                    Button { if let source = model.playingSource, source.kind != .liked { showGo { model.openItem = source } } } label: {
                        HStack(spacing: 4) {
                            Text("From \(model.playingFrom)").lineLimit(1)
                            if let source = model.playingSource, source.kind != .liked { Image(systemName: "chevron.right").accessibilityHidden(true).font(.caption2.weight(.bold)) }
                        }
                        .font(.caption.weight(.semibold)).tagged(true)
                    }
                    .buttonStyle(CleanTapStyle(pressedOpacity: 1))
                    .accessibilityIdentifier("playingFrom")
                }
            }
            .frame(maxWidth: theme.titleWraps || theme.titleSide != .left ? .infinity : nil, alignment: theme.titleSide.frame)
            .modifier(ReadableOverStickers(theme: theme, ink: titleInk, from: theme.noTitle ? 0.47 : 0.37, to: 0.56))
            .modifier(TitleSlant(theme: theme))
            .frame(maxWidth: .infinity, alignment: theme.titleSide.frame)
            .modifier(SlidingNames(slide: slide, side: theme.titleSide.frame) { track in
                if !theme.noTitle || video != nil {
                    besideNames(track, title: theme.title(.title2, .title2), artist: theme.titleTags ? theme.artist(.subheadline, .subheadline) : theme.artist(.body, .body),
                                spacing: theme.titleTags ? 4 : theme.ruledRow ? 6 : wideTitle ? 8 : 2, ink: titleInk, soft: calm && theme.titleSpot != .onCover ? softInk : titleInk.opacity(theme.titleTags ? 0.85 : 0.72),
                                lines: theme.titleWraps ? 2 : 1)
                }
            })
            .contentShape(Rectangle())
            .simultaneousGesture(namesSwipe)
            if !wideTitle, !middleTitle {
                Spacer(minLength: 8)
                titleButtons
            }
        }
        // Beside the artist, so a long title has the whole width.
        .overlay(alignment: .bottomTrailing) { if wideTitle || middleTitle { HStack(spacing: 4) { titleButtons }.offset(x: 10, y: 11) } }
        .foregroundStyle(titleInk)
        .editorPart(.title, "canvas-title")
        .padding(.horizontal, theme.titleSpot == .top ? 16 : 24).padding(.top, theme.titleSpot == .top ? 6 : short ? 10 : theme.ruledRow ? 11 : 18)
        // Room for the device button under the round close button.
        .padding(.trailing, theme.chrome == .uploadPage ? 44 : 0)
    }

    private var wideTitle: Bool { (theme.coverEdges || theme.ruledRow && theme.titleSide == .left && !theme.titleTags) && theme.titleSpot == .belowCover && handset && !theme.titleWraps }
    /// In the middle of the page, not of what the heart beside it left.
    private var middleTitle: Bool { theme.titleSide == .middle && theme.titleSpot == .belowCover && !theme.titleTags && !theme.noTitle && theme.chrome != .uploadPage && video == nil }
    @ViewBuilder private var titleButtons: some View {
        if video == nil || theme.layout == .disc { canvasSwitch }
        if theme.chrome != .uploadPage { likeButton(theme.titleSpot == .onCover ? titleInk : ink) }
        if handset { moreMenu.background { if !calm { Circle().fill(ink.opacity(0.14)).frame(width: 32, height: 32) } } }
    }

    /// Over the cover's foot; a big cover is shaded there.
    private var titleOnCover: some View { Boxed { titleOnCoverParts } }
    @ViewBuilder private var titleOnCoverParts: some View {
        titleRow.padding(.horizontal, theme.layout == .fullArt || theme.noCover ? 0 : 12).padding(.bottom, 12)
            .shadow(color: .black.opacity(0.7), radius: 6)
            .modifier(Faded(on: $bare))
    }

    /// The calm player has it behind the title, in the cover's colour. With the
    /// cover from edge to edge it stands before the artist: a long title needs the width.
    private var markFollows: Bool {
        calm && !theme.coverEdges && !wideTitle && currentTrack?.explicit == true && theme.titleSpot == .belowCover && theme.titleSide == .left && !theme.titleWraps && !theme.titleTags
    }
    /// The calm player's rows share the room under the cover between them.
    private var spread: Bool { calm && handset && !theme.tapsArt && !wideNow }
    /// Lines go round the play button: what stands over and under it keeps clear of them.
    private var ringed: Bool {
        behind == nil && VisualizerStyle.drawn(VisualizerStyle.chosen(previewing ? nil : visualizerChoice, theme: theme), around: true, theme: theme) == .ring
    }
    /// There the speed stands small between the times, not as a button of its own.
    private var smallSpeed: Bool {
        spread && theme.playButton != .mark && !theme.ruled && !theme.noSeek && !theme.display && ![SeekBarStyle.mirror, .arc].contains(theme.seekBar) && !model.mirroring && model.part?.uri != model.uri
    }

    /// The phone-player frame.
    private var handset: Bool { theme.chrome == .handset }

    /// The song in a pale display: names in the middle, the position under them.
    private var displayPanel: some View { Boxed { displayPanelParts } }
    @ViewBuilder private var displayPanelParts: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Group { if canvasFile != nil { canvasSwitch } else { Color.clear } }.frame(width: 46, height: 46)
                LapsTogether { VStack(spacing: 1) {
                    Marquee(text: model.title, font: theme.title(.headline, .headline, .semibold, grows: false), ticker: theme.titleTicker, laps: theme.titleLaps, hug: true, caps: theme.titleCaps)
                        .fontDesign(theme.titleDesign).fontWidth(theme.titleWidth)
                    Button { if let track = currentTrack, track.artistId != nil { showGo { model.goToArtist(track) } } } label: {
                        HStack(spacing: 5) {
                            if currentTrack?.explicit == true { ExplicitMark(ink: DisplayFace.ink.opacity(0.7), ground: .white) }
                            SongLine(model.artist, font: theme.artist(.subheadline, .subheadline)).artistNamed(theme).opacity(0.75)
                        }
                    }
                    .buttonStyle(CleanTapStyle(pressedOpacity: 1))
                } }
                .frame(maxWidth: .infinity)
                .modifier(SlidingNames(slide: slide, side: .center) { track in
                    besideNames(track, title: theme.title(.headline, .headline, .semibold, grows: false), artist: theme.artist(.subheadline, .subheadline),
                                spacing: 1, ink: DisplayFace.ink, soft: DisplayFace.ink.opacity(0.75))
                })
                .contentShape(Rectangle())
                .simultaneousGesture(namesSwipe)
                likeButton(DisplayFace.ink)
            }
            .editorPart(.title, "canvas-title")
            ScrubBar(clock: model.clock).editorPart(.seek, "canvas-seek").padding(.horizontal, 10)
        }
        .padding(.horizontal, 6).padding(.top, 6)
        .modifier(DisplayFace())
        .padding(.horizontal, 18).padding(.top, short ? 6 : 14)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("songDisplay")
    }

    private var likeButton: some View { likeButton(ink) }

    private func likeButton(_ ink: Color) -> some View {
            Button { Task { await toggleLike() } } label: {
                // Spotify-like themes: a plus that turns into a green tick.
                LikeIcon(liked: liked, mark: theme.mark)
                    .font(.title2)
                    .foregroundStyle(liked == true ? theme.switchOn : ink)
                    .hitTarget()
            }
            .accessibilityLabel(LikeIcon.label(liked, saved: "Remove from Liked Songs", unsaved: "Add to Liked Songs"))
            .accessibilityIdentifier("likeButton")
    }

    private var currentTrack: Track? {
        // The song shown: with the phone as a remote, the other device's.
        model.nowTrack
    }

    private var moreMenu: some View { Boxed { moreMenuParts } }
    @ViewBuilder private var moreMenuParts: some View {
        if theme.menus == .sheet {
            Button { showActions = true } label: {
                Image(systemName: "ellipsis").font(.title3.weight(.semibold)).frame(width: 44, height: 44)
            }
            .accessibilityLabel("More")
            .accessibilityIdentifier("moreButton")
        } else {
            nativeMenu
        }
    }

    /// The "…" actions for the app's own sheet; the same set as the iOS menu.
    private func songActions(_ track: Track) -> SongActions {
        SongActions(
            share: URL(string: "https://open.spotify.com/track/" + (track.uri.split(separator: ":").last.map(String.init) ?? "")),
            addToPlaylist: { showActions = false; DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { savingTrack = track } },
            addToQueue: { showActions = false; model.addToQueue(track) },
            goToQueue: { showActions = false; DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { showQueue = true } },
            goToAlbum: track.albumId == nil ? nil : { showActions = false; showGo { model.goToAlbum(track) } },
            goToArtist: track.artistId == nil ? nil : { showActions = false; showGo { model.goToArtist(track) } },
            close: { showActions = false },
            credits: { showActions = false; DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { creditsOf = track } })
    }

    private var nativeMenu: some View {
        Menu {
            if let track = currentTrack {
                // Like and Share sit side by side at the top, as in Apple's
                // own player menus.
                ControlGroup {
                    Button { Task { await toggleLike() } } label: {
                        Label(liked == true ? "Liked" : "Like", systemImage: theme.mark.symbol(liked == true))
                    }
                    ShareLink(item: URL(string: "https://open.spotify.com/track/" + (track.uri.split(separator: ":").last.map(String.init) ?? ""))!) {
                        Label("Share", systemImage: "square.and.arrow.up")
                    }
                }
                Button { savingTrack = track } label: { Label("Save in playlist…", systemImage: "text.badge.plus") }
                if track.albumId != nil { Button { showGo { model.goToAlbum(track) } } label: { Text("Go to album"); Text(track.album); Image(systemName: "square.stack") } }
                if track.artistId != nil { Button { showGo { model.goToArtist(track) } } label: { Text("Go to artist"); Text(track.artists); Image(systemName: "music.mic") } }
                if let list = model.playingSource, list.kind == .playlist {
                    Button { showGo { model.openItem = list } } label: { Text("Go to playlist"); Text(list.name); Image(systemName: "music.note.list") }
                }
                Button { creditsOf = track } label: { Label("Credits", systemImage: "info.circle") }
                AsideButton(track: track)
            }
            // In the player the queue and the lyrics have no buttons of their own for these.
            if inside == .queue, !model.mirroring {
                Button { insideScroll.asks.send(.save) } label: { Label("Save queue as playlist…", systemImage: "square.and.arrow.down") }
                Button(role: .destructive) { insideScroll.asks.send(.clear) } label: { Label("Clear upcoming", systemImage: "xmark.circle") }
            }
            if inside == .lyrics, !LyricsStore.shared.lines.isEmpty {
                Button { sharingLyrics = true } label: { Label("Share lyrics…", systemImage: "quote.bubble") }
            }
            Menu {
                ForEach([5, 15, 30, 45, 60], id: \.self) { minutes in
                    Button { model.setSleep(minutes: minutes) } label: { Text("\(minutes) minutes"); Text("Stops at \(SleepTimerPage.stops(in: minutes))") }
                }
                Button("End of song") { model.setSleep(minutes: nil, atEndOfSong: true) }
                if model.sleepAt != nil || model.sleepAtEnd {
                    Button("Turn off", role: .destructive) { model.setSleep(minutes: nil) }
                }
            } label: { Label("Sleep timer", systemImage: "moon.zzz") }
        } label: {
            Image(systemName: "ellipsis").font(.title3.weight(.semibold)).frame(width: 44, height: 44)
        }
        .accessibilityLabel("More")
    }

    private func showGo(_ action: @escaping () -> Void) {
        leave()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: action)
    }

    private func showAddTo(_ track: Track) {
        // The sheet lives on the main screen, under this one.
        leave()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { model.addTarget = track }
    }

    private func toggleLike() async {
        guard auth.connected else {
            Haptics.warning()
            model.say("Connect your library in Settings to like songs", icon: "exclamationmark.circle")
            return
        }
        guard let track = model.nowTrack else { return }
        // The check may have failed on a weak signal: ask again first.
        guard let was = await likes.find(track.uri, fromLiked: model.playsFromLiked) else {
            Haptics.warning()
            model.say("Couldn't reach Spotify. Try again in a moment.", icon: "wifi.exclamationmark")
            return
        }
        Haptics.success()
        // Like Spotify: the tap saves to Liked Songs and opens "Save in" at
        // once, Liked Songs ticked, to add it to other playlists too (or
        // untick Liked Songs there). Later taps open the same sheet.
        if !was {
            do { try await api.setLiked(track.uri, true) }
            catch { model.say(AppModel.plain(error), icon: "exclamationmark.circle"); return }
        }
        savingTrack = track
    }

    /// Sideways on the cover skips; see `axis(for:)`.
    private var swipe: some Gesture {
        DragGesture(minimumDistance: 20, coordinateSpace: .global)
        .updating($coverTouch) { _, touching, _ in touching = true }
        .onChanged { value in
            guard axis(for: value) == .horizontal, !skipping else { return }
            // The calm player's cover stands still, as Apple's: the names go.
            if calm { slide.move(value.translation.width, model: model); return }
            drag = value.translation.width
        }
        .onEnded { value in
            if calm, axis(for: value) == .horizontal {
                slide.end(value.translation.width, thrown: value.predictedEndTranslation.width, model: model)
                return
            }
            guard axis(for: value) == .horizontal, !skipping else {
                withAnimation(.spring(duration: 0.3)) { drag = 0 }
                return
            }
            let width = value.translation.width
            let forward = width < -90 || value.predictedEndTranslation.width < -220
            let back = width > 90 || value.predictedEndTranslation.width > 220
            guard forward && model.canNext || back else {
                withAnimation(.spring(duration: 0.3)) { drag = 0 }
                return
            }
            // The cover slides off, the song changes, the next cover slides in.
            let out: CGFloat = forward ? -420 : 420
            skipping = true
            withAnimation(.easeIn(duration: 0.14)) { drag = out }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
                model.swiped(next: forward)
                drag = -out
                withAnimation(.spring(duration: 0.35, bounce: 0.15)) { drag = 0 }
                skipping = false
            }
        }
    }

    /// Sideways on the names skips too, in every theme.
    private var namesSwipe: some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .global)
            .updating($coverTouch) { _, touching, _ in touching = true }
            .onChanged { value in
                guard axis(for: value) == .horizontal, !skipping else { return }
                slide.move(value.translation.width, model: model)
            }
            .onEnded { value in
                guard axis(for: value) == .horizontal else { slide.letGo(); return }
                slide.end(value.translation.width, thrown: value.predictedEndTranslation.width, model: model)
            }
    }

    /// The names of the song a swipe brings, set as the ones they follow.
    private func besideNames(_ track: Track, title: Font, artist: Font, spacing: CGFloat, ink: Color, soft: Color, lines: Int = 1) -> some View {
        let name = Text(theme.titleCaps ? track.name.uppercased() : track.name).font(title)
        let by = Text(track.artists).font(artist).artistNamed(theme).foregroundStyle(soft)
        return VStack(alignment: theme.titleSide.stack, spacing: spacing) {
            Group {
                if lines > 1 {
                    name.textCase(theme.titleCase).lineLimit(lines).minimumScaleFactor(0.45).multilineTextAlignment(theme.titleSide.text)
                } else { name.lineLimit(1).fixedSize() }
            }
            .fontDesign(theme.titleDesign).fontWidth(theme.titleWidth).foregroundStyle(ink).tagged(theme.titleTags)
            by.lineLimit(1).fixedSize().tagged(theme.titleTags)
        }
    }

    /// The cover, in the theme's layout. Full-art draws its cover behind
    /// everything instead, and leaves this space for swiping.
    private func coverArea(wide: Bool) -> some View { Boxed { coverAreaParts(wide: wide) } }
    @ViewBuilder private func coverAreaParts(wide: Bool) -> some View {
        if theme.tapsArt, !wide { tapArea }
        else if let video, theme.layout != .disc { videoArea(video, wide: wide) } else { coverPicture }
    }

    /// The art as the play button, on themes that ask for it; on a wide
    /// screen the buttons stand beside the art as everywhere.
    private var tapsArt: Bool { theme.tapsArt && !wideNow }
    /// While paused the usual buttons show over the art.
    private var showsTransport: Bool { tapsArt && !model.audible && !model.loading }
    static let uploadRowHeight: CGFloat = 58

    private var tapArea: some View {
        ZStack {
            Color.clear.contentShape(Rectangle())
                .onTapGesture {
                    guard !TouchWatch.shared.moved else { return }
                    if bare { withAnimation(.easeInOut(duration: 0.25)) { bare = false } } else { Haptics.tick(); model.togglePause() }
                }
                .gesture(swipe)
                .accessibilityElement()
                .accessibilityLabel(model.audible ? "Album art. Pauses the song" : "Album art. Plays the song")
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier(video == nil ? "tapToPlay" : "canvasArea")
            if showsTransport { controls.editorPart(.buttons, "canvas-buttons").transition(.opacity) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.easeInOut(duration: 0.2), value: showsTransport)
        .editorPart(.cover, "canvas-cover")
    }

    /// Like, lyrics, share, queue and "…" under the card.
    private var uploadRow: some View { Boxed { uploadRowParts } }
    @ViewBuilder private var uploadRowParts: some View {
        HStack(spacing: 0) {
            Group {
                likeButton
                Button { showLyrics = true } label: { Image(systemName: "quote.bubble").font(.title3).hitTarget() }
                    .accessibilityLabel("Lyrics").accessibilityIdentifier("lyricsButton")
                if let track = currentTrack, let id = track.uri.split(separator: ":").last, let url = URL(string: "https://open.spotify.com/track/" + id) {
                    ShareLink(item: url) { Image(systemName: "square.and.arrow.up").font(.title3).hitTarget() }
                }
                Button { showQueue = true } label: { Image(systemName: "list.bullet").font(.title3).hitTarget() }
                    .accessibilityLabel("Queue").accessibilityIdentifier("queueButton")
                moreMenu
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(CleanTapStyle(pressedOpacity: 1))
        .padding(.horizontal, 10)
        .frame(height: Self.uploadRowHeight)
        .editorPart(.buttons, "canvas-footer")
    }

    /// The card look keeps "…" in its lower row, so it can't do without it.
    private var quiet: Bool { theme.quiet && theme.chrome == .standard }

    /// Only the number, as quiet as the symbols beside it; lit when it isn't the usual speed.
    private var wordSpeed: some View {
        let off = abs(model.speed - 1) > 0.001
        let text = String(format: "%.2f", model.speed).replacingOccurrences(of: #"\.?0+$"#, with: "", options: .regularExpression)
        return SpeedOpener(open: $showBubble, more: { showSpeed = true }) {
            Text(text + "×").font(.body.weight(.bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle(off ? theme.switchOn : ink)
                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }
    }

    private var roundSpeed: some View {
        let off = abs(model.speed - 1) > 0.001
        let text = String(format: "%.2f", model.speed).replacingOccurrences(of: #"\.?0+$"#, with: "", options: .regularExpression)
        return SpeedOpener(open: $showBubble, more: { showSpeed = true }) {
            Text(text + "×").font(.system(size: 12, weight: .bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle(off ? theme.switchOn.ink(preferring: .black) : .white)
                .frame(width: 36, height: 36)
                .background(off ? theme.switchOn : Color.black.opacity(0.55), in: Circle())
        }
    }

    /// Where the cover was, over the Canvas: a tap hides the controls to
    /// watch it, a swipe still skips.
    private func videoArea(_ file: URL, wide: Bool) -> some View { Boxed { videoAreaParts(file, wide: wide) } }
    @ViewBuilder private func videoAreaParts(_ file: URL, wide: Bool) -> some View {
        Group {
            if wide {
                LoopingVideo(file: file, rate: videoRate)
                    .aspectRatio(9 / 16, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: theme.coverRadius, style: .continuous))
                    .offset(x: drag)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .editorPart(.cover, "canvas-cover")
        .contentShape(Rectangle())
        .onTapGesture {
            guard !TouchWatch.shared.moved, !UIAccessibility.isVoiceOverRunning, !wideNow else { return }
            withAnimation(.easeInOut(duration: 0.25)) { bare.toggle() }
        }
        .gesture(swipe)
        .accessibilityElement()
        .accessibilityLabel("Canvas video")
        .accessibilityHint("Hides or shows the controls")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("canvasArea")
    }

    private var coverPicture: some View { Boxed { coverPictureParts } }
    @ViewBuilder private var coverPictureParts: some View {
        switch theme.layout {
        case .classic where theme.noCover:
            // A swipe still skips, and a tap still shows the cover.
            Color.clear
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .editorPart(.cover, "canvas-cover")
                .contentShape(Rectangle())
                .onTapGesture { if !TouchWatch.shared.moved { showArt = true } }
                .gesture(swipe)
        case .classic where theme.coverPlace != nil:
            GeometryReader { room in
                let place = (theme.coverPlace ?? .small).frame(in: room.size)
                Cover(url: model.coverUrl, radius: theme.coverRadius)
                    .frame(width: place.width, height: place.height)
                    .modifier(FadesBelow(space: room.size.height, cover: place))
                    .modifier(CoverDress(theme: theme))
                    .editorPart(.cover, "canvas-cover")
                    // The next cover waits just past the edge, however small they are.
                    .neighborCover(drag: drag, gap: 280, radius: theme.coverRadius)
                    .accessibilityElement()
                    .accessibilityLabel("Album cover")
                    .accessibilityHint("Shows it full screen")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityIdentifier("nowPlayingCover")
                    .shadow(color: .black.opacity(0.35), radius: 14, y: 8)
                    .scaleEffect(model.audible || model.loading ? 1 : 0.9)
                    .animation(.spring(duration: 0.35), value: model.audible)
                    .onTapGesture { if !TouchWatch.shared.moved { showArt = true } }
                    .offset(x: place.minX + drag, y: place.minY)
            }
            .editorPart(.cover, PreviewPart.coverRoom)
            .padding(.horizontal, 24).padding(.top, short ? 4 : 12)
            // A swipe beside it skips too.
            .contentShape(Rectangle())
            .gesture(swipe)
        case .classic where toEdges:
            GeometryReader { room in
                Cover(url: model.coverUrl, radius: 0)
                    .modifier(CoverDress(theme: theme))
                    // The clock and the handle stay readable on a white cover.
                    .overlay(alignment: .top) { if overCover > 0 { LinearGradient(colors: [light ? theme.background.opacity(0.6) : .black.opacity(0.5), .clear], startPoint: .top, endPoint: .bottom).frame(height: overCover + 24) } }
                    .editorPart(.cover, "canvas-cover")
                    .neighborCover(drag: drag, gap: 0, radius: 0, fill: true)
                    .frame(width: room.size.width, height: room.size.height + overCover)
                    // No hard cut: the cover sinks into its page. Wider than it, for the one a swipe brings.
                    .modifier(CoverSinks(underClock: overCover > 0))
                    .contentShape(Rectangle())
                    .accessibilityElement()
                    .accessibilityLabel("Album cover")
                    .accessibilityHint("Shows it full screen")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityIdentifier("nowPlayingCover")
                    .offset(x: drag, y: -overCover)
                    .onTapGesture { if !TouchWatch.shared.moved { showArt = true } }
                    .gesture(swipe)
            }
            // Square where there's room; a small phone shows a little less of its foot and top.
            .frame(maxHeight: max(140, pageWide - overCover))
        case .classic:
            Cover(url: model.coverUrl, radius: theme.coverRadius)
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    if theme.titleSpot == .onCover, !wideNow {
                        LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .init(x: 0.5, y: 0.25), endPoint: .bottom)
                            .clipShape(RoundedRectangle(cornerRadius: theme.coverRadius, style: .continuous))
                    }
                }
                .modifier(CoverDress(theme: theme))
                .editorPart(.cover, "canvas-cover")
                .modifier(Reflected(on: theme.reflection, url: model.coverUrl, radius: theme.coverRadius))
                .neighborCover(drag: drag, gap: 48, radius: theme.coverRadius)
                .accessibilityElement()
                .accessibilityLabel("Album cover")
                .accessibilityHint("Shows it full screen")
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("nowPlayingCover")
                // Nearly full width, as Spotify (bounded on an iPad held upright).
                .frame(maxWidth: 560)
                .padding(.horizontal, 24).padding(.top, short ? 4 : theme.ruledRow ? 10 : 20).padding(.bottom, theme.reflection ? (short ? 18 : 30) : 0)
                .shadow(color: .black.opacity(0.35), radius: 14, y: 8)
                .scaleEffect(model.audible || model.loading ? 1 : 0.9)
                .animation(.spring(duration: 0.35), value: model.audible)
                .offset(x: drag)
                .onTapGesture { if !TouchWatch.shared.moved { showArt = true } }
                .gesture(swipe)
        case .disc where theme.coverPlace != nil:
            GeometryReader { room in
                let place = (theme.coverPlace ?? .small).frame(in: room.size)
                DiscCover(url: model.coverUrl, spinning: model.audible, arc: theme.seekBar == .arc, clock: model.clock)
                    .frame(width: place.width, height: place.height)
                    .editorPart(.cover, "canvas-cover")
                    .neighborCover(drag: drag, gap: 280, radius: 400, disc: true)
                    .onTapGesture { if !TouchWatch.shared.moved { showArt = true } }
                    .offset(x: place.minX + drag, y: place.minY)
            }
            .editorPart(.cover, PreviewPart.coverRoom)
            .padding(.horizontal, 24).padding(.top, short ? 4 : 12)
            .contentShape(Rectangle())
            .gesture(swipe)
        case .disc:
            DiscCover(url: model.coverUrl, spinning: model.audible, arc: theme.seekBar == .arc, clock: model.clock)
                .frame(maxWidth: 320)
                .editorPart(.cover, "canvas-cover")
                .neighborCover(drag: drag, gap: 72, radius: 400, disc: true)
                .padding(.horizontal, 36).padding(.top, 24)
                .offset(x: drag)
                .onTapGesture { if !TouchWatch.shared.moved { showArt = true } }
                .gesture(swipe)
        case .fullArt:
            Color.clear
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .editorPart(.cover, "canvas-cover")
                .contentShape(Rectangle())
                .onTapGesture { if !TouchWatch.shared.moved { showArt = true } }
                .gesture(swipe)
        }
    }

    private func goToAlbum() {
        if let track = currentTrack, track.albumId != nil { showGo { model.goToAlbum(track) } }
    }

    private var controls: some View { Boxed { controlsParts } }
    @ViewBuilder private var controlsParts: some View {
        // Bigger buttons take their room from the gaps: the page never gets wider.
        let grown = theme.buttonScale > 1.01
        let tight = grown || theme.markRow
        let gap = Spacer(minLength: tight ? 2 : nil)
        HStack(spacing: tight ? 0 : nil) {
            switch theme.buttonsSide {
            case .middle:
                shuffleButton; gap; previousButton; gap; mainButton; gap; nextButton; gap; repeatButton
            case .left:
                mainButton; gap; previousButton; nextButton; gap; shuffleButton; repeatButton
            case .right:
                shuffleButton; repeatButton; gap; previousButton; nextButton; gap; mainButton
            }
        }
        .font(.title3)
        .buttonStyle(CleanTapStyle(pressedOpacity: 1))
        .modifier(ButtonSize(scale: theme.buttonScale))
        .padding(.horizontal, theme.markRow ? 18 : 24).padding(.top, theme.ruledRow ? 2 : 10)
    }

    // The phone-player frame has shuffle and repeat in the queue; around the
    // app's mark shuffle is on the left and the speed on the right.
    @ViewBuilder private var shuffleButton: some View {
        if !handset || theme.markRow || theme.ruled {
            Button { model.toggleShuffle() } label: {
                ModeIcon(symbol: "shuffle", on: model.shuffle, color: theme.switchOn, off: ink)
                    .frame(minWidth: theme.markRow ? 52 : nil)
            }
            .accessibilityIdentifier("shuffleButton")
            .accessibilityLabel("Shuffle")
            .accessibilityValue(model.shuffle ? "On" : "Off")
        }
    }

    @ViewBuilder private var repeatButton: some View {
        if theme.markRow, !theme.ruled {
            // Its place is kept while another device plays: the mark stays in the middle.
            if model.mirroring { Color.clear.frame(width: 52, height: 44) } else { wordSpeed.frame(width: 52) }
        } else if !handset || theme.ruled {
            Button { model.cycleRepeat() } label: {
                ModeIcon(symbol: model.repeatMode == 2 ? "repeat.1" : "repeat", on: model.repeatMode != 0, color: theme.switchOn, off: ink)
            }
            .accessibilityIdentifier("repeatButton")
            .accessibilityLabel("Repeat")
            .accessibilityValue(["Off", "All", "One"][model.repeatMode])
        }
    }

    private var previousButton: some View { Button { model.previous() } label: { skipFace("backward.fill") }.accessibilityLabel("Previous").accessibilityIdentifier("previousButton") }
    private var nextButton: some View {
        Button { model.next() } label: { skipFace("forward.fill") }
            .accessibilityLabel("Next").accessibilityIdentifier("nextButton")
            .disabled(!model.canNext).opacity(model.canNext ? 1 : 0.4)
    }
    private var mainButton: some View {
        Button { model.togglePause() } label: { playButton }.accessibilityIdentifier("playPause")
            .background {
                if behind == nil {
                    GeometryReader { geo in
                        let wide = max(geo.size.width, geo.size.height) * VisualizerStyle.ringRoom(theme)
                        PlayerVisualizer(around: true).frame(width: wide, height: wide).position(x: geo.size.width / 2, y: geo.size.height / 2)
                    }
                    .allowsHitTesting(false)
                }
            }
    }

    /// A button that says what it does. As wide as it may be from the start, so
    /// the row stays still when Play turns into Pause.
    private func wordFace(_ word: String, _ size: CGFloat, _ colour: Color, least: CGFloat, most: CGFloat, high: CGFloat) -> some View {
        Text(word).font(theme.titleFace.uiFont(size).map { Font($0) } ?? .system(size: size, weight: .black, design: theme.fontDesign))
            .fontDesign(nil).lineLimit(1).minimumScaleFactor(0.45).foregroundStyle(colour)
            .frame(minWidth: least, maxWidth: most).frame(height: high).contentShape(Rectangle())
    }

    @ViewBuilder private func skipFace(_ symbol: String) -> some View {
        if theme.playButton == .words {
            let back = symbol.hasPrefix("backward")
            wordFace(back ? "BACK" : "NEXT", 17, ink, least: 40, most: 56, high: 56).accessibilityLabel(back ? "Previous" : "Next")
        } else if theme.playButton == .metal {
            Image(systemName: symbol).font(.body).foregroundStyle(MetalFace.ink)
                .frame(width: 48, height: 48).background { MetalFace() }.hitTarget(56)
        } else if theme.playButton == .square {
            Image(systemName: symbol).font(.title3)
                .frame(width: 52, height: 52).background(ink.opacity(0.14), in: theme.block(52)).hitTarget(56)
        } else {
            // Clear of the bars around the button.
            Image(systemName: symbol).font(handset && !theme.coverEdges ? .largeTitle : .title).hitTarget(56)
        }
    }

    /// Lit while what it opens is in the player; the same button closes it.
    private func opener(_ symbol: String, lit: Bool) -> some View {
        Image(systemName: symbol).font(.title3)
            .foregroundStyle(lit ? Color.black.opacity(0.75) : ink)
            .frame(width: 36, height: 36)
            // As bright as the play button it stands under.
            .background(lit ? theme.coverEdges ? theme.switchOn : softInk.opacity(0.85) : .clear, in: Circle())
            .hitTarget()
    }

    private var speedBadge: some View {
        HStack(spacing: 0) {
            SingWord(tag: softInk).font(.caption.weight(.semibold)).foregroundStyle(softInk)
            speedTag
        }
    }
    private var speedTag: some View {
        let text = String(format: "%.2f", model.speed).replacingOccurrences(of: #"\.?0+$"#, with: "", options: .regularExpression)
        return SpeedOpener(open: $showBubble, more: { showSpeed = true }) {
            Text(text + "×").font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(softInk)
                .padding(.horizontal, 9).padding(.vertical, 2)
                .background(softInk.opacity(0.16), in: Capsule())
                .frame(minWidth: 72, minHeight: 36, maxHeight: 36).contentShape(Rectangle())
        }
    }

    /// The phone player's bottom row: speed, lyrics, where it plays, queue.
    private var handsetRow: some View { Boxed { handsetRowParts } }
    @ViewBuilder private var handsetRowParts: some View {
        HStack(spacing: 0) {
            Group {
                if !model.mirroring, !smallSpeed, !theme.markRow, !theme.ruled { roundSpeed }
                Button { toggleLyrics() } label: { opener("quote.bubble", lit: insideUp && inside == .lyrics) }
                    .accessibilityLabel("Lyrics").accessibilityAddTraits(inside == .lyrics ? .isSelected : []).accessibilityIdentifier("lyricsButton")
                RoutePicker(showDevices: $showDevices).frame(width: 44, height: 44)
                    .overlay(alignment: .bottom) {
                        if calm, let name = model.outputDevice?.name {
                            Text(name).font(.caption2.weight(.semibold)).lineLimit(1).frame(maxWidth: 168).fixedSize().foregroundStyle(softInk).offset(y: 12)
                                .accessibilityHidden(true)
                        }
                    }
                Button { toggleQueue() } label: { opener("list.bullet", lit: insideUp && inside == .queue) }
                    .accessibilityLabel("Queue").accessibilityAddTraits(inside == .queue ? .isSelected : []).accessibilityIdentifier("queueButton")
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(CleanTapStyle(pressedOpacity: 1))
        // The headphones' name hangs under it.
        // The setup's shorter picture has the cover give way, not the ring and the devices.
        .padding(.horizontal, 24).padding(.top, theme.coverEdges ? (short ? 16 : 24) : theme.ruledRow || short && (underClock || !toEdges) ? 4 : 12).padding(.bottom, theme.ruledRow ? (short ? 14 : 8) : calm ? 14 : 6)
    }

    /// The play button in the theme's style.
    private var playButton: some View { Boxed { playButtonParts } }
    @ViewBuilder private var playButtonParts: some View {
        switch theme.playButton {
        case .words:
            wordFace(model.audible ? "PAUSE" : "PLAY", 30, theme.switchOn, least: 70, most: 112, high: 68)
                .opacity(model.loading ? 0 : 1).overlay { if model.loading { ProgressView().tint(theme.switchOn) } }
                .accessibilityLabel(model.audible ? "Pause" : "Play")
        case .outline where canvasLook?.hasOwnGround ?? true:
            Circle().strokeBorder(ink, lineWidth: 3).frame(width: 74, height: 74)
                .overlay { playSymbol(ink, 30) }.contentShape(Circle()).accessibilityLabel(model.audible ? "Pause" : "Play")
        case .record:
            RecordFace(label: theme.switchOn).frame(width: 84, height: 84)
                .overlay { playSymbol(theme.switchOn.ink(preferring: .white), 19) }.contentShape(Circle()).accessibilityLabel(model.audible ? "Pause" : "Play")
        case .mark:
            MarkFace(colour: theme.switchOn, pause: model.audible, waits: model.loading, flat: theme.coverEdges).frame(width: 92, height: 92)
                .shadow(color: .black.opacity(theme.coverEdges ? 0 : 0.25), radius: 10, y: 5).contentShape(Circle())
                .accessibilityElement().accessibilityLabel(model.audible ? "Pause" : "Play")
        default: plainPlayButton
        }
    }

    @ViewBuilder private func playSymbol(_ colour: Color, _ size: CGFloat) -> some View {
        if model.loading { ProgressView().tint(colour) }
        else { Image(systemName: model.audible ? "pause.fill" : "play.fill").font(.system(size: size)).foregroundStyle(colour) }
    }

    @ViewBuilder private var plainPlayButton: some View {
        let square = theme.playButton == .square || theme.oneShape && theme.playButton == .bigRound, big = theme.playButton == .bigRound || square, metal = theme.playButton == .metal
        // Right on a Canvas a plain icon gets lost: Spotify's white circle.
        let plainFits = canvasLook?.hasOwnGround ?? true
        let bare = theme.playButton == .bare && plainFits
        let glass = theme.glass && plainFits && !metal
        let symbol = metal ? MetalFace.ink : big ? theme.switchOn.ink(preferring: .white) : bare || glass ? ink : light ? theme.background : Color.black
        Group {
            if model.loading { ProgressView().tint(symbol).scaleEffect(1.3) }
            else { Image(systemName: model.audible ? "pause.fill" : "play.fill") }
        }
        .font(.system(size: big ? 36 : bare ? 46 : 32))
        .foregroundStyle(symbol)
        .frame(width: square ? 76 : big ? 84 : 68, height: square ? 76 : big ? 84 : 68)
        .contentShape(Circle())
        // The round style's own colour is the fill; a white layer on top of it
        // hid the icon on every round-button theme.
        .surface(glass && !big && !bare, big || bare || metal ? .clear : ink, in: Circle())
        .background { if metal { MetalFace() } }
        .background { if square { theme.block(76).fill(theme.switchOn) } }
        .background { if big, !square { Circle().fill(theme.switchOn).shadow(color: theme.switchOn.opacity(Demo.flatPlay ? 0 : 0.45), radius: 14, y: 4) } }
        .accessibilityLabel(model.audible ? "Pause" : "Play")
    }

    /// Where the sound goes, when it isn't this phone.
    private var deviceNamed: String? {
        theme.chrome == .standard ? (model.mirroring ? model.elsewhere?.device : nil) ?? model.outputDevice?.name : nil
    }

    /// One row that stays as it is: the speed's number grows and shrinks while its
    /// bubble is open, and a row that changed places then took the bubble with it.
    private var footer: some View { Boxed { footerRow.buttonStyle(CleanTapStyle(pressedOpacity: 1)).padding(.horizontal, 24).padding(.top, short ? 8 : 18) } }

    private var footerRow: some View { Boxed { footerRowParts } }
    @ViewBuilder private var footerRowParts: some View {
        HStack {
            if !model.mirroring, !theme.ruled { SpeedOpener(open: $showBubble, more: { showSpeed = true }) {
                HStack(spacing: 6) {
                    Image(systemName: "speedometer").accessibilityHidden(true)
                    Text(speedText).monospacedDigit().lineLimit(1).fixedSize()
                }
                .font(.footnote.weight(.semibold))
                .padding(.vertical, 6).padding(.horizontal, 11)
                .background(abs(model.speed - 1) > 0.001 ? theme.switchOn : ink.opacity(0.15), in: theme.oneShape && theme.coverRadius < 14 ? AnyShape(RoundedRectangle(cornerRadius: theme.coverRadius, style: .continuous)) : AnyShape(Capsule()))
                .foregroundStyle(abs(model.speed - 1) > 0.001 ? theme.switchOn.ink(preferring: .black) : ink)
                .hitTarget()
            }
            // Its whole width counts, or the device's name took from it.
            .fixedSize() }
            // Where the sound goes, by name: beside its picture, else under it. "…" says nothing.
            if let name = deviceNamed {
                ViewThatFits(in: .horizontal) {
                    RoutePicker(showDevices: $showDevices, name: name, away: model.mirroring).fixedSize()
                    RoutePicker(showDevices: $showDevices, name: name, under: true, away: model.mirroring).fixedSize()
                    RoutePicker(showDevices: $showDevices, name: name, under: true, away: model.mirroring)
                }
                .padding(.leading, 6).layoutPriority(1)
            }
            Spacer(minLength: 8)
            // Where the sound goes: AirPlay, Bluetooth, the phone.
            if theme.chrome == .standard, deviceNamed == nil { RoutePicker(showDevices: $showDevices).frame(width: 44, height: 44).padding(.trailing, 6) }
            if let track = currentTrack, let id = track.uri.split(separator: ":").last, let url = URL(string: "https://open.spotify.com/track/" + id) {
                ShareLink(item: url) { Image(systemName: "square.and.arrow.up").font(.title3).hitTarget() }
                    .padding(.trailing, 6)
            }
            Button { showQueue = true } label: { Image(systemName: "list.bullet").font(.title3).hitTarget() }
                .accessibilityLabel("Queue").accessibilityIdentifier("queueButton")
            if theme.chrome == .uploadPage {
                // Upload-page themes: like and "…" join share and queue here.
                likeButton.padding(.leading, 6)
                moreMenu
            }
        }
    }

    /// A Canvas moves enough by itself.
    @ViewBuilder private var visualizer: some View {
        if behind == nil {
            // Up to the seek bar and no further: the title and times stay clear.
            GeometryReader { geo in
                PlayerVisualizer().frame(height: geo.size.height * (theme.tapsArt && !wideNow ? 1 : 0.56))
                    .frame(maxHeight: .infinity, alignment: .bottom)
            }
        }
    }

    /// The live lyric line, title, seek bar, controls and footer.
    private func seekRow(wide: Bool) -> some View { Boxed { seekRowParts(wide: wide) } }
    @ViewBuilder private func seekRowParts(wide: Bool) -> some View {
        if !theme.noSeek {
            ScrubBar(clock: model.clock, sings: !smallSpeed || wide, low: tagsLow(wide))
                // Level with the times; most of what takes the finger hangs under them.
                .overlay(alignment: .bottom) { if smallSpeed, !wide { speedBadge.offset(y: 2 + tagsLow(wide)) } }
                .editorPart(.seek, "canvas-seek")
                // Tap-to-play: from edge to edge of the card, over the art.
                .padding(.horizontal, theme.tapsArt && !wide ? 6 : 24).padding(.top, short ? 6 : 16)
                .padding(.bottom, theme.tapsArt && !wide ? 18 : 0)
                .playerPlace(.seek)
                // Under the queue every row is in its usual place.
                .offset(y: wide || theme.tapsArt || insideUp ? 0 : Theme.shift(theme.seekPlace) * PhoneShape.size.height)
        }
    }

    /// Clear of the timeline, where there are buttons between the times.
    private func tagsLow(_ wide: Bool) -> CGFloat { smallSpeed && !wide ? (short ? 3 : 7) : 0 }

    private func buttonsRow(wide: Bool) -> some View {
        controls.editorPart(.buttons, "canvas-buttons").playerPlace(.buttons)
            .offset(y: wide || insideUp ? 0 : Theme.shift(theme.buttonsPlace) * PhoneShape.size.height).zIndex(theme.buttonsPlace == nil ? 0 : 2)
    }

    private func lowerStack(wide: Bool) -> some View { Boxed { lowerStackParts(wide: wide) } }
    @ViewBuilder private func lowerStackParts(wide: Bool) -> some View {
        let shown = theme.display && (theme.titleSpot == .belowCover || wide)
        let seekLow = !wide && !theme.tapsArt && !shown && Theme.low(theme.seekPlace)
        VStack(spacing: 0) {
            // Not over a Canvas, as in Spotify: the Lyrics card has the words.
            if theme.liveLyric, video == nil {
                LiveLyricLine(clock: model.clock)
                    .editorPart(.title, "canvas-lyric")
                    .padding(.horizontal, 24).padding(.top, 14)
                    .modifier(GivesWay(away: insideUp && !wide))
            }
            if theme.display, theme.titleSpot == .belowCover || wide { displayPanel.playerPlace(.seek) } else {
            if theme.titleSpot == .belowCover || wide { titleRow.modifier(GivesWay(away: insideUp && !wide)) }
            // Moved over the title, it's still the one a finger finds.
            if !seekLow { seekRow(wide: wide).zIndex(theme.seekPlace == nil ? 0 : 1) }
            }
            if !theme.tapsArt || wide {
                let low = !wide && Theme.low(theme.buttonsPlace)
                let air = spread && !wide
                if air { Spacer(minLength: 0) }
                if !low { buttonsRow(wide: wide).padding(.top, ringed && smallSpeed && !wide ? 8 : 0) }
                if air { Spacer(minLength: 0) }
                // Another device's speed isn't this app's to change.
                if theme.ruled, !model.mirroring {
                    // With the words or the queue open one slim row: the room is theirs.
                    SpeedLine(open: $showBubble, low: short, beside: insideUp && !wide) { showSpeed = true }
                        .frame(height: insideUp && !wide ? 44 : nil)
                        .environment(\.playerInk, ink)
                        .padding(.horizontal, 24).padding(.top, ringed ? (short ? 12 : 11) : 2)
                    if air { Spacer(minLength: 0) }
                }
                // Another device's volume has its own slider below.
                if theme.volumeBar, !model.mirroring { SystemVolume().padding(.horizontal, 28).padding(.top, short ? 4 : 14) }
                if seekLow { seekRow(wide: wide) }
                if air { Spacer(minLength: 0) }
                if toEdges, roomy, !theme.liveLyric, !wide, !model.mirroring {
                    // What the cover leaves free, rather than an empty strip.
                    SideWords(clock: model.clock, ink: ink, room: 42, words: toggleLyrics, queue: toggleQueue, centred: true)
                        .padding(.top, 8).frame(height: 42).padding(.horizontal, 32)
                        .buttonStyle(CleanTapStyle(pressedOpacity: 0.6))
                        .modifier(GivesWay(away: insideUp))
                    Spacer(minLength: 0)
                }
                if handset || quiet { handsetRow.editorPart(.buttons, "canvas-footer") } else { footer.editorPart(.buttons, "canvas-footer") }
                if low { buttonsRow(wide: wide).padding(.bottom, short ? 4 : 12) }
            }
            // Using the phone as a remote: the device's volume, and a way
            // to bring the song back here.
            if model.mirroring { RemoteStrip().padding(.horizontal, 24).padding(.top, 6) }
        }
    }

    // MARK: On its side

    /// A phone on its side, the same in every theme: the cover on the left, and
    /// one column whose middle is the controls, the queue or the words. The
    /// theme gives it its colours, letters, buttons and position bar.
    private func sidePage(_ at: SidePlaces) -> some View { Boxed { sideParts(at) } }
    @ViewBuilder private func sideParts(_ at: SidePlaces) -> some View {
        let top = at.top(open: insideUp, remote: model.mirroring), look = sideLook
        // With a list open, or another device's volume to show, every theme has
        // the cover left and one column, on its own ground.
        let own = look != .split && inside == nil && !model.mirroring
        ZStack(alignment: .topLeading) {
            Color.clear
            SideGround(look: look, theme: theme, grid: SideGrid(at: at), cover: model.coverUrl, playing: model.audible, open: !own)
            if own { lookPage(look, SideGrid(at: at)).transition(.opacity) } else { splitPage(at, top: top).transition(.opacity) }
        }
        .animation(.easeInOut(duration: 0.25), value: own)
        // The page is as low as it is, whatever the size of the letters.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .onAppear { insideScroll.left = at.insets.leading + at.columnX - 12; insideScroll.top = 0 }
        .onDisappear { insideScroll.left = 0 }
    }

    private func splitPage(_ at: SidePlaces, top: CGFloat) -> some View {
        let look = sideLook, deck = look == .deck
        // Clear of the bulbs down the side, and of the display's own edge.
        let wide = at.columnWidth - (look == .marquee ? 16 : deck ? 8 : 0)
        let foot = !insideUp ? at.foot : look == .marquee ? min(at.openFoot, at.full * 0.875 - at.insets.top) : at.openFoot
        return ZStack(alignment: .topLeading) {
            Color.clear
            sideCover(at)
                .frame(width: at.cover + 48, height: at.full)
                // The next cover slides in here, not over the words.
                .clipped()
                // For the finger only: VoiceOver has the cover's own edges.
                .contentShape(.interaction, Rectangle())
                .gesture(swipe)
                .offset(x: at.coverX - 24, y: -at.insets.top)
            VStack(spacing: 0) {
                VStack(spacing: 0) {
                    sideTitle
                    ZStack {
                        if !insideUp { sideControls.transition(.opacity) }
                        if let inside { sideInside(inside).grayscale(copied ? 1 : 0).opacity(insideUp ? 1 : 0) }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .background { if deck { DeckDisplay().padding(.horizontal, -12).padding(.top, -8).padding(.bottom, -4) } }
                .padding(.bottom, deck ? 10 : 0)
                sideButtons(wide)
            }
            .frame(width: wide, height: max(1, foot - top))
            .offset(x: at.columnX, y: top)
            handle(deckInk(look)).position(x: at.size.width / 2, y: at.handle)
        }
    }

    private func handle(_ colour: Color) -> some View {
        Button { leave() } label: {
            Capsule().fill(colour.opacity(0.45)).frame(width: 60, height: 5).frame(width: 200, height: 40).contentShape(Rectangle())
        }
        .buttonStyle(CleanTapStyle(pressedOpacity: 1))
        .accessibilityLabel("Close").accessibilityIdentifier("closeNowPlaying")
    }

    // MARK: A page of the theme's own (SideLook)

    private func lookPage(_ look: SideLook, _ grid: SideGrid) -> some View {
        let spots = look.spots
        // Another song's name is up: what belongs to the one playing steps back.
        let browsing = look == .shelf && looking != nil
        return ZStack {
            Color.clear
            Boxed { lookCover(look, spots, grid) }
            Boxed { lookNames(look, spots, grid) }
            if let air = spots.air(under: titleRows(spots, grid)) {
                let place = grid.rect(air)
                SideWords(clock: model.clock, ink: ink, room: place.height) { toggleLyrics() } queue: { toggleQueue() }
                    .stands(in: place, .topLeading)
            }
            if !browsing {
                likeButton.position(x: grid.x(spots.like.x), y: grid.y(spots.like.y)).transition(.opacity)
                moreMenu.position(x: grid.x(spots.more.x), y: grid.y(spots.more.y)).transition(.opacity)
            }
            Boxed { ZStack { lookSeek(look, spots, grid) } }.opacity(browsing ? 0 : 1).allowsHitTesting(!browsing).accessibilityHidden(browsing)
            Boxed { ZStack { lookButtons(look, spots, grid) } }
            if browsing {
                Button { looking = nil } label: {
                    Label("Playing: \(model.title)", systemImage: "speaker.wave.2.fill").font(.footnote.weight(.semibold)).lineLimit(1).foregroundStyle(ink)
                        .padding(.horizontal, 14).padding(.vertical, 7).background(ink.opacity(0.14), in: Capsule())
                        .frame(maxWidth: 420 * grid.across).hitTarget()
                }
                .accessibilityHint("Goes back to the song playing").accessibilityIdentifier("shelfBack")
                .position(x: grid.x(spots.seek.midX), y: grid.y(spots.seek.midY)).transition(.opacity)
            }
            Boxed { ZStack { lookRow(look, spots, grid) } }
            handle(look == .shelf || look == .poster ? ink : deckInk(look)).scaleEffect(0.8)
                .position(x: look == .blocks ? grid.x(264) : grid.at.size.width / 2, y: max(8, grid.y(look == .marquee ? 40 : 15)))
        }
        .animation(.easeInOut(duration: 0.2), value: browsing)
        .buttonStyle(CleanTapStyle(pressedOpacity: 1))
    }

    @ViewBuilder private func lookCover(_ look: SideLook, _ spots: SideSpots, _ grid: SideGrid) -> some View {
        switch look {
        case .shelf:
            if let place = spots.cover {
                // They stand on the shelf, whatever the phone's shape.
                let side = place.height * grid.scale
                CoverShelf(side: side, radius: theme.coverRadius, looking: $looking) { showArt = true }
                    .stands(in: CGRect(x: grid.all.minX, y: grid.y(place.maxY) - side, width: grid.all.width, height: side))
            }
        case .poster:
            // The cover is the whole page: the free middle of it swipes and opens it.
            Color.clear.contentShape(Rectangle()).gesture(swipe)
                .onTapGesture { if !TouchWatch.shared.moved { showArt = true } }
                .accessibilityElement().accessibilityLabel("Album cover").accessibilityHint("Shows it full screen").accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("nowPlayingCover")
                .stands(in: grid.rect(CGRect(x: 62, y: 114, width: 750, height: 60)))
        case .disc:
            // Always well over the top and the foot of the page: just touching them looks like a mistake.
            let across = max(516 * grid.scale, grid.at.full * 1.28)
            DiscCover(url: model.coverUrl, spinning: model.audible, arc: theme.seekBar == .arc, clock: model.clock, side: true)
                .frame(width: across, height: across)
                .neighborCover(drag: drag, gap: 72, radius: 400, disc: true)
                .offset(x: drag)
                .onTapGesture { if !TouchWatch.shared.moved { showArt = true } }
                .contentShape(.interaction, Circle())
                .gesture(swipe)
                .position(x: grid.x(416) - across / 2, y: grid.y(201))
        default:
            if let place = spots.cover { lookPicture(look, look == .blocks ? blocksCover(grid) : grid.square(place)) }
        }
    }

    /// To the very edge of the glass, whatever the phone's shape.
    private func blocksCover(_ grid: SideGrid) -> CGRect {
        let left = grid.x(500)
        return CGRect(x: left, y: grid.all.minY, width: grid.all.maxX - left, height: grid.all.height)
    }

    private func lookPicture(_ look: SideLook, _ place: CGRect) -> some View {
        let radius: CGFloat = look == .deck ? 4 : look == .marquee ? 0 : theme.coverRadius
        return Group {
            if let video {
                LoopingVideo(file: video, rate: videoRate).accessibilityElement().accessibilityLabel("Canvas video").accessibilityIdentifier("canvasArea")
            } else {
                Cover(url: model.coverUrl, radius: radius)
                    .modifier(Photocopied(on: copied))
                    .modifier(CoverDress(theme: theme.with { $0.coverTurn = 0 }))
                    .accessibilityElement()
                    .accessibilityLabel("Album cover").accessibilityHint("Shows it full screen").accessibilityAddTraits(.isButton)
                    .accessibilityIdentifier("nowPlayingCover")
            }
        }
        .frame(width: place.width, height: place.height)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .modifier(CoverMount(look: look, accent: theme.switchOn))
        .rotationEffect(.degrees(look == .notebook ? -4 : 0))
        .neighborCover(drag: drag, gap: 40, radius: radius)
        .offset(x: drag)
        .frame(width: place.width + (look == .blocks ? 0 : 60), height: place.height + (look == .blocks ? 0 : 90))
        // The next cover slides in here, not over the words.
        .mask { Rectangle().padding(look == .blocks ? 0 : -8) }
        .contentShape(.interaction, Rectangle())
        .onTapGesture { if video == nil, !TouchWatch.shared.moved { showArt = true } }
        .gesture(swipe)
        .position(x: place.midX, y: place.midY)
    }

    /// How many lines the title takes there.
    private func titleRows(_ spots: SideSpots, _ grid: SideGrid) -> Int {
        guard spots.lines > 1 else { return 1 }
        let size = spots.size * grid.scale, font = theme.titleFace.uiFont(size) ?? .systemFont(ofSize: size, weight: .bold)
        let name = theme.titleCaps ? model.title.uppercased() : model.title
        let wide = (name as NSString).size(withAttributes: [.font: font]).width
        return wide > spots.names.width * grid.across ? 2 : 1
    }

    @ViewBuilder private func lookNames(_ look: SideLook, _ spots: SideSpots, _ grid: SideGrid) -> some View {
        let size = spots.size * grid.scale, small = max(15, size * 0.56)
        let shelf = look == .shelf ? looking : nil
        let title = shelf?.track.name ?? model.title
        let by: String = {
            guard let shelf else { return model.artist }
            return shelf.track.artists + (shelf.kind == .heard ? ", heard before" : ", up next")
        }()
        let face = theme.titleFace.uiFont(size).map { Font($0) } ?? .system(size: size, weight: .bold)
        let side = spots.middle ? HorizontalAlignment.center : .leading, place: Alignment = spots.middle ? .center : .topLeading
        let explicit = (shelf?.track ?? currentTrack)?.explicit == true
        if look == .board {
            FlapTitle(title: model.title, artist: model.artist, accent: theme.switchOn)
                .overlay(alignment: .bottomTrailing) { if explicit { ExplicitMark(ink: .white.opacity(0.72), ground: .black).padding(.trailing, 3).padding(.bottom, 7) } }
                .contentShape(Rectangle()).gesture(swipe)
                .accessibilityElement().accessibilityLabel(model.title + ", " + model.artist + (explicit ? ", explicit" : "")).accessibilityIdentifier("flapTitle")
                .stands(in: grid.rect(spots.names))
        } else {
            VStack(alignment: side, spacing: theme.titleTags ? 4 : 2) {
                Group {
                    if spots.lines > 1 {
                        Text(title).font(face).textCase(theme.titleCase).lineLimit(spots.lines).minimumScaleFactor(0.55).lineSpacing(-2)
                            .multilineTextAlignment(spots.middle ? .center : .leading).fixedSize(horizontal: false, vertical: true)
                    } else {
                        Marquee(text: title, font: face, ticker: theme.titleTicker, laps: theme.titleLaps, hug: theme.titleTags, caps: theme.titleCaps, side: spots.middle ? .center : .leading)
                    }
                }
                .fontDesign(theme.titleDesign).fontWidth(theme.titleWidth)
                .modifier(OffPrint(on: look == .print, ink: theme.switchOn))
                .tagged(theme.titleTags)
                Button {
                    if shelf == nil, let track = currentTrack, track.artistId != nil { showGo { model.goToArtist(track) } }
                } label: {
                    HStack(spacing: 6) {
                        if explicit { ExplicitMark(ink: ink.opacity(0.72), ground: ink == .white ? .black : theme.background) }
                        Text(by).font(theme.artistFace.uiFont(small).map { Font($0) } ?? .system(size: small)).artistNamed(theme).lineLimit(1)
                            .foregroundStyle(ink.opacity(0.78))
                    }
                    .tagged(theme.titleTags)
                }
            }
            .frame(maxWidth: .infinity, alignment: spots.middle ? .center : .leading)
            .modifier(SlidingNames(slide: slide, side: spots.middle ? .center : .leading) { track in
                besideNames(track, title: face, artist: .system(size: small), spacing: 2, ink: ink, soft: ink.opacity(0.78), lines: spots.lines)
            })
            .contentShape(Rectangle())
            .simultaneousGesture(namesSwipe)
            .stands(in: grid.rect(spots.names), place)
        }
    }

    @ViewBuilder private func lookSeek(_ look: SideLook, _ spots: SideSpots, _ grid: SideGrid) -> some View {
        let speed = !model.mirroring && model.part?.uri != model.uri
        let place = look == .poster ? CGRect(x: grid.all.minX, y: grid.y(spots.seek.minY), width: grid.all.width, height: spots.seek.height * grid.down) : grid.rect(spots.seek)
        // The song's position is round the disc, with its times.
        let round = look == .disc && theme.seekBar == .arc && theme.layout == .disc
        if round {
            Group { if speed { speedBadge } else { PartPill() } }.position(x: place.midX, y: place.midY)
        } else {
        ScrubBar(clock: model.clock, sings: !speed && spots.speed == nil, face: look, high: look.drawsTrack ? spots.high * grid.down : 44)
            .environment(\.theme, theme.with {
                $0.waveScroll = false; $0.waveBubbles = false
                if $0.seekBar == .mirror { $0.seekBar = .wave } else if $0.seekBar == .arc, look != .disc { $0.seekBar = .line }
            })
            .overlay(alignment: .bottom) { if speed, spots.speed == nil { speedBadge.offset(y: look == .blocks || look == .ticket ? 17 : look.drawsTrack ? 12 : look == .disc ? 10 : 2) } }
            .stands(in: place, .top)
        }
        if speed, let spot = spots.speed { speedBadge.position(x: grid.x(spot.x), y: grid.y(spot.y)) }
        if let volume = spots.volume { SystemVolume().environment(\.playerInk, deckInk(look)).stands(in: grid.rect(volume)) }
    }

    @ViewBuilder private func lookButtons(_ look: SideLook, _ spots: SideSpots, _ grid: SideGrid) -> some View {
        let y = grid.y(spots.buttons), big = grid.scale
        if look == .deck {
            Button { model.previous() } label: { MetalKey(symbol: "backward.fill", width: 130 * grid.across, height: 74 * grid.down) }
                .accessibilityLabel("Previous").accessibilityIdentifier("previousButton").position(x: grid.x(spots.back), y: y)
            Button { model.togglePause() } label: { MetalKey(symbol: model.audible ? "pause.fill" : "play.fill", width: 274 * grid.across, height: 74 * grid.down, busy: model.loading, sign: 32) }
                .accessibilityLabel(model.audible ? "Pause" : "Play").accessibilityIdentifier("playPause").position(x: grid.x(spots.play), y: y)
            Button { model.next() } label: { MetalKey(symbol: "forward.fill", width: 130 * grid.across, height: 74 * grid.down) }
                .disabled(!model.canNext).opacity(model.canNext ? 1 : 0.6)
                .accessibilityLabel("Next").accessibilityIdentifier("nextButton").position(x: grid.x(spots.next), y: y)
        } else {
            Button { model.previous() } label: { lookSkip(look, back: true, grid) }
                .accessibilityLabel("Previous").accessibilityIdentifier("previousButton").position(x: grid.x(spots.back), y: y)
            Button { model.togglePause() } label: { lookPlay(look, grid).scaleEffect(look == .disc ? max(0.95, big) : look == .blocks ? 1 : big) }
                .accessibilityLabel(model.audible ? "Pause" : "Play").accessibilityIdentifier("playPause").position(x: grid.x(spots.play), y: spots.playY.map(grid.y) ?? y)
            Button { model.next() } label: { lookSkip(look, back: false, grid) }
                .disabled(!model.canNext).opacity(model.canNext ? 1 : 0.4)
                .accessibilityLabel("Next").accessibilityIdentifier("nextButton").position(x: grid.x(spots.next), y: y)
        }
    }

    /// The deck's own face is light in the light theme; only its display is dark.
    private func deckInk(_ look: SideLook) -> Color { look == .deck && theme.scheme == .light ? MetalFace.ink : ink }

    @ViewBuilder private func lookSkip(_ look: SideLook, back: Bool, _ grid: SideGrid) -> some View {
        if look == .blocks {
            Text(back ? "BACK" : "NEXT").font(.system(size: 21, weight: .bold, design: theme.fontDesign))
                .frame(width: 128 * grid.across, height: 52 * grid.down).overlay { Rectangle().strokeBorder(ink, lineWidth: 2) }.contentShape(Rectangle())
        } else {
            Image(systemName: (back ? "backward" : "forward") + (look == .notebook ? "" : ".fill")).font(.title).hitTarget(56)
        }
    }

    @ViewBuilder private func lookPlay(_ look: SideLook, _ grid: SideGrid) -> some View {
        switch look {
        case .blocks:
            let on = theme.switchOn.ink(preferring: .black)
            Text(model.audible ? "PAUSE" : "PLAY").font(.system(size: 29, weight: .bold, design: theme.fontDesign)).foregroundStyle(on)
                .opacity(model.loading ? 0 : 1).overlay { if model.loading { ProgressView().tint(on) } }
                .frame(width: 128 * grid.across, height: 52 * grid.down).background(theme.switchOn).contentShape(Rectangle())
        case .marquee:
            Circle().fill(theme.switchOn).shadow(color: theme.switchOn.opacity(0.7), radius: 16).frame(width: 68, height: 68).overlay { playSymbol(.white, 28) }.contentShape(Circle())
        case .ticket:
            Circle().fill(theme.text).frame(width: 96, height: 96).overlay { playSymbol(theme.background, 40) }.contentShape(Circle())
        case .notebook:
            DrawnRing().stroke(ink, style: .init(lineWidth: 3.2, lineCap: .round)).frame(width: 76, height: 76).overlay { playSymbol(ink, 28) }.contentShape(Circle())
        case .print:
            Circle().fill(theme.switchOn).frame(width: 78, height: 78).overlay { playSymbol(ink, 34).offset(x: 3, y: 3) }.contentShape(Circle())
        case .board:
            RoundedRectangle(cornerRadius: 6, style: .continuous).fill(theme.switchOn).frame(width: 74, height: 66).overlay { playSymbol(.black, 32) }.contentShape(Rectangle())
        case .blueprint:
            ZStack {
                Circle().stroke(ink, lineWidth: 2).frame(width: 74, height: 74)
                CrossHair().stroke(ink.opacity(0.7), style: .init(lineWidth: 0.8, dash: [8, 3, 2, 3])).frame(width: 96, height: 96)
                Circle().fill(theme.background).frame(width: 46, height: 46)
                playSymbol(ink, 28)
            }
            .contentShape(Circle())
        default:
            playButton.modifier(ButtonSize(scale: sideScale))
        }
    }

    @ViewBuilder private func lookRow(_ look: SideLook, _ spots: SideSpots, _ grid: SideGrid) -> some View {
        let y = grid.y(spots.row), deck = look == .deck
        Button { toggleLyrics() } label: {
            if deck { MetalKey(symbol: "quote.bubble", width: 110 * grid.across, height: 74 * grid.down) } else { opener("quote.bubble", lit: false) }
        }
        .accessibilityLabel("Lyrics").accessibilityIdentifier("lyricsButton").position(x: grid.x(spots.words), y: y)
        RoutePicker(showDevices: $showDevices).frame(width: 44, height: 44)
            .overlay(alignment: deck ? .leading : .bottom) {
                if let name = model.outputDevice?.name, look != .shelf, look != .board {
                    Text(name).font(.caption2.weight(.semibold)).lineLimit(1).frame(maxWidth: 150).fixedSize().foregroundStyle(deck ? deckInk(look) : softInk).offset(x: deck ? 42 : 0, y: deck ? 0 : 9)
                        .accessibilityHidden(true)
                }
            }
            .position(x: grid.x(spots.route), y: grid.y(spots.routeY ?? spots.row))
        Button { toggleQueue() } label: {
            if deck { MetalKey(symbol: "list.bullet", width: 110 * grid.across, height: 74 * grid.down) } else { opener("list.bullet", lit: false) }
        }
        .accessibilityLabel("Queue").accessibilityIdentifier("queueButton").position(x: grid.x(spots.list), y: y)
    }

    /// Only the photocopier has no colours.
    private var copied: Bool { sideLook == .blocks && theme.id == "photocopy" }

    /// Flat and square, as upright: a print on its page, not a floating card.
    private var flatSide: Bool { theme.coverEdges && theme.layout == .classic && !theme.noCover }

    @ViewBuilder private func sideCover(_ at: SidePlaces) -> some View {
        let radius = sideLook == .marquee || flatSide ? 0 : theme.layout == .fullArt || theme.noCover ? max(10, theme.coverRadius) : theme.coverRadius
        if theme.layout == .disc {
            DiscCover(url: model.coverUrl, spinning: model.audible, arc: theme.seekBar == .arc, clock: model.clock)
                .frame(width: at.cover, height: at.cover)
                .neighborCover(drag: drag, gap: 72, radius: 400, disc: true)
                .offset(x: drag)
                .onTapGesture { if !TouchWatch.shared.moved { showArt = true } }
        } else if let video {
            LoopingVideo(file: video, rate: videoRate)
                .frame(width: at.video.width, height: at.video.height)
                .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                .shadow(color: .black.opacity(0.35), radius: 12, y: 6)
                .offset(x: drag)
                .accessibilityElement().accessibilityLabel("Canvas video").accessibilityIdentifier("canvasArea")
        } else {
            Cover(url: model.coverUrl, radius: radius)
                .modifier(Photocopied(on: copied))
                .frame(width: at.cover, height: at.cover)
                .modifier(CoverDress(theme: theme))
                .overlay { if sideLook == .marquee { Rectangle().strokeBorder(CoverMount.gold, lineWidth: 5) } }
                .neighborCover(drag: drag, gap: 72, radius: radius)
                .shadow(color: .black.opacity(flatSide ? 0 : 0.35), radius: 12, y: 6)
                .scaleEffect(model.audible || model.loading ? 1 : 0.9)
                .animation(.spring(duration: 0.35), value: model.audible)
                .offset(x: drag)
                .onTapGesture { if !TouchWatch.shared.moved { showArt = true } }
                .accessibilityElement()
                .accessibilityLabel("Album cover").accessibilityHint("Shows it full screen").accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("nowPlayingCover")
        }
    }

    private var sideTitle: some View { Boxed { sideTitleParts } }
    @ViewBuilder private var sideTitleParts: some View {
        let marked = currentTrack?.explicit == true, explicit = marked && !theme.coverEdges
        HStack(spacing: 2) {
            LapsTogether { VStack(alignment: theme.titleSide.stack, spacing: theme.titleTags ? 3 : 1) {
                Marquee(text: model.title, font: theme.title(.title3, .title3, grows: false), ticker: theme.titleTicker, laps: theme.titleLaps,
                        hug: theme.titleTags || explicit, caps: theme.titleCaps, side: theme.titleSide.frame)
                    .fontDesign(theme.titleDesign).fontWidth(theme.titleWidth)
                    .tagged(theme.titleTags)
                    .overlay(alignment: .trailing) { if explicit { ExplicitMark(ink: softInk, ground: light ? theme.background : .black.opacity(0.75)).offset(x: 21) } }
                    .padding(.trailing, explicit ? 21 : 0)
                Button {
                    if let track = currentTrack, track.artistId != nil { showGo { model.goToArtist(track) } }
                } label: {
                    HStack(spacing: 6) {
                        if marked, theme.coverEdges { ExplicitMark(ink: softInk, ground: light ? theme.background : .black.opacity(0.75)) }
                        SongLine(model.artist, font: theme.artist(.body, .body)).artistNamed(theme)
                            .foregroundStyle(calm ? softInk : ink.opacity(0.72))
                    }
                        .tagged(theme.titleTags)
                        .fixedSize(horizontal: theme.titleTags, vertical: false)
                }
                .buttonStyle(CleanTapStyle(pressedOpacity: 1))
            } }
            .frame(maxWidth: .infinity, alignment: theme.titleSide.frame)
            .modifier(SlidingNames(slide: slide, side: theme.titleSide.frame) { track in
                besideNames(track, title: theme.title(.title3, .title3, grows: false), artist: theme.artist(.body, .body),
                            spacing: theme.titleTags ? 3 : 1, ink: ink, soft: calm ? softInk : ink.opacity(0.72))
            })
            .contentShape(Rectangle())
            .simultaneousGesture(namesSwipe)
            canvasSwitch.padding(.leading, 8)
            likeButton
            moreMenu.offset(x: 8)
        }
        .frame(height: 48)
    }

    /// The big ones came up against the speed over them.
    private var sideScale: CGFloat {
        switch theme.playButton {
        case .bare: 1
        case .bigRound, .record: 0.72
        case .mark: 0.65
        case .square, .outline, .metal: 0.8
        default: 0.85
        }
    }

    private var sideControls: some View { Boxed { sideControlsParts } }
    @ViewBuilder private var sideControlsParts: some View {
        // The speed stands small between the times; a part being repeated has that place.
        // Around the app's mark it stands right, with shuffle on the left, as upright.
        let row = theme.markRow || theme.ruledRow, speed = !(theme.markRow && !theme.ruled) && !model.mirroring && model.part?.uri != model.uri
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            ScrubBar(clock: model.clock, sings: !speed)
                .environment(\.theme, theme.with {
                    $0.waveScroll = false; $0.waveBubbles = false
                    if $0.seekBar == .mirror { $0.seekBar = .wave } else if $0.seekBar == .arc, $0.layout != .disc { $0.seekBar = .line }
                })
                .overlay(alignment: .bottom) { if speed, !theme.ruled { speedBadge.offset(y: 2) } }
            HStack(spacing: 0) {
                if row { shuffleButton.font(.title3) }
                previousButton.accessibilityIdentifier("previousButton").frame(maxWidth: .infinity)
                mainButton.modifier(ButtonSize(scale: sideScale)).frame(maxWidth: .infinity)
                nextButton.accessibilityIdentifier("nextButton").frame(maxWidth: .infinity)
                if row { repeatButton }
            }
            .buttonStyle(CleanTapStyle(pressedOpacity: 1))
            .padding(.horizontal, row ? -14 : 30)
            .frame(minHeight: 48, maxHeight: theme.playButton == .mark ? 62 : 70)
            // Clear of the speed over it.
            .padding(.top, theme.playButton == .mark || ringed ? 8 : 0)
            if theme.ruled, speed { SpeedLine(open: $showBubble, beside: true) { showSpeed = true }.padding(.top, ringed ? 10 : 2) }
            Spacer(minLength: 0)
            if model.mirroring { RemoteStrip() } else { SystemVolume().frame(height: 30) }
            Spacer(minLength: 0)
        }
        .background { visualizer }
    }

    private func sideInside(_ page: InsidePage) -> some View {
        let parts = QueueParts(scroll: insideScroll, ink: ink, soft: softInk, coverComes: false, like: AnyView(EmptyView()), more: AnyView(EmptyView()), close: closeInside, alone: true)
        return Boxed {
            Group {
                switch page {
                case .queue: QueueView(parts: parts)
                case .lyrics: InsideLyrics(parts: parts, scroll: insideScroll, below: 0)
                }
            }
            .transition(.opacity)
        }
        .cleanTaps(ownMessages: true).environment(\.theme, darkTheme)
    }

    /// With a list open the song's own buttons come down here: pausing never
    /// takes closing the list first.
    private func sideButtons(_ wide: CGFloat) -> some View { Boxed { sideButtonsParts(wide) } }
    @ViewBuilder private func sideButtonsParts(_ wide: CGFloat) -> some View {
        let words = inside == .lyrics, queue = inside == .queue, deck = sideLook == .deck
        // Five keys and a wider one, and where it plays between them.
        let key = max(36, (wide - 44 - 30) / 5.7)
        HStack(spacing: deck ? 6 : 0) {
            Button { toggleLyrics() } label: {
                if deck { MetalKey(symbol: "quote.bubble", width: key, height: 42, sign: 18, down: insideUp && words) } else { opener("quote.bubble", lit: insideUp && words) }
            }
                .accessibilityLabel("Lyrics").accessibilityAddTraits(words ? .isSelected : []).accessibilityIdentifier("lyricsButton")
            Spacer(minLength: 0)
            if insideUp {
                sideTransport(deck ? key : nil).transition(.opacity)
                Spacer(minLength: 0)
            }
            RoutePicker(showDevices: $showDevices).frame(width: 44, height: 44)
                .environment(\.playerInk, deckInk(sideLook))
                .overlay(alignment: .bottom) {
                    if !insideUp, let name = (model.mirroring ? model.elsewhere?.device : nil) ?? model.outputDevice?.name {
                        Text(name).font(.caption2.weight(.semibold)).lineLimit(1).frame(maxWidth: 160).fixedSize().foregroundStyle(deck ? deckInk(sideLook) : softInk).offset(y: 10)
                            .accessibilityHidden(true)
                    }
                }
            if !insideUp { Spacer(minLength: 0) }
            Button { toggleQueue() } label: {
                if deck { MetalKey(symbol: "list.bullet", width: key, height: 42, sign: 18, down: insideUp && queue) } else { opener("list.bullet", lit: insideUp && queue) }
            }
                .accessibilityLabel("Queue").accessibilityAddTraits(queue ? .isSelected : []).accessibilityIdentifier("queueButton")
        }
        .buttonStyle(CleanTapStyle(pressedOpacity: 1))
        .padding(.horizontal, deck ? 0 : -4)
        .frame(height: 44)
    }

    /// Back, pause and next, small; as keys of the deck this wide.
    @ViewBuilder private func sideTransport(_ key: CGFloat?) -> some View {
        let play = model.audible ? "pause.fill" : "play.fill"
        HStack(spacing: key == nil ? 14 : 6) {
            Button { model.previous() } label: {
                if let key { MetalKey(symbol: "backward.fill", width: key, height: 42, sign: 18) } else { Image(systemName: "backward.fill").font(.title3).foregroundStyle(ink).hitTarget() }
            }
            .accessibilityLabel("Previous").accessibilityIdentifier("previousButton")
            Button { model.togglePause() } label: {
                if let key { MetalKey(symbol: play, width: key * 1.7, height: 42, busy: model.loading) } else {
                    Image(systemName: play).font(.title).foregroundStyle(ink).opacity(model.loading ? 0 : 1)
                        .overlay { if model.loading { ProgressView().tint(ink) } }.frame(width: 48, height: 44).contentShape(Rectangle())
                }
            }
            .accessibilityLabel(model.audible ? "Pause" : "Play").accessibilityIdentifier("playPause")
            Button { model.next() } label: {
                if let key { MetalKey(symbol: "forward.fill", width: key, height: 42, sign: 18) } else { Image(systemName: "forward.fill").font(.title3).foregroundStyle(ink).hitTarget() }
            }
            .disabled(!model.canNext).opacity(model.canNext ? 1 : 0.4)
            .accessibilityLabel("Next").accessibilityIdentifier("nextButton")
        }
    }

    private var speedText: String {
        let text = String(format: "%.2f", model.speed).replacingOccurrences(of: #"0$"#, with: "", options: .regularExpression)
        return "\(text)×" + (model.reverb ? " · reverb" : "")
    }

    /// The bottom of the gradient: the theme's own background on dark themes,
    /// near-black on light ones so the white text and buttons stay readable.
    /// Inside the page: dark, or the cover's paper.
    private var darkTheme: Theme { below == nil ? theme.onDark : theme }

    private var floor: Color { theme.scheme == .dark || light ? theme.foot : Color(white: 0.07) }
}

/// The cover sinks into its page where the two are nearly one colour, and
/// ends in a clean line where they aren't.
struct CoverSinks: ViewModifier {
    /// Its top is shaded there already.
    let underClock: Bool
    @Environment(\.theme) private var theme
    @ObservedObject private var cover = CoverTint.shared

    /// As soft above as below: a shorter one showed as a seam.
    nonisolated static func stops(top: Bool, foot: Bool) -> [Gradient.Stop] {
        let head: [Gradient.Stop] = top ? [.init(color: .clear, location: 0), .init(color: .black.opacity(0.72), location: 0.08), .init(color: .black, location: 0.16)]
            : [.init(color: .black, location: 0)]
        return head + (foot ? [.init(color: .black, location: 0.84), .init(color: .black.opacity(0.72), location: 0.92), .init(color: .clear, location: 1)]
            : [.init(color: .black, location: 1)])
    }

    func body(content: Content) -> some View {
        let page = theme.edgePage(cover)
        let stops = Self.stops(top: !underClock && BrightColour.sinks(cover.head, into: page), foot: BrightColour.sinks(cover.foot, into: page))
        content.mask { LinearGradient(stops: stops, startPoint: .top, endPoint: .bottom).padding(.horizontal, -1400) }
    }
}

/// The buttons round the song, smaller or bigger than usual, still from edge to edge.
struct ButtonSize: ViewModifier {
    let scale: CGFloat
    func body(content: Content) -> some View {
        if abs(scale - 1) < 0.01 { content } else { ScaledRow(scale: scale) { content.scaleEffect(scale) } }
    }
}

private struct ScaledRow: Layout {
    let scale: CGFloat
    private func inside(_ proposal: ProposedViewSize) -> ProposedViewSize {
        ProposedViewSize(width: proposal.width.map { $0 / scale }, height: proposal.height.map { $0 / scale })
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let size = subviews.first?.sizeThatFits(inside(proposal)) ?? .zero
        return CGSize(width: min(size.width * scale, proposal.width ?? .infinity), height: size.height * scale)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: CGPoint(x: bounds.midX, y: bounds.midY), anchor: .center,
                              proposal: ProposedViewSize(width: bounds.width / scale, height: bounds.height / scale))
    }
}

/// The bar under the cover: drag to seek.
struct ScrubBar: View {
    /// Where a drag on the sliding waveform (three screens long) lands:
    /// dragging left moves on, right goes back, never past either end.
    static func scrolledTo(from ms: Double, drag: CGFloat, width: CGFloat, total: Double) -> Double {
        min(total, max(0, ms - Double(drag / max(1, width * 3)) * total))
    }

    @EnvironmentObject private var model: AppModel
    @Environment(\.theme) private var theme
    @Environment(\.playerInk) private var ink
    @ObservedObject var clock: PlaybackClock
    /// Says when Karaoke is on, unless that is said elsewhere.
    var sings = true
    /// Drawn as part of a page of its own (SideLook), this high.
    var face: SideLook? = nil
    var high: CGFloat = 44
    /// The times stand this much lower than usual.
    var low: CGFloat = 0
    @State private var dragging = false
    @State private var value: Double = 0
    @State private var startMs: Double = 0
    @State private var aim = TouchAim.asking
    @State private var since = Date()
    @GestureState private var touching = false
    @ObservedObject private var lyrics = LyricsStore.shared

    /// The finger left, or its touch turned out to be the page's.
    private func letGo() {
        if dragging { withAnimation(.easeOut(duration: 0.12)) { dragging = false } }
        ControlDrag.asking = false
        ControlDrag.active = false
    }

    private func time(_ text: String) -> some View {
        Text(text).font(.footnote.weight(.medium)).monospacedDigit().foregroundStyle(ink.opacity(0.8)).fixedSize()
    }

    /// Where in the song the finger is.
    private func place(_ g: DragGesture.Value, own: SideLook?, style: SeekBarStyle, width: CGFloat, total: Double) -> Double {
        // Drag the waveform itself: left moves on, right goes back.
        if theme.waveScroll && style == .mirror { return ScrubBar.scrolledTo(from: startMs, drag: g.translation.width, width: width, total: total) }
        return total * SideTrack.place(own, g.location, CGSize(width: width, height: high))
    }

    private var showsBubbles: Bool { theme.waveBubbles && theme.waveScroll && theme.seekBar == .mirror }
    private var mirrorHeight: CGFloat { (theme.waveScroll ? SeekTrack.slidingHeight : 64) + (showsBubbles && lyrics.synced ? 38 : 0) }

    /// The song's synced lines for the lyric lane; none without synced lyrics.
    private func bubbleLines(total: Double) -> [LyricSpan] {
        guard showsBubbles, lyrics.synced else { return [] }
        return LyricSpan.from(lyrics.lines, totalMs: total)
    }

    /// Spotify's scrubber: a thin bar with a small dot that grows while you
    /// drag. The whole 44 pt tall strip takes the finger, not just the dot.
    var body: some View {
        let total = max(1, model.durationMs)
        let shown = dragging ? value : clock.ms
        // The arc is drawn around the disc; anywhere else it falls back to a line.
        let style: SeekBarStyle = theme.seekBar == .arc && theme.layout != .disc ? .line : theme.seekBar
        let own = face?.drawsTrack == true ? face : nil, beside = face?.timesBeside == true
        VStack(spacing: 2) {
            HStack(spacing: 12) {
            if beside { time(Int(shown).clock) }
            GeometryReader { geo in
                let width = geo.size.width
                let x = width * min(1, max(0, shown / total))
                Group {
                if let own {
                    SideTrack(look: own, fraction: min(1, max(0, shown / total)), dragging: dragging, loading: model.loading, bars: model.waveform,
                              accent: own == .deck ? DeckDisplay.ink : theme.switchOn, ink: ink, label: "\(Int(shown).clock) | \(Int(total).clock)")
                        .frame(height: high)
                } else {
                SeekTrack(style: style, fraction: min(1, max(0, shown / total)), width: width,
                          dragging: dragging, loading: model.loading, bars: model.waveform, accent: theme.switchOn,
                          label: "\(Int(shown).clock) \(theme.waveScroll ? "|" : "/") \(Int(total).clock)", scroll: theme.waveScroll, plain: theme.chrome == .handset, tinted: theme.playButton == .mark,
                          bubbles: bubbleLines(total: total))
                    .frame(height: style == .mirror ? mirrorHeight : 44)
                }
                }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .updating($touching) { _, on, _ in on = true }
                    .onChanged { g in
                        if aim == .asking {
                            if !dragging {
                                startMs = clock.ms; value = startMs; since = g.time
                                ControlDrag.asking = true
                                withAnimation(.easeOut(duration: 0.12)) { dragging = true }
                            }
                            aim = TouchAim.of(along: g.translation.width, across: g.translation.height, held: g.time.timeIntervalSince(since))
                            if aim == .passing { letGo() }
                            if aim == .ours { ControlDrag.asking = false; ControlDrag.active = true }
                        }
                        if aim == .ours { value = place(g, own: own, style: style, width: width, total: total) }
                    }
                    .onEnded { g in
                        // Never moved: a tap, there.
                        if aim != .passing { model.seek(toMs: place(g, own: own, style: style, width: width, total: total)) }
                        letGo()
                        aim = .asking
                    })
                // Also when iOS took the touch over: the time stood still for good.
                .onChange(of: touching) { _, on in if !on { letGo(); aim = .asking } }
            }
            .frame(height: own != nil ? high : style == .mirror ? mirrorHeight : style == .arc ? 0 : 44)
            .opacity(style == .arc ? 0 : 1)
            .accessibilityElement()
            .accessibilityLabel("Song position")
            .accessibilityValue(Int(shown).clock)
            .accessibilityAdjustableAction { direction in
                let step = 10_000.0
                model.seek(toMs: min(total, max(0, clock.ms + (direction == .increment ? step : -step))))
            }
            .task(id: model.uri + (showsBubbles ? "+" : "")) { if showsBubbles { await lyrics.load(model: model) } }
            if beside { time(Int(model.durationMs).clock) }
            }
            if beside || own == .poster {
                // The times are at its ends, or drawn on it.
                PartPill().frame(height: model.part?.uri == model.uri ? 20 : 0)
            } else if style != .mirror {
                HStack {
                    Text(Int(shown).clock)
                    Spacer()
                    if !dragging { PartPill().frame(height: 14) }
                    if sings { SingWord().fontWeight(.semibold) }
                    Spacer()
                    // The song's length, as in Spotify, or what is left of it.
                    Text(theme.chrome == .handset ? "-" + Int(max(0, model.durationMs - shown)).clock : Int(model.durationMs).clock)
                }
                .font(theme.litRoom ? .footnote.weight(.medium) : theme.playButton == .mark ? .caption.weight(.medium) : .caption)
                .foregroundStyle(ink.opacity(theme.playButton == .mark || theme.litRoom ? 0.9 : 0.72)).monospacedDigit()
                .offset(y: style == .arc ? 0 : own != nil ? 2 : low - 8)
            } else {
                // The times are drawn on this waveform.
                PartPill().frame(height: model.part?.uri == model.uri ? 30 : 0)
                if sings { SingWord().font(.caption.weight(.semibold)).foregroundStyle(ink.opacity(0.72)) }
            }
        }
    }
}

/// The lyrics card at the foot of Now Playing: the lines glide as they are sung.
struct LyricsPreview: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.theme) private var theme
    @ObservedObject var clock: PlaybackClock
    @ObservedObject private var lyrics = LyricsStore.shared
    @Environment(\.playerInk) private var ink
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Lyrics").font(.footnote.weight(.bold))
                if lyrics.loading {
                    Text("Looking for lyrics…").font(.title3.weight(.bold)).foregroundStyle(ink.opacity(0.7))
                        .frame(maxWidth: .infinity, minHeight: 66, alignment: .topLeading)
                } else if lyrics.lines.isEmpty {
                    Text("No lyrics found").font(.title3.weight(.bold)).foregroundStyle(ink.opacity(0.7))
                        .frame(maxWidth: .infinity, minHeight: 66, alignment: .topLeading)
                } else if lyrics.synced {
                    // The line being sung at the top, as everywhere else (it
                    // used to show the next line when the lane was on).
                    GlideLyrics(lyrics: lyrics, clock: clock, fontSize: 21, spacing: 8, anchor: 0, interactive: false, fadeTop: false)
                        .id(lyrics.turn)
                        .frame(height: 78)
                        .allowsHitTesting(false)
                } else {
                    Text(lyrics.lines.first(where: { !$0.text.isEmpty })?.text ?? "")
                        .font(.title3.weight(.bold)).lineLimit(2)
                        .frame(maxWidth: .infinity, minHeight: 66, alignment: .topLeading)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background(ink == .white ? .black.opacity(0.28) : ink.opacity(0.09), in: RoundedRectangle(cornerRadius: theme.oneShape ? min(theme.coverRadius, 12) : 12, style: .continuous))
        }
        .buttonStyle(CleanTapStyle(pressedOpacity: 1))
        // Not every line of the song in one breath.
        .accessibilityLabel("Lyrics")
        .accessibilityHint("Opens the words")
        .task(id: model.uri) { await lyrics.load(model: model) }
    }
}


/// Where the sound goes: shows the device it's playing on (headphones,
/// AirPods, a speaker, the car, AirPlay, or the phone), in the theme's own
/// accent when it isn't the phone. Tapping opens Apple's output picker.
struct RoutePicker: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    /// Kept by the page: a button that moves would take an open sheet with it.
    @Binding var showDevices: Bool
    /// Beside the picture, or under it.
    var name: String?
    var under = false
    /// It's the other device that plays.
    var away = false
    @Environment(\.playerInk) private var ink

    var body: some View {
        let device = model.outputDevice
        Button { Haptics.tick(); showDevices = true } label: {
            let layout = under ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 6))
            layout {
                Image(systemName: away ? "desktopcomputer" : device?.icon ?? ThisDevice.icon)
                    // Small enough under it for two lines of name in a row's height.
                    .font(.system(size: name == nil ? 17 : under ? 13 : 15, weight: .semibold))
                if let name { Text(name).font((under ? Font.caption2 : .caption).weight(.semibold)).lineLimit(under ? 2 : 1).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true) }
            }
                .foregroundStyle(name == nil && device == nil || theme.calmPlayer && !theme.markRow ? ink : theme.switchOn)
                .contentTransition(.symbolEffect(.replace))
                .frame(maxWidth: name == nil ? .infinity : nil, minHeight: 44, maxHeight: name == nil ? .infinity : 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(CleanTapStyle(pressedOpacity: 1))
        .accessibilityLabel(away && name != nil ? "Playing on \(name ?? ""). Choose where to play" : device.map { "Playing on \($0.name). Choose where to play" } ?? "Playing on this \(ThisDevice.name). Choose where to play")
        .accessibilityIdentifier("outputPicker")
        .animation(.easeInOut(duration: 0.2), value: device)
    }
}

struct ApplePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = .clear
        view.activeTintColor = .clear
        view.prioritizesVideoDevices = false
        return view
    }
    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}

/// Shuffle or repeat: coloured and with a dot under it when on, so "on" shows
/// even on a theme whose accent is white.
struct ModeIcon: View {
    let symbol: String
    let on: Bool
    let color: Color
    var off: Color = .white

    var body: some View {
        Image(systemName: symbol)
            .foregroundStyle(on ? color : off)
            .overlay(alignment: .bottom) {
                Circle().fill(on ? color : .clear).frame(width: 4, height: 4).offset(y: 9)
            }
            .hitTarget()
    }
}


extension View {
    /// Text printed on a solid black strip, as an upload page labels its art.
    @ViewBuilder func tagged(_ on: Bool) -> some View {
        if on {
            self.padding(.horizontal, 6).padding(.vertical, 2)
                .background(Color.black.opacity(0.88))
        } else {
            self
        }
    }
}


/// The full-screen art, drifting with the song on themes that ask for it.
/// Watches the song clock itself so Now Playing doesn't redraw every tick.
struct DriftingArt: View {
    @ObservedObject var clock: PlaybackClock
    let url: String?
    let floor: Color
    let on: Bool
    let durationMs: Double
    var fills = false

    var body: some View {
        FullArtBackground(url: url, floor: floor, drift: on ? clock.ms / max(1, durationMs) : nil, fills: fills)
            .animation(.linear(duration: 0.15), value: clock.ms)
    }
}


/// Controls out of the way while a Canvas is watched.
private struct Faded: ViewModifier {
    @Binding var on: Bool
    func body(content: Content) -> some View {
        content.opacity(on ? 0 : 1).allowsHitTesting(!on).accessibilityHidden(on)
            // A tap where they were brings them back; it presses nothing.
            .overlay {
                if on {
                    Color.clear.contentShape(Rectangle())
                        .onTapGesture { withAnimation(.easeInOut(duration: 0.25)) { on = false } }
                }
            }
    }
}

/// While Now Playing is pulled down, the app shows behind it.
private struct ClearBehind: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        if on { content.presentationBackground(.clear) } else { content }
    }
}

private struct PlayerScrollKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}


/// While the cover is dragged sideways, the song it would change to slides
/// in beside it, like Spotify: the next song's cover to the right when
/// dragging left, the one before to the left when dragging right.
struct NeighborCover: ViewModifier {
    @EnvironmentObject private var model: AppModel
    let drag: CGFloat
    let gap: CGFloat
    let radius: CGFloat
    var fill = false
    var disc = false
    @Environment(\.theme) private var theme

    func body(content: Content) -> some View {
        content.overlay {
            GeometryReader { geo in
                if drag != 0, let track = model.beside(next: drag < 0) {
                    Group {
                        if disc {
                            // As big as the one it follows, inside the ring's room.
                            DiscFace(style: theme.discStyle) { Cover(url: track.cover, radius: 0) }
                                .padding(theme.seekBar == .arc ? 30 : 8)
                        } else {
                            Cover(url: track.cover, radius: radius)
                                .aspectRatio(contentMode: fill ? .fill : .fit)
                        }
                    }
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                        .offset(x: drag < 0 ? geo.size.width + gap : -(geo.size.width + gap))
                        .accessibilityIdentifier(drag < 0 ? "nextCover" : "previousCover")
                }
            }
            .allowsHitTesting(false)
        }
    }
}

extension View {
    func neighborCover(drag: CGFloat, gap: CGFloat, radius: CGFloat, fill: Bool = false, disc: Bool = false) -> some View {
        modifier(NeighborCover(drag: drag, gap: gap, radius: radius, fill: fill, disc: disc))
    }
}


/// Under Now Playing while another device plays: its volume, and Continue
/// here (speed, reverb and EQ only work on this phone, so they're hidden).
struct RemoteStrip: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @State private var volume: Double?
    @Environment(\.playerInk) private var ink

    var body: some View {
        if let e = model.elsewhere {
            VStack(spacing: 10) {
                if let level = e.volume {
                    HStack(spacing: 10) {
                        Image(systemName: "speaker.fill").font(.caption)
                        Slider(value: Binding(get: { volume ?? Double(level) }, set: { volume = $0 }), in: 0...100) { editing in
                            if !editing { volume = nil }
                        }
                        .tint(ink)
                        .onChange(of: volume) { _, v in if let v { model.setVolumeElsewhere(Int(v)) } }
                        .accessibilityLabel("Volume on \(e.device)")
                        .accessibilityIdentifier("remoteVolume")
                        Image(systemName: "speaker.wave.3.fill").font(.caption)
                    }
                    .foregroundStyle(ink.opacity(0.8))
                }
                Button { Task { await model.takeOverElsewhere() } } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "desktopcomputer").accessibilityHidden(true)
                        Text("Playing on \(e.device)").lineLimit(1)
                        Spacer(minLength: 6)
                        Text("Continue here").fontWeight(.bold)
                        Image(systemName: "iphone.and.arrow.forward")
                    }
                    .font(.footnote.weight(.semibold))
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .foregroundStyle(theme.switchOn.ink(preferring: .black))
                    .background(theme.switchOn, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(CleanTapStyle(pressedOpacity: 0.7))
                .accessibilityIdentifier("remoteContinueHere")
            }
        }
    }
}
