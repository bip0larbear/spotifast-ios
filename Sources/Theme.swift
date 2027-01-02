import SwiftUI

/// One look for the whole app. Every screen reads its colors and shapes from
/// the theme in the environment, so a new look is one new `Theme` value.
struct Theme: Identifiable, Equatable {
    private(set) var id: String
    private(set) var name: String
    let detail: String
    /// Screen background.
    var background: Color
    /// Tiles, chips, search field.
    var tile: Color
    /// Grouped rows in sheets.
    var group: Color
    var text: Color
    var dim: Color
    var tabBar: Color
    /// Links and checkmarks in sheets (iOS blue).
    var link: Color
    var switchOn: Color
    /// Whether Now Playing and the mini player take their color from the cover.
    let tintsFromCover: Bool
    let tileRadius: CGFloat
    let coverRadius: CGFloat
    var scheme: ColorScheme
    /// The app's type style: default, rounded, serif or monospaced.
    var fontDesign: Font.Design = .default
    /// Narrow or wide letters; nil is the usual width.
    var fontWidth: Font.Width? = nil
    /// All words smaller or bigger than the phone's own size (ThemeLooks.swift).
    var textSize: TextSize = .regular
    /// How the song position is drawn on Now Playing.
    var seekBar: SeekBarStyle = .line
    /// What moves with the music behind the buttons, and on the mini player too.
    var visualizer: VisualizerStyle = .none
    var miniVisualizer: Bool = false
    /// How Now Playing is laid out.
    var layout: PlayerLayout = .classic
    /// What the Disc layout spins: a CD or a record.
    var discStyle: DiscStyle = .cd
    /// The play button on Now Playing.
    var playButton: PlayButtonStyle = .white
    /// Frosted glass for the mini player, play button and pills (Liquid Glass on iOS 26).
    var glass: Bool = false
    /// Where Now Playing puts the song title and artist.
    var titleSpot: TitleSpot = .belowCover
    /// Title and artist printed on solid black strips, like an upload page.
    var titleTags: Bool = false
    /// The title and artist in the theme's own words' colour on a dark player,
    /// instead of white.
    var titleColoured: Bool = false
    /// A long title runs past like a ticker, without stopping, instead of
    /// waiting and sliding back.
    var titleTicker: Bool = false
    /// A long title goes all the way round, resting each time it's back.
    var titleLaps: Bool = false
    /// The mini player and tabs draw together while you scroll down.
    var barFolds: Bool = false
    /// Now Playing grows out of the mini player instead of sliding up.
    var playerGrows: Bool = false
    /// The queue opens as part of Now Playing, on the cover's colours, not as a page over it.
    var queueInside: Bool = false
    /// Behind the song: the cover's average colour, quiet and dark, and small marks in a pale shade of it.
    var calmPlayer: Bool = false
    /// Artist pages: a tall picture, the name and a big play button in the middle.
    var artistMiddle: Bool = false
    /// The photo, or the stickers, clear on top of Home (HomeTop.swift).
    var homeArt: Bool = false
    /// Home lies in the playing cover's colour at the top, its covers as round as the rest.
    var homeWash: Bool = false
    /// The cover fills Now Playing's top from edge to edge, over one plain colour of its own.
    var coverEdges: Bool = false
    /// Near black, lit by the cover's own colours out of focus (RoomLight.swift). Dark themes only.
    var litRoom: Bool = false
    /// The speed on a ruler under the buttons, always there.
    var speedLine: Bool = false
    /// The like button's picture; nil is the usual one (`mark`).
    var likeMark: LikeMark? = nil
    /// Now Playing's background is the cover itself, blurred and dimmed.
    var artBlur: Bool = false
    /// Your own picture behind the pages (OwnPicture), and how much of the
    /// background colour lies over it.
    var picture: String?
    var pictureFade: Double = OwnPicture.usualFade
    var pictureSpot = PictureSpot()
    /// The letters of titles, their size on Now Playing and pages, and
    /// whether they're all capitals (TitleType.swift).
    var titleFace: TitleFace = .same
    var artistFace: TitleFace = .same
    /// How Now Playing is set out on a phone on its side (SideLook.swift).
    var sideLook: SideLook = .split
    /// The cover's print, and how many degrees it and the title are turned.
    var coverInk: CoverInk = .natural
    var coverTurn: Double = 0
    var titleTurn: Double = 0
    var titleSize: TitleSize = .regular
    var titleCaps: Bool = false
    /// Fine specks over everything, as on old paper.
    var grain: Bool = false
    /// How worn the grain makes it: specks at first, then scratches and folds.
    var wear: Double = Grain.usual
    /// The background fades into this towards the foot of the screen.
    var fadeTo: Color?
    var foot: Color { fadeTo ?? background }
    /// Big cover, but small, above the title: for a picture behind it.
    var smallCover: Bool = false
    /// The cover made smaller and moved by hand; and no cover at all.
    var coverOwn: CoverPlace?
    var noCover: Bool = false
    var coverPlace: CoverPlace? {
        switch layout {
        case .classic: noCover ? nil : coverOwn ?? (smallCover ? .small : nil)
        // Under a bent title a disc is smaller too.
        case .disc: coverOwn
        case .fullArt: nil
        }
    }
    /// Shapes, frames and words laid on by hand (ThemeLayers.swift).
    var layers: [ThemeLayer] = []
    /// How your picture is printed (PhotoMoods.swift).
    var pictureLook: PictureLook = .natural
    /// The side the song's title stands on, and whether a long one goes on
    /// over more lines instead of rolling past.
    var titleSide: TitleSide = .left
    var titleWraps: Bool = false
    /// Now Playing as light as the pages, on a light theme; dark otherwise.
    var lightPlayer: Bool = false
    var lightPlaying: Bool { lightPlayer && scheme == .light && layout != .fullArt && !artBlur && !calmPlayer && chrome != .uploadPage }
    /// Only on a dark player that shows the theme's colour, where its words were made to be read.
    var colouredTitle: Bool { titleColoured && scheme == .dark && layout != .fullArt && !artBlur && !calmPlayer }
    /// How "…" and the sleep timer open: iOS's own menus, or the app's own
    /// sheets with big rows, as Spotify does.
    var menus: MenuStyle = .native
    /// Where Now Playing's own buttons sit. `.uploadPage`: a round close
    /// button at the top right, the art in a rounded card, and like, share,
    /// queue and "…" in one row at the bottom (SoundCloud-like).
    var chrome: PlayerChrome = .standard
    /// The lyric being sung, big, between the cover and the title (Spotify).
    var liveLyric: Bool = false
    /// The waveform slides under a playhead fixed mid-screen (SoundCloud).
    var waveScroll: Bool = false
    /// The full-screen art (or Canvas video) slowly pans and zooms over the
    /// song (SoundCloud).
    var artDrift: Bool = false
    /// A lyric lane over the sliding waveform, where SoundCloud shows
    /// comments: a segment per line, as long as the line lasts, the sung one
    /// lit with its words above. Needs `waveScroll`.
    var waveBubbles: Bool = false
    /// The art is the play button: a tap plays or pauses, a swipe skips, and
    /// the usual buttons show over it while paused. See `tapsArt`.
    var tapToPlay: Bool = false
    /// The mini player is a pill, with the song's progress round its play button.
    var pillMini: Bool = false
    /// The pages outside Now Playing, see ScreenStyles.swift.
    var home: HomeStyle = .tiles
    var library: LibraryStyle = .tabs
    var rows: RowStyle = .regular
    var tabs: TabsStyle = .chips
    var header: HeaderStyle = .wash
    var bar: BarStyle = .labels
    var headings: HeadingStyle = .bold
    /// Thin lines between rows.
    var rowLines: Bool = false
    /// Song rows show their length.
    var songLengths: Bool = false
    /// The moving bars of the song playing lie on its cover, not by its name.
    var coverBars: Bool = false
    /// Every other row of a list is a shade darker.
    var stripes: Bool = false
    /// Now Playing's cover stands on a shiny floor (Big cover layout).
    var reflection: Bool = false
    /// Your picture as bright as it is, dark only behind the words and buttons.
    var pictureLit: Bool = false
    var pictureForm = PhotoForm.full
    /// Now Playing without its timeline, and with small icons in place of the speed, the device and the words.
    var noSeek: Bool = false
    var quiet: Bool = false
    /// The usual title line is gone: a layer says it.
    var noTitle: Bool = false
    /// The buttons round the song, 0 to 1 from small to big; nil is their usual size.
    var buttonSize: Double? = nil
    /// The biggest is what the smallest iPhone's width has room for.
    var buttonScale: CGFloat { buttonSize.map { 0.7 + 0.54 * CGFloat(min(max($0, 0), 1)) } ?? 1 }
    static let usualButtons = 0.3 / 0.54
    /// Where the timeline and the buttons stand: 0 is far up, over the cover;
    /// lower than usual they change places with the row under them (`low`).
    /// nil is their usual place.
    var seekPlace: Double? = nil
    var buttonsPlace: Double? = nil
    /// Where Play sits; back and next stay together beside it.
    var buttonsSide = TitleSide.middle
    static let usualPlace = 0.8, placeRoom = 0.5
    /// How far up from the usual place, for the screen's height. Never up to the top bar.
    static func shift(_ place: Double?) -> CGFloat { place.map { CGFloat(min(max($0, 0), usualPlace) - usualPlace) * placeRoom / usualPlace } ?? 0 }
    /// Under the row that's usually below: there is no free room there, so
    /// moved down only a little it lay over that row's buttons.
    static func low(_ place: Double?) -> Bool { (place ?? 0) > usualPlace + 0.05 }
    /// The place after a drag, for the screen's height. Close to the usual one it is that.
    static func place(_ from: Double?, moved: CGFloat) -> Double? {
        let to = min(max((from ?? usualPlace) + Double(moved) * usualPlace / placeRoom, 0), 1)
        return abs(to - usualPlace) < 0.03 ? nil : to
    }
    /// Title and song position in a pale display (Line seek bar).
    var display: Bool = false
    /// The phone's volume, under the buttons.
    var volumeBar: Bool = false
    /// Thin outlined symbols in the tab bar, filled for the tab you're on.
    var outlineIcons: Bool = false
    /// The small player and the play buttons take the covers' corners.
    var oneShape: Bool = false
    /// Themes with a light and a dark look share a family id ("ember"); the
    /// picker shows them as one tile and the Appearance setting picks the look.
    var family: String? = nil
    /// Colours that follow the song's cover instead of a fixed colour.
    var coverRoles: Set<CoverRole> = []

    /// `tapToPlay` needs the art behind the whole card.
    var tapsArt: Bool { tapToPlay && chrome == .uploadPage && layout == .fullArt }

    /// Spotify's plus and tick for saving, not a heart.
    var ticks: Bool { menus == .sheet && chrome == .standard }

    /// The same theme with some parts swapped.
    func with(_ change: (inout Theme) -> Void) -> Theme {
        var copy = self
        change(&copy)
        return copy
    }

    /// One look of a theme that has two.
    func called(_ id: String, _ name: String) -> Theme {
        var copy = self
        copy.id = id
        copy.name = name
        return copy
    }

    /// For sheets over Now Playing, which is dark in every theme: a light
    /// theme's dark text can't be read there.
    var onDark: Theme {
        guard scheme != .dark else { return self }
        let accent = Self.seenOnDark(switchOn)
        return Theme.midnight.with { $0.switchOn = accent; $0.link = accent }
    }

    /// A light theme's own accent, lighter when it would sink into a dark page (black, navy).
    static func seenOnDark(_ accent: Color) -> Color {
        let colour = UIColor(accent)
        guard CalmColours.lightness(colour) < 0.18 else { return accent }
        let c = CalmColours.parts(colour)
        return Color(hue: Double(c.hue), saturation: Double(min(0.55, c.strong)), brightness: Double(max(0.74, c.bright)))
    }

    /// The default: dark, big art, tiles.
    static let midnight = Theme(
        id: "midnight",
        name: "Midnight",
        detail: "Dark, big art, tiles",
        background: Color(red: 0.07, green: 0.07, blue: 0.07),
        tile: Color(red: 0.165, green: 0.165, blue: 0.165),
        group: Color(red: 0.173, green: 0.173, blue: 0.18),
        text: .white,
        dim: Color(red: 0.655, green: 0.655, blue: 0.655),
        tabBar: Color(red: 0.07, green: 0.07, blue: 0.07).opacity(0.94),
        link: Color(red: 0.251, green: 0.612, blue: 1.0),
        switchOn: Color(red: 0.188, green: 0.82, blue: 0.345),
        tintsFromCover: true,
        tileRadius: 6,
        coverRadius: 8,
        scheme: .dark,
        menus: .sheet,
        liveLyric: true
    )

    /// The player surfaces keep white text, so on a light theme they stay dark.
    var playerBase: Color { scheme == .dark ? tile : Color(white: 0.16) }
    /// The small player: light where Now Playing is, with the theme's own words.
    var miniLight: Bool { lightPlaying && !glass }
    var miniInk: Color { miniLight || glass && scheme == .light ? text : .white }

    private static func rgb(_ hex: UInt32) -> Color {
        Color(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }

    private static func make(_ id: String, _ name: String, _ detail: String, bg: UInt32, tile: UInt32, text: UInt32, dim: UInt32,
                             accent: UInt32, cover: Bool, radius: CGFloat, dark: Bool) -> Theme {
        Theme(id: id, name: name, detail: detail, background: rgb(bg), tile: rgb(tile), group: rgb(tile), text: rgb(text), dim: rgb(dim),
              tabBar: rgb(bg).opacity(0.94), link: rgb(accent), switchOn: rgb(accent), tintsFromCover: cover,
              tileRadius: radius, coverRadius: radius, scheme: dark ? .dark : .light)
    }

    static let spotifast = make("spotifast", "Spotifast Green", "Green on charcoal, soft corners, live waveform", bg: 0x0E0F12, tile: 0x1A1C21, text: 0xF2F3F5,
                                dim: 0x9AA0A6, accent: 0x1ED760, cover: true, radius: 12, dark: true)
        .with { $0.fontDesign = .rounded; $0.seekBar = .wave; $0.playButton = .bigRound; $0.menus = .sheet }
    // Afterglow, the app's own: a dark room that the cover lights. What this app does best, the
    // speed, has a ruler of its own that moves with the music; the words are huge.
    static let cover = make("cover", "Afterglow", "Your cover lights the room, and the speed is always at hand", bg: 0x0B0B0C, tile: 0x1D1D20, text: 0xFFFFFF,
                            dim: 0xC8C8CE, accent: 0x1ED760, cover: true, radius: 12, dark: true)
        .with { $0.playButton = .bare; $0.chrome = .handset; $0.calmPlayer = true; $0.queueInside = true; $0.likeMark = .plus
                $0.titleSize = .large; $0.litRoom = true; $0.speedLine = true; $0.home = .now; $0.homeWash = true; $0.header = .centered
                $0.coverRoles = [.accent] }
    // Ember: a creator's upload page. Flat, square-ish, the waveform is the star.
    static let emberNight = make("ember-night", "Ember · Night", "Orange on black, tall mirrored waveform", bg: 0x111111, tile: 0x1E1E1E, text: 0xFFFFFF,
                                      dim: 0xA0A0A0, accent: 0xFF5500, cover: false, radius: 2, dark: true)
        .with { $0.seekBar = .mirror; $0.playButton = .bigRound; $0.layout = .fullArt
                $0.titleSpot = .top; $0.titleTags = true; $0.titleTicker = true; $0.menus = .sheet; $0.chrome = .uploadPage; $0.waveScroll = true; $0.artDrift = true; $0.waveBubbles = true
                $0.tapToPlay = true; $0.pillMini = true; $0.tabs = .line; $0.home = .feed; $0.library = .plain; $0.rows = .roomy; $0.header = .banner; $0.songLengths = true; $0.coverBars = true; $0.outlineIcons = true }
    static let emberDay = make("ember-day", "Ember · Day", "Orange on white, tall mirrored waveform", bg: 0xFFFFFF, tile: 0xF2F2F2, text: 0x222222,
                                    dim: 0x888888, accent: 0xFF5500, cover: false, radius: 2, dark: false)
        .with { $0.seekBar = .mirror; $0.playButton = .bigRound; $0.layout = .fullArt
                $0.titleSpot = .top; $0.titleTags = true; $0.titleTicker = true; $0.menus = .sheet; $0.chrome = .uploadPage; $0.waveScroll = true; $0.artDrift = true; $0.waveBubbles = true
                $0.tapToPlay = true; $0.pillMini = true; $0.tabs = .line; $0.home = .feed; $0.library = .plain; $0.rows = .roomy; $0.header = .banner; $0.songLengths = true; $0.coverBars = true; $0.outlineIcons = true }
    // Studio: a 2000s desktop music library. Brushed graphite or silver,
    // frosted panels, the song in a pale display, metal buttons, covers on a
    // shiny floor, striped lists.
    static let studioNight = make("studio-night", "Studio · Night", "Graphite desktop library, pale display, metal buttons", bg: 0x1A1B1F, tile: 0x2B2D33, text: 0xF4F5F7,
                                  dim: 0x9A9DA6, accent: 0x4FA3FF, cover: false, radius: 10, dark: true)
        .with { $0.glass = true; $0.playButton = .metal; $0.display = true; $0.reflection = true; $0.stripes = true; $0.volumeBar = true
                $0.tabs = .buttons; $0.home = .list; $0.rows = .compact; $0.header = .split; $0.bar = .metal; $0.headings = .small; $0.songLengths = true }
    static let studioDay = make("studio-day", "Studio · Day", "Silver desktop library, pale display, metal buttons", bg: 0xEDEEF1, tile: 0xDCDEE3, text: 0x1C1C1E,
                                dim: 0x5E6068, accent: 0x1E6FD9, cover: false, radius: 10, dark: false)
        .with { $0.glass = true; $0.playButton = .metal; $0.display = true; $0.reflection = true; $0.stripes = true; $0.volumeBar = true
                $0.tabs = .buttons; $0.home = .list; $0.rows = .compact; $0.header = .split; $0.bar = .metal; $0.headings = .small; $0.songLengths = true }
    // Photocopy: a zine. Black and white, typewriter type, hard corners.
    static let photocopy = make("photocopy", "Photocopy", "Black and white zine, typewriter type, blocks", bg: 0x000000, tile: 0x141414, text: 0xFFFFFF,
                                dim: 0xAAAAAA, accent: 0xFFFFFF, cover: false, radius: 0, dark: true)
        .with { $0.seekBar = .blocks; $0.fontDesign = .monospaced
                $0.tabs = .buttons; $0.home = .list; $0.rows = .compact; $0.header = .split; $0.bar = .words; $0.headings = .rule; $0.rowLines = true }
    // Red and black: a velvet stage. Full-screen art, serif, a bead bar.
    static let redBlack = make("redblack", "Red and black", "Velvet stage: full-screen art, serif, beads", bg: 0x0A0505, tile: 0x1F0A0C, text: 0xF5E9E9,
                               dim: 0xA88A8C, accent: 0xE11D2E, cover: false, radius: 2, dark: true)
        .with { $0.seekBar = .dots; $0.fontDesign = .serif; $0.layout = .fullArt
                $0.tabs = .line; $0.home = .covers; $0.library = .plain; $0.rows = .roomy; $0.header = .banner }

    // Glass: a modern phone music app. A big rounded cover on its own blurred
    // colours, plain symbol controls, a thin seek line, Liquid Glass panels.
    static let glassTheme = Theme(
        id: "glass", name: "Glass", detail: "Big cover on blurred art, plain controls, volume, Liquid Glass",
        background: midnight.background, tile: midnight.tile, group: midnight.group, text: .white, dim: midnight.dim,
        tabBar: midnight.tabBar, link: midnight.link, switchOn: Color(red: 1, green: 0.27, blue: 0.42), tintsFromCover: true,
        tileRadius: 12, coverRadius: 12, scheme: .dark, fontDesign: .default,
        seekBar: .line, layout: .classic, playButton: .bare, glass: true, artBlur: true)
        .with { $0.chrome = .handset; $0.volumeBar = true; $0.coverBars = true
                $0.tabs = .buttons; $0.home = .covers; $0.library = .menu; $0.header = .centered; $0.bar = .floating; $0.rowLines = true }
    static let disc = make("disc", "Disc", "A spinning round cover with an arc seek bar", bg: 0x101014, tile: 0x1E1E26, text: 0xFFFFFF,
                           dim: 0x9A9AA8, accent: 0x8B7CFF, cover: true, radius: 12, dark: true)
        .with { $0.layout = .disc; $0.seekBar = .arc; $0.playButton = .bigRound
                $0.home = .covers; $0.library = .menu; $0.header = .centered; $0.bar = .floating }

    static let builtIn: [Theme] = [cover, midnight, spotifast,
                                   emberNight.with { $0.family = "ember" }, emberDay.with { $0.family = "ember" },
                                   studioNight.with { $0.family = "studio" }, studioDay.with { $0.family = "studio" },
                                   photocopy, redBlack, glassTheme, disc]

    /// The built-in themes, then any extra ones packed into the app (see below).
    static let all: [Theme] = builtIn + extras

    /// Extra themes from `extra-themes.json` inside the app, if someone put
    /// one there before installing (the PC update script can). Colours, corner
    /// shapes and type style only. The format is in docs/DEVELOPING.md.
    static let extras: [Theme] = {
        // Checked like a shared theme (see ThemeFile): data only, size capped.
        guard let url = Bundle.main.url(forResource: "extra-themes", withExtension: "json"),
              let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return [] }
        return ThemeFile.readPack(data).flatMap { $0.looks(prefix: "extra-") }
    }()

    /// Every theme there is to pick: built in, packed in, then the owner's own.
    static var everything: [Theme] { all + CustomThemes.shared.themes }

    /// Ids the themes had before they were renamed, so a saved choice keeps working.
    static let renamed = ["spotify": "midnight", "soundcloud-night": "ember-night", "soundcloud-day": "ember-day",
                          "itunes-night": "studio-night", "itunes-day": "studio-day"]

    static func named(_ id: String) -> Theme {
        let current = renamed[id] ?? id
        if let exact = everything.first(where: { $0.id == current }) { return exact }
        if let shown = Gallery.shown.first(where: { $0.id == current }) { return shown }
        // A family id: its dark look (`current(_:)` picks by appearance).
        return everything.first { $0.family == current && $0.scheme == .dark } ?? everything.first { $0.family == current } ?? midnight
    }

    /// The look to use for a saved choice: a family id follows Appearance
    /// (Auto follows the phone); a specific look's id stays that look.
    static func current(_ id: String, appearance: Appearance = .saved, system: ColorScheme? = nil) -> Theme {
        let picked = named(id)
        guard let family = picked.family, picked.id != (renamed[id] ?? id) else { return picked }
        let want: ColorScheme
        switch appearance {
        case .light: want = .light
        case .dark: want = .dark
        case .auto: want = system ?? (UIScreen.main.traitCollection.userInterfaceStyle == .light ? .light : .dark)
        }
        return everything.first { $0.family == family && $0.scheme == want } ?? picked
    }

    /// One tile per theme in the picker: a family's looks together.
    static func families(_ themes: [Theme]) -> [[Theme]] {
        var seen: [String: Int] = [:]
        var out: [[Theme]] = []
        for t in themes {
            if let f = t.family, let i = seen[f] { out[i].append(t); continue }
            if let f = t.family { seen[f] = out.count }
            out.append([t])
        }
        return out
    }

    /// "Ember · Night" → "Ember".
    var familyName: String {
        let parts = name.components(separatedBy: " · ")
        return family == nil || parts.count < 2 ? name : parts.dropLast().joined(separator: " · ")
    }

    /// Light, dark, or whichever the phone uses, for themes with both looks.
    enum Appearance: String, CaseIterable, Identifiable {
        case auto, light, dark
        var id: String { rawValue }
        var label: String { self == .auto ? "Auto" : self == .light ? "Light" : "Dark" }
        static var saved: Appearance { Appearance(rawValue: UserDefaults.standard.string(forKey: "appearance") ?? "") ?? .auto }
    }
}

private struct ThemeKey: EnvironmentKey {
    static let defaultValue = Theme.midnight
}

extension EnvironmentValues {
    var theme: Theme {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
}

/// A theme written down: colours as hex, parts by name. Packed-in themes
/// (extra-themes.json) and the owner's own themes (made in the app) use it.
struct ThemeSpec: Codable, Equatable {
    var id: String
    var name: String
    var detail: String?
    var background: String
    var tile: String
    var text: String
    var dim: String
    var accent: String
    var dark: Bool?
    var coverTint: Bool?
    var radius: Double?
    /// "default", "rounded", "serif", "monospaced", "narrow" or "wide".
    var font: String?
    /// "line", "wave", "mirror", "arc", "blocks" or "dots".
    var seekBar: String?
    /// "classic", "fullArt" or "disc".
    var layout: String?
    /// "white", "bigRound", "bare" or "metal".
    var playButton: String?
    var glass: Bool?
    /// "belowCover", "onCover" or "top".
    var titleSpot: String?
    var artBlur: Bool?
    /// Only on this phone: ThemeFile neither writes nor reads the picture and its place.
    var picture: String? = nil
    /// More photos that take turns with it, one a day.
    var otherPhotos: [DayPhoto]? = nil
    var pictureFade: Double? = nil
    var pictureX: Double? = nil
    var pictureY: Double? = nil
    var pictureZoom: Double? = nil
    /// "same", "poster", "soul"… (TitleFace) and "regular", "large" or "huge".
    var titleFace: String? = nil
    var artistFace: String? = nil
    var coverInk: String? = nil
    /// From 0 to 1, straight at 0.5 (Tilt).
    var coverTurn: Double? = nil
    var titleTurn: Double? = nil
    var titleSize: String? = nil
    /// "split", "ticket", "notebook"… (SideLook).
    var sideLook: String? = nil
    var titleCaps: Bool? = nil
    var grain: Bool? = nil
    var wear: Double? = nil
    /// "#RRGGBB", never "album".
    var fadeTo: String? = nil
    var smallCover: Bool? = nil
    /// The cover's size (0.25 to 1) and place (0 to 1 each way).
    var coverScale: Double? = nil
    var coverX: Double? = nil
    var coverY: Double? = nil
    var noCover: Bool? = nil
    /// "natural", "cosy"… (PictureLook); on this phone only, like the picture.
    var pictureLook: String? = nil
    /// "left", "middle" or "right".
    var titleSide: String? = nil
    var titleWraps: Bool? = nil
    var lightPlayer: Bool? = nil
    /// Small tags (Explicit, the year) beside the title.
    var titleTags: Bool? = nil
    /// The title in the words' colour, not white.
    var titleColoured: Bool? = nil
    /// A long title scrolls sideways instead of being cut off.
    var titleTicker: Bool? = nil
    /// A long title goes round and rests, instead of sliding back.
    var titleLaps: Bool? = nil
    /// The mini player and tabs become one small bar on the way down a page.
    var barFolds: Bool? = nil
    /// Now Playing grows out of the mini player and shrinks back into it.
    var playerGrows: Bool? = nil
    var queueInside: Bool? = nil
    var calmPlayer: Bool? = nil
    var artistMiddle: Bool? = nil
    /// Your photo or stickers on top of Home.
    var homeArt: Bool? = nil
    var homeWash: Bool? = nil
    var coverEdges: Bool? = nil
    var litRoom: Bool? = nil
    var speedLine: Bool? = nil
    /// Goes with the queue in the player until it's picked by itself.
    var artistPage: Bool? {
        get { artistMiddle ?? queueInside }
        set { artistMiddle = newValue }
    }
    var likeMark: String? = nil
    /// "native" or "sheet".
    var menus: String? = nil
    /// "standard", "uploadPage" or "handset".
    var chrome: String? = nil
    /// The line being sung, big, under the cover.
    var liveLyric: Bool? = nil
    /// The waveform slides under a fixed playhead.
    var waveScroll: Bool? = nil
    /// The cover slowly drifts and zooms.
    var artDrift: Bool? = nil
    /// The lyric lane along the waveform.
    var waveBubbles: Bool? = nil
    /// "none", "bars", "wave"… (VisualizerStyle).
    var visualizer: String? = nil
    var miniVisualizer: Bool? = nil
    /// The five below came later. Nil in a card-layout theme from before
    /// them means yes: they are what that layout was imitating.
    var tapToPlay: Bool? = nil
    var pillMini: Bool? = nil
    var songLengths: Bool? = nil
    var coverBars: Bool? = nil
    var outlineIcons: Bool? = nil
    var oneShape: Bool? = nil
    /// Nil means no for these.
    var stripes: Bool? = nil
    var reflection: Bool? = nil
    var pictureLit: Bool? = nil
    var pictureForm: String? = nil
    var noSeek: Bool? = nil
    var quiet: Bool? = nil
    var noTitle: Bool? = nil
    var buttonSize: Double? = nil
    var seekPlace: Double? = nil
    var buttonsPlace: Double? = nil
    var buttonsSide: String? = nil
    var display: Bool? = nil
    var volumeBar: Bool? = nil
    var rowLines: Bool? = nil
    /// The layout of the pages, by name (ScreenStyles.swift). Nil is the
    /// standard look, or Ember's in a card-layout theme from before them.
    var home: String? = nil
    var library: String? = nil
    var rows: String? = nil
    var tabs: String? = nil
    var header: String? = nil
    var bar: String? = nil
    var headings: String? = nil
    /// "cd" or "vinyl", for the disc layout.
    var discStyle: String? = nil
    /// "small", "regular" or "large".
    var textSize: String? = nil
    /// The colours of the other look, for a theme with a light and a dark one.
    var other: ThemeLook? = nil
    var layers: [ThemeLayer]? = nil

    static let cardParts: [WritableKeyPath<ThemeSpec, Bool?>] = [\.tapToPlay, \.pillMini, \.songLengths, \.coverBars, \.outlineIcons]

    /// The page layouts: the name each is shared under, where it is kept,
    /// what a theme says for it, and the names allowed.
    static let pages: [(name: String, spec: WritableKeyPath<ThemeSpec, String?>, theme: KeyPath<Theme, String>, all: [String])] = [
        ("home", \.home, \.home.rawValue, HomeStyle.allCases.map(\.rawValue)),
        ("library", \.library, \.library.rawValue, LibraryStyle.allCases.map(\.rawValue)),
        ("rows", \.rows, \.rows.rawValue, RowStyle.allCases.map(\.rawValue)),
        ("tabs", \.tabs, \.tabs.rawValue, TabsStyle.allCases.map(\.rawValue)),
        ("header", \.header, \.header.rawValue, HeaderStyle.allCases.map(\.rawValue)),
        ("bar", \.bar, \.bar.rawValue, BarStyle.allCases.map(\.rawValue)),
        ("headings", \.headings, \.headings.rawValue, HeadingStyle.allCases.map(\.rawValue)),
    ]

    /// With every option said, so the editor shows what the theme does.
    func filled() -> ThemeSpec {
        var spec = self
        let model: Theme = chrome == PlayerChrome.uploadPage.rawValue ? .emberNight : .midnight
        for page in Self.pages where spec[keyPath: page.spec] == nil { spec[keyPath: page.spec] = model[keyPath: page.theme] }
        for part in Self.cardParts where spec[keyPath: part] == nil {
            spec[keyPath: part] = chrome == PlayerChrome.uploadPage.rawValue && (part != \.tapToPlay || layout == PlayerLayout.fullArt.rawValue)
        }
        return spec
    }

    func theme(prefix: String = "") -> Theme? {
        let parts = filled()
        let isDark = dark ?? true
        // "album": the colour comes from the cover playing; until there is
        // one, a plain colour that suits the theme stands in.
        func pick(_ hex: String, dark d: String, light l: String) -> Color? {
            hex == CoverRole.album ? Self.color(isDark ? d : l) : Self.color(hex)
        }
        guard let bg = pick(background, dark: "#121212", light: "#F2F2F2"), let tile = pick(tile, dark: "#2A2A2A", light: "#FFFFFF"),
              let text = pick(text, dark: "#FFFFFF", light: "#000000"), let dim = pick(dim, dark: "#A7A7A7", light: "#6A6A6A"),
              let accent = pick(accent, dark: "#1DB954", light: "#12863B") else { return nil }
        var roles = Set<CoverRole>()
        if background == CoverRole.album { roles.insert(.background) }
        if self.tile == CoverRole.album { roles.insert(.tile) }
        if self.text == CoverRole.album { roles.insert(.text) }
        if self.dim == CoverRole.album { roles.insert(.dim) }
        if self.accent == CoverRole.album { roles.insert(.accent) }
        let corner = CGFloat(radius ?? 6)
        let letters = TextLetters.named(font)
        return Theme(id: prefix + id, name: name, detail: detail ?? "", background: bg, tile: tile, group: tile,
                     text: text, dim: dim, tabBar: bg.opacity(0.94), link: accent, switchOn: accent,
                     tintsFromCover: coverTint ?? false, tileRadius: corner, coverRadius: corner,
                     scheme: isDark ? .dark : .light, fontDesign: letters.design,
                     seekBar: SeekBarStyle(rawValue: seekBar ?? "") ?? .line,
                     layout: PlayerLayout(rawValue: layout ?? "") ?? .classic,
                     playButton: PlayButtonStyle(rawValue: playButton ?? "") ?? .white,
                     glass: glass ?? false,
                     titleSpot: TitleSpot(rawValue: titleSpot ?? "") ?? .belowCover,
                     artBlur: artBlur == true && !photoLeads)
            .with { t in
                t.coverRoles = roles
                t.layers = (layers ?? []).prefix(ThemeLayer.most).map { $0.tidy() }
                t.fontWidth = letters.width
                t.textSize = TextSize(rawValue: textSize ?? "") ?? .regular
                t.picture = picture
                t.pictureFade = min(max(pictureFade ?? OwnPicture.usualFade, OwnPicture.fades.lowerBound), OwnPicture.fades.upperBound)
                t.pictureSpot = PictureSpot(x: pictureX, y: pictureY, zoom: pictureZoom)
                t.titleFace = TitleFace(rawValue: titleFace ?? "") ?? .same
                t.artistFace = TitleFace(rawValue: artistFace ?? "") ?? .same
                t.sideLook = SideLook(rawValue: sideLook ?? "") ?? .split
                t.coverInk = CoverInk(rawValue: coverInk ?? "") ?? .natural
                t.coverTurn = Tilt.degrees(coverTurn, most: Tilt.cover)
                t.titleTurn = Tilt.degrees(titleTurn, most: Tilt.title)
                t.titleSize = TitleSize(rawValue: titleSize ?? "") ?? .regular
                t.titleCaps = titleCaps ?? false
                t.grain = grain ?? false
                t.wear = min(max(wear ?? Grain.usual, Grain.range.lowerBound), Grain.range.upperBound)
                if let foot = fadeTo.flatMap(Self.color) { t.fadeTo = foot; t.tabBar = foot.opacity(0.94) }
                t.smallCover = smallCover ?? false
                if let coverScale { t.coverOwn = CoverPlace(scale: coverScale, x: coverX, y: coverY) }
                t.noCover = noCover ?? false
                t.pictureLook = PictureLook(rawValue: pictureLook ?? "") ?? .natural
                t.titleSide = TitleSide(rawValue: titleSide ?? "") ?? .left
                t.titleWraps = titleWraps ?? false
                t.lightPlayer = lightPlayer ?? false
                t.titleTags = titleTags ?? false
                t.titleTicker = titleTicker ?? false
                t.titleColoured = titleColoured ?? false
                t.titleLaps = titleLaps ?? false
                t.barFolds = barFolds ?? false
                t.playerGrows = playerGrows ?? false
                t.queueInside = queueInside ?? false
                t.calmPlayer = calmPlayer == true && !photoLeads
                t.artistMiddle = artistPage ?? false
                t.homeArt = homeArt ?? false
                t.homeWash = homeWash ?? false
                t.coverEdges = coverEdges ?? false
                t.litRoom = litRoom == true && isDark && !photoLeads
                t.speedLine = speedLine ?? false
                t.likeMark = LikeMark(rawValue: likeMark ?? "")
                t.menus = MenuStyle(rawValue: menus ?? "") ?? .native
                t.chrome = PlayerChrome(rawValue: chrome ?? "") ?? .standard
                t.liveLyric = liveLyric ?? false
                t.waveScroll = waveScroll ?? false
                t.artDrift = artDrift ?? false
                t.waveBubbles = waveBubbles ?? false
                t.visualizer = VisualizerStyle(rawValue: visualizer ?? "") ?? .none
                t.miniVisualizer = miniVisualizer ?? false
                t.tapToPlay = parts.tapToPlay ?? false
                t.pillMini = parts.pillMini ?? false
                t.home = HomeStyle(rawValue: parts.home ?? "") ?? .tiles
                t.library = LibraryStyle(rawValue: parts.library ?? "") ?? .tabs
                t.rows = RowStyle(rawValue: parts.rows ?? "") ?? .regular
                t.tabs = TabsStyle(rawValue: parts.tabs ?? "") ?? .chips
                t.header = HeaderStyle(rawValue: parts.header ?? "") ?? .wash
                t.bar = BarStyle(rawValue: parts.bar ?? "") ?? .labels
                t.headings = HeadingStyle(rawValue: parts.headings ?? "") ?? .bold
                t.rowLines = rowLines ?? false
                t.songLengths = parts.songLengths ?? false
                t.coverBars = parts.coverBars ?? false
                t.stripes = stripes ?? false
                t.reflection = reflection ?? false
                t.pictureLit = pictureLit ?? false
                t.pictureForm = pictureForm.flatMap { PhotoForm(rawValue: $0) } ?? .full
                t.noSeek = noSeek ?? false
                t.quiet = quiet ?? false
                // Never without a title anywhere.
                t.noTitle = noTitle == true && layers?.contains { $0.kind == .title } == true
                t.buttonSize = buttonSize
                t.seekPlace = seekPlace; t.buttonsPlace = buttonsPlace
                t.buttonsSide = TitleSide(rawValue: buttonsSide ?? "") ?? .middle
                t.display = display ?? false
                t.volumeBar = volumeBar ?? false
                t.outlineIcons = parts.outlineIcons ?? false
                t.oneShape = oneShape ?? false
                t.discStyle = DiscStyle(rawValue: discStyle ?? "") ?? .cd
            }
    }

    /// "#RRGGBB" or "RRGGBB".
    static func color(_ hex: String) -> Color? {
        let clean = hex.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "#", with: "")
        guard clean.count == 6, let value = UInt32(clean, radix: 16) else { return nil }
        return Color(red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255,
                     blue: Double(value & 0xFF) / 255)
    }
}

/// How the song position is drawn. Any theme can use any of them.
enum SeekBarStyle: String, CaseIterable, Identifiable {
    /// A thin line with a dot (Spotify-like).
    case line
    /// The song's real waveform, bars filling as it plays.
    case wave
    /// A tall waveform mirrored above and below a line, the time at the playhead.
    case mirror
    /// A curved bar around a round cover (the Disc layout; a line elsewhere).
    case arc
    /// Chunky square blocks, like an old display.
    case blocks
    /// A row of round beads.
    case dots

    var id: String { rawValue }
    var name: String {
        switch self {
        case .line: "Line"
        case .wave: "Waveform"
        case .mirror: "Mirrored wave"
        case .arc: "Round the disc"
        case .blocks: "Blocks"
        case .dots: "Beads"
        }
    }
}

/// How Now Playing is laid out.
enum PlayerLayout: String, CaseIterable, Identifiable {
    /// A big square cover above the title and controls.
    case classic
    /// The cover fills the screen behind the title and controls.
    case fullArt
    /// A round cover that spins while it plays.
    case disc

    var id: String { rawValue }
    var name: String {
        switch self {
        case .classic: "Big cover"
        case .fullArt: "Full-screen art"
        case .disc: "Spinning disc"
        }
    }
}

/// The play button on Now Playing.
enum TitleSpot: String, CaseIterable, Identifiable {
    /// Under the cover, beside the like button (Spotify-like).
    case belowCover
    /// At the top left, over the art, under the close button.
    case top
    /// Over the cover's foot.
    case onCover

    var id: String { rawValue }
    var name: String { switch self { case .belowCover: "Under the cover"; case .top: "At the top"; case .onCover: "On the cover" } }
    var symbol: String { switch self { case .belowCover: "rectangle.bottomthird.inset.filled"; case .top: "rectangle.topthird.inset.filled"; case .onCover: "rectangle.center.inset.filled" } }
}

enum PlayerChrome: String, CaseIterable, Identifiable {
    /// Close at the top left, "…" at the top right, like beside the title.
    case standard
    /// Close at the top right, art in a rounded card, actions in a bottom row.
    case uploadPage
    /// A phone's own player: a handle to pull down, like and "…" by the
    /// title, only back, play and next, and a bottom row with the lyrics.
    /// Shuffle and repeat are in the queue.
    case handset

    var id: String { rawValue }
    var name: String {
        switch self {
        case .standard: "Usual"
        case .uploadPage: "Rounded card"
        case .handset: "Fewer, bigger"
        }
    }
    var symbol: String {
        switch self {
        case .standard: "iphone"
        case .uploadPage: "rectangle.portrait.inset.filled"
        case .handset: "playpause.fill"
        }
    }
}

enum MenuStyle: String, CaseIterable, Identifiable {
    /// iOS's own pop-up menus (Apple's apps).
    case native
    /// The app's own sheet rising from the bottom, with big rows.
    case sheet

    var id: String { rawValue }
}

enum PlayButtonStyle: String, CaseIterable, Identifiable {
    /// A white circle with a black symbol.
    case white
    /// A bigger circle in the theme's colour.
    case bigRound
    /// Just a large symbol, no circle, like Apple's own player.
    case bare
    /// Round brushed metal, like a desktop player's.
    case metal
    /// A block in the theme's colour, its corners as round as the covers'.
    case square
    /// A thin ring round the symbol.
    case outline
    /// BACK, PLAY and NEXT, in the titles' letters.
    case words
    /// A small record, its label in the theme's colour.
    case record
    /// The app's own mark: a ring, a round face and the soft triangle.
    case mark
    /// What the older editor offers.
    static let first: [PlayButtonStyle] = [.white, .bigRound, .bare, .metal, .square]

    var id: String { rawValue }
    var name: String {
        switch self {
        case .outline: "Ring"
        case .words: "Words"
        case .record: "Record"
        case .mark: "Our logo"
        case .white: "White circle"
        case .bigRound: "Big circle"
        case .bare: "Symbol only"
        case .metal: "Metal"
        case .square: "Square"
        }
    }
}

extension Theme {
    /// A square button's shape, `side` points wide: never so round it's a circle.
    func block(_ side: CGFloat) -> RoundedRectangle {
        RoundedRectangle(cornerRadius: min(coverRadius, side * 0.3), style: .continuous)
    }
}

extension View {
    /// A surface in the theme's material: Liquid Glass (iOS 26) or frosted glass
    /// when the theme asks for glass, the given colour otherwise.
    @ViewBuilder func surface<S: Shape>(_ glass: Bool, _ fill: Color, in shape: S) -> some View {
        if glass {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                self.glassEffect(.regular, in: shape)
            } else {
                self.background(.ultraThinMaterial, in: shape)
            }
            #else
            self.background(.ultraThinMaterial, in: shape)
            #endif
        } else {
            self.background(fill, in: shape)
        }
    }
}


/// A theme colour that can follow the song's cover ("Album colour").
enum CoverRole: String, CaseIterable, Hashable {
    case background, tile, text, dim, accent
    /// Stored in a theme in place of "#RRGGBB".
    static let album = "album"
}

/// The cover's own colour, kept apart from AppModel so only the views that
/// use album colours redraw when it changes.
@MainActor final class CoverTint: ObservableObject {
    static let shared = CoverTint()
    @Published var color: UIColor?
    /// Its brightest, clearest colour. Set before `color`, which tells of both.
    var bright: UIColor?
    /// The colour there is most of on it, where the average of a teal cover
    /// with an orange shape is a grey. Set before `color` too.
    var main: UIColor?
    /// Plain and dark all round it: the page takes exactly this. Set before `color` too.
    var edge: UIColor?
    /// Plain and pale all round it: the player's page is that, with dark words. Set before `color` too.
    var paper: UIColor?
    /// The colours along its top and its foot. Set before `color` too.
    var head: [UIColor] = [], foot: [UIColor] = []
}

extension Theme {
    /// Shuffle and the speed stand either side of the app's mark, so neither
    /// is in the bottom row, nor shuffle once more in the queue under it.
    var markRow: Bool { playButton == .mark && chrome == .handset }
    /// The ruler is on the player; then no other button there has the speed too.
    var ruled: Bool { speedLine && !tapsArt }
    /// Shuffle and repeat at the ends of the buttons' row, and so not in the list under it.
    var ruledRow: Bool { ruled && chrome == .handset }
    /// Takes the cover's own colours, not their average.
    var clearCover: Bool { playButton == .mark || litRoom }
    /// Under a small button: in a lit room the light shows through, a dark patch looked stuck on.
    var soft: Color { litRoom ? text.opacity(0.14) : tile }
    /// A round play button that bars can go around.
    var takesRing: Bool { !tapsArt && ![.words, .square].contains(playButton) && !(oneShape && playButton == .bigRound) }

    /// This theme with its album colours made from the cover's colour:
    /// the accent bright, the background and tiles deep (or pale on a light
    /// theme), text that reads on them.
    /// `bright` paints the app's mark: on the cover's average alone it would
    /// hardly stand out.
    @MainActor func ground(of tint: CoverTint) -> UIColor? { clearCover ? tint.edge ?? tint.main ?? tint.color : tint.color }
    /// The plain colour under a cover that goes to the edges.
    @MainActor func edgePage(_ cover: CoverTint) -> UIColor { lightPlaying ? UIColor(background) : cover.edge ?? CalmColours.plain(ground(of: cover) ?? UIColor(playerBase)) }
    @MainActor func inCover(_ tint: CoverTint?, sample: UIColor? = nil) -> Theme {
        guard let tint else { return followingCover(sample) }
        return followingCover(ground(of: tint), bright: tint.bright)
    }
    func followingCover(_ cover: UIColor?, bright: UIColor? = nil) -> Theme {
        guard !coverRoles.isEmpty, let cover else { return self }
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        cover.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        let dark = scheme == .dark
        func c(_ sat: CGFloat, _ bri: CGFloat) -> Color { Color(hue: Double(h), saturation: Double(sat), brightness: Double(bri)) }
        return with { t in
            if coverRoles.contains(.accent) {
                let usual = c(max(s, 0.55), dark ? max(b, 0.85) : min(max(b, 0.55), 0.7))
                let accent = clearCover && dark ? bright.map { Color(uiColor: $0) } ?? usual : usual
                t.switchOn = accent
                t.link = accent
            }
            if coverRoles.contains(.background) {
                t.background = dark ? c(min(s, 0.55), coverEdges && s < 0.08 ? 0.045 : 0.13) : c(min(s, 0.25), 0.96)
                t.tabBar = t.foot.opacity(0.94)
            }
            if coverRoles.contains(.tile) {
                t.tile = dark ? c(min(s, 0.5), 0.22) : c(min(s, 0.18), 0.99)
                t.group = t.tile
            }
            if coverRoles.contains(.text) { t.text = dark ? c(min(s, 0.12), 1) : c(min(s, 0.6), 0.16) }
            if coverRoles.contains(.dim) { t.dim = dark ? c(min(s, 0.2), 0.74) : c(min(s, 0.4), 0.42) }
        }
    }
}

extension Theme {
    /// The player on a pale cover's own paper: dark words, and the cover's
    /// colour deep enough to be seen there.
    func onPaper(_ paper: UIColor, bright: UIColor?) -> Theme {
        let c = CalmColours.parts(bright ?? paper)
        let button = CalmColours.deep(c.hue, c.strong < 0.06 ? c.strong : max(0.5, c.strong), on: paper, clear: 3.2)
        return with { t in
            t.scheme = .light; t.lightPlayer = true; t.calmPlayer = false
            t.background = Color(uiColor: paper); t.fadeTo = nil
            t.tile = t.background.under(.black, 0.07)
            t.text = Color(white: 0.09); t.dim = Color(white: 0.09).opacity(0.72)
            t.switchOn = Color(uiColor: button); t.link = t.switchOn
        }
    }
}

/// Whether a video fills the player's page: no paper then.
struct PlaysVideo: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

private struct ThemeBelowKey: EnvironmentKey { static let defaultValue: Theme? = nil }
extension EnvironmentValues {
    /// The theme itself while the player is on a cover's paper: its sheets keep to that.
    var themeBelow: Theme? { get { self[ThemeBelowKey.self] } set { self[ThemeBelowKey.self] = newValue } }
}

/// Puts the player on the paper of a pale cover that goes to the edges.
struct OnPaper: ViewModifier {
    @Environment(\.theme) private var theme
    @ObservedObject private var cover = CoverTint.shared
    @State private var video = false

    func body(content: Content) -> some View {
        let paper = theme.coverEdges && theme.scheme == .dark && !video ? cover.paper : nil
        content.environment(\.theme, paper.map { theme.onPaper($0, bright: cover.bright) } ?? theme)
            .environment(\.themeBelow, paper == nil ? nil : theme)
            .onPreferenceChange(PlaysVideo.self) { video = $0 }
    }
}

/// An album's or a playlist's page in its own cover's colours, whatever plays,
/// where Home has each in its own too.
struct OwnColours: ViewModifier {
    let item: MusicItem
    @Environment(\.theme) private var theme
    @State private var own: CoverColours.Pair?

    func body(content: Content) -> some View {
        let now = theme.home == .bands || theme.litRoom ? own ?? CoverColours.known(item) : nil
        content.environment(\.theme, now.map { theme.followingCover($0.edge ?? $0.main, bright: $0.bright) } ?? theme)
            .task(id: item.cover) { if theme.home == .bands || theme.litRoom { own = await CoverColours.of(item) } }
    }
}

extension View {
    /// A sheet over the dark player: the theme's dark colours, and iOS's own
    /// titles, buttons and bars dark with them, or they're black on black. The
    /// app's own tint is a light theme's dark text: buttons and menus take it.
    func overPlayer(_ theme: Theme) -> some View { environment(\.theme, theme.onDark).tint(theme.onDark.text).preferredColorScheme(.dark) }
}

/// Puts the cover's colours into the theme for everything inside, when the
/// theme uses album colours.
struct CoverThemed<Content: View>: View {
    @Environment(\.theme) private var theme
    @ObservedObject private var tint = CoverTint.shared
    @ViewBuilder let content: Content

    var body: some View {
        content.environment(\.theme, theme.inCover(tint))
    }
}
