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

    static let all = [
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
            $0.radius = 24; $0.coverScale = 0.46; $0.coverX = 0.5; $0.coverY = 0.5
            $0.titleFace = "script"; $0.titleSize = "large"; $0.titleWraps = true; $0.titleSide = "middle"
            $0.playButton = "bigRound"; $0.seekBar = "dots"
            $0.layers = [ThemeLayer(shape: "ring", x: 0.5, y: 0.285, size: 0.52, strength: 0.9),
                         ThemeLayer(shape: "ring", x: 0.5, y: 0.285, size: 0.6, colour: "#3CE7FF", strength: 0.5)]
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
