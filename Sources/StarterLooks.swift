import Foundation

/// A finished look to start your own theme from, in the new editor. Unlike
/// the ready themes these are made only of the editor's own options, so every
/// part of one can be found and changed.
struct StarterLook: Identifiable {
    let id, name, palette: String
    let dress: (inout ThemeSpec) -> Void

    func spec(id: String, name: String) -> ThemeSpec {
        var spec = ThemeSpec(from: .midnight, id: id, name: name)
        Palette.all.first { $0.name == palette }?.paint(&spec)
        dress(&spec)
        return spec
    }

    /// Posters: their paper, colours, letters and buttons belong together.
    static let sleeve = [
        ThemeLayer(shape: "ring", x: 0, y: 0.29, size: 0.7, colour: "#C8452F"), ThemeLayer(shape: "ring", x: 0, y: 0.29, size: 0.5, colour: "#E8892B"),
        ThemeLayer(shape: "ring", x: 0, y: 0.29, size: 0.3, colour: "#F2C14E"),
        ThemeLayer(shape: "title", x: 0.5, y: 0.285, size: 0.94, colour: "#FFF1D6", front: true, tall: 0.6, face: "soul", bend: "arch", stack: true)]
    static let concrete = [
        ThemeLayer(shape: "square", x: 0.02, y: 0.435, size: 0.7, colour: "#E5261F", tall: 0.13),
        ThemeLayer(shape: "title", x: 0.5, y: 0.28, size: 0.96, colour: "text", front: true, tall: 0.6, face: "poster", spread: -0.03, lead: 0.86)]
    static func grey(_ spec: inout ThemeSpec) {
        guard spec.picture == nil else { return }
        spec.background = "#C9C7C2"; spec.tile = "#B8B6B1"; spec.text = "#0A0A0A"; spec.dim = "#3E3D3A"; spec.accent = "#C4140E"
        spec.dark = false; spec.coverTint = false; spec.fadeTo = nil; spec.lightPlayer = true
    }

    static let all = [
        StarterLook(id: "sleeve", name: "Soul sleeve", palette: "Soul") {
            $0.noCover = true; $0.noTitle = true; $0.layers = StarterLook.sleeve; $0.titleFace = "soul"; $0.artistFace = "script"
            $0.playButton = "record"; $0.seekBar = "dots"; $0.grain = true; $0.wear = 0.4; $0.home = "covers"; $0.header = "banner"
        },
        StarterLook(id: "concrete", name: "Concrete", palette: "Bold print") {
            StarterLook.grey(&$0)
            $0.noCover = true; $0.noTitle = true; $0.layers = StarterLook.concrete; $0.titleFace = "poster"; $0.titleCaps = true
            $0.radius = 0; $0.oneShape = true; $0.playButton = "words"; $0.buttonsSide = "left"; $0.seekBar = "blocks"
            $0.home = "list"; $0.header = "split"; $0.rowLines = true
        },
        StarterLook(id: "record", name: "Record night", palette: "Soul") {
            $0.layout = "disc"; $0.discStyle = "vinyl"; $0.seekBar = "arc"
            $0.titleFace = "soul"; $0.titleSize = "large"; $0.titleWraps = true; $0.titleSide = "middle"
            $0.playButton = "bigRound"; $0.grain = true; $0.home = "covers"; $0.header = "banner"
        },
        StarterLook(id: "gig", name: "Gig wall", palette: "Bold print") {
            $0.lightPlayer = true; $0.radius = 0; $0.oneShape = true
            $0.coverScale = 1.06; $0.coverX = 0.5; $0.coverY = 0; $0.coverTurn = 0.2; $0.coverInk = "mono"
            $0.titleFace = "poster"; $0.titleSize = "huge"; $0.titleCaps = true; $0.titleWraps = true; $0.titleTurn = 0.2
            $0.playButton = "square"; $0.home = "list"; $0.header = "split"; $0.rowLines = true
        },
        StarterLook(id: "loud", name: "Big words", palette: "Bold print") {
            $0.lightPlayer = true; $0.radius = 0; $0.oneShape = true; $0.noCover = true
            $0.titleFace = "poster"; $0.titleCaps = true; $0.playButton = "square"; $0.home = "list"; $0.header = "split"; $0.rowLines = true
            $0.layers = [ThemeLayer(shape: "square", x: 0.5, y: 0.31, size: 1.1, front: true, tall: 0.98),
                         ThemeLayer(shape: "title", x: 0.5, y: 0.31, size: 0.94, colour: "background", front: true, tall: 0.88)]
            $0.noTitle = true
        },
        StarterLook(id: "neon", name: "Neon sign", palette: "Neon") {
            // At the top of its space: there it's in the rings on every phone.
            $0.radius = 24; $0.coverScale = 0.46; $0.coverX = 0.5; $0.coverY = 0
            $0.titleFace = "script"; $0.titleSize = "large"; $0.titleWraps = true; $0.titleSide = "middle"
            $0.playButton = "bigRound"; $0.seekBar = "dots"
            $0.layers = [ThemeLayer(shape: "ring", x: 0.5, y: 0.216, size: 0.52, strength: 0.9),
                         ThemeLayer(shape: "ring", x: 0.5, y: 0.216, size: 0.6, colour: "#3CE7FF", strength: 0.5)]
        },
        StarterLook(id: "lamp", name: "By the lamp", palette: "Lamplight") {
            $0.font = "rounded"; $0.radius = 24; $0.coverScale = 0.62; $0.coverX = 0.5; $0.coverY = 0.5
            $0.titleSize = "large"; $0.titleWraps = true; $0.titleSide = "middle"; $0.playButton = "bigRound"; $0.pillMini = true
            $0.layers = [ThemeLayer(shape: "circle", x: 0.5, y: 0.31, size: 1.25, strength: 0.14),
                         ThemeLayer(shape: "circle", x: 0.5, y: 0.31, size: 0.95, strength: 0.22)]
        },
        StarterLook(id: "diary", name: "Diary", palette: "Paper") {
            $0.lightPlayer = true; $0.radius = 2; $0.coverScale = 0.82; $0.coverX = 0.5; $0.coverY = 0.5; $0.coverTurn = 0.7
            $0.titleFace = "hand"; $0.titleSize = "large"; $0.titleWraps = true; $0.artistFace = "hand"
            $0.playButton = "bare"; $0.grain = true; $0.wear = 0.2; $0.rowLines = true
            $0.layers = [ThemeLayer(shape: "stripe", x: 0.5, y: 0.14, size: 0.3, turn: -8, colour: "#F2C14E", strength: 0.75, front: true)]
        },
    ]
}

/// What a new mix leaves as you have it.
enum MixKeep: String, CaseIterable, Identifiable {
    case colours, letters, cover, timeline, buttons, stickers
    var id: String { rawValue }
    var name: String { switch self { case .colours: "Colours"; case .letters: "Letters"; case .cover: "Cover"; case .timeline: "Timeline"; case .buttons: "Buttons"; case .stickers: "Stickers" } }

    func carry(from old: ThemeSpec, to new: inout ThemeSpec) {
        switch self {
        case .colours:
            new.background = old.background; new.tile = old.tile; new.text = old.text; new.dim = old.dim; new.accent = old.accent
            new.dark = old.dark; new.coverTint = old.coverTint; new.fadeTo = old.fadeTo; new.lightPlayer = old.lightPlayer; new.other = old.other
            new.pictureLook = old.pictureLook; new.pictureFade = old.pictureFade
        case .letters:
            new.font = old.font; new.titleFace = old.titleFace; new.artistFace = old.artistFace; new.titleSize = old.titleSize
            new.titleCaps = old.titleCaps; new.titleWraps = old.titleWraps; new.titleTicker = old.titleTicker; new.textSize = old.textSize
        case .cover:
            new.layout = old.layout; new.discStyle = old.discStyle; new.radius = old.radius; new.noCover = old.noCover; new.smallCover = old.smallCover
            new.coverScale = old.coverScale; new.coverX = old.coverX; new.coverY = old.coverY; new.coverTurn = old.coverTurn; new.coverInk = old.coverInk
            new.reflection = old.reflection; new.pictureForm = old.pictureForm
        case .timeline:
            new.seekBar = old.seekBar; new.noSeek = old.noSeek; new.seekPlace = old.seekPlace; new.display = old.display
            new.waveScroll = old.waveScroll; new.waveBubbles = old.waveBubbles
        case .buttons:
            new.playButton = old.playButton; new.buttonSize = old.buttonSize; new.buttonsPlace = old.buttonsPlace; new.buttonsSide = old.buttonsSide
            new.chrome = old.chrome; new.quiet = old.quiet
        case .stickers:
            new.layers = old.layers; new.noTitle = old.noTitle
        }
    }
}

/// A whole new look at a tap, for any theme: with a photo, another way to
/// dress it; without, one of the finished looks in other colours, letters and
/// buttons, so it always hangs together.
enum NewMix {
    static func of(_ spec: ThemeSpec, _ n: Int, keep: Set<MixKeep>, photo: Palette? = nil, day: Palette? = nil) -> ThemeSpec {
        var new: ThemeSpec
        if spec.picture != nil {
            new = spec
            PhotoMood.mix(n).paint(&new, photo: photo, day: day)
        } else {
            let n = abs(n), bases = StarterLook.all.filter { !keep.contains(.cover) || !["loud", "neon", "record", "sleeve", "concrete"].contains($0.id) }
            // With your own cover, only looks whose shapes don't need one of theirs.
            let base = bases[n % bases.count]
            new = base.spec(id: spec.id, name: spec.name)
            let light = new.lightPlayer == true
            // The look's own colours every other round, or it's only ever itself.
            let sets = Palette.all.filter { $0.dark != light }
            sets[(n * 5 + 3) % sets.count].paint(&new)
            new.lightPlayer = light ? true : new.lightPlayer
            let face = PhotoMood.faces[(n * 4 + 1) % PhotoMood.faces.count]
            new.titleFace = face.0.rawValue; new.titleCaps = face.2
            // Whatever it's called, it comes out clear of the cover and the shapes.
            switch base.id {
            case "gig": new.coverScale = 0.86; new.coverY = 0.3; new.coverTurn = 0.35; new.titleTurn = nil
            case "loud": new.layers = [ThemeLayer(shape: "square", x: 0.5, y: 0.255, size: 1.1, front: true, tall: 0.78),
                                      ThemeLayer(shape: "title", x: 0.5, y: 0.27, size: 0.94, colour: "background", front: true, tall: 0.66)]
            case "sleeve", "concrete":
                // The big lettering is the title: it takes the mix's letters.
                new.layers = new.layers?.map { var layer = $0; if layer.shape == "title" { layer.face = face.0.rawValue }; return layer }
            default: break
            }
            // Huge only where the look has the room for it: elsewhere it runs into the cover.
            if new.titleSize == TitleSize.huge.rawValue { new.titleSize = face.1.rawValue }
            // Rings stand round the cover, so the title keeps to its one line.
            new.titleWraps = base.id != "neon"
            if base.id == "neon" { new.titleSize = TitleSize.regular.rawValue; new.titleTicker = true }
            new.playButton = [PlayButtonStyle.bigRound, .square, .words, .bare, .record, .outline, .white][n % 7].rawValue
            new.buttonsSide = [nil, TitleSide.left.rawValue, nil, nil, TitleSide.right.rawValue][n % 5]
            // The big block leaves room for a flat timeline only.
            if base.id == "loud" { new.seekBar = [SeekBarStyle.line, .blocks, .dots][n % 3].rawValue }
            else if new.seekBar != SeekBarStyle.arc.rawValue { new.seekBar = [SeekBarStyle.line, .blocks, .wave, .dots, .mirror][n % 5].rawValue }
        }
        for part in keep { part.carry(from: spec, to: &new) }
        // The round timeline goes with a disc only.
        if new.seekBar == SeekBarStyle.arc.rawValue, new.layout != PlayerLayout.disc.rawValue {
            new.seekBar = SeekBarStyle.line.rawValue
        }
        return new
    }
}
