import Foundation

/// Themes shared as plain text: a small JSON object with a fixed set of keys,
/// data only. Everything the app reads from outside (a shared theme pasted or
/// opened from a file, and extra-themes.json packed in by the PC script) goes
/// through `ThemeFile.read`, which:
/// - refuses anything over `maxBytes` before reading it,
/// - takes only the keys below and ignores every other one,
/// - accepts colours only as six hex digits, and fonts, layouts, seek bars and
///   play buttons only from the app's own lists,
/// - clamps numbers to their range and trims names to a short length,
///   dropping control characters,
/// - never fetches anything: no addresses, pictures or scripts are read. A theme
///   may name one of the few photos inside the app (PackedPhoto), never a file.
/// A theme can only ever choose among things the app already draws.
enum ThemeFile {
    /// Far more than a theme needs (about 500 bytes) and small enough to read safely.
    static let maxBytes = 8 * 1024
    /// For extra-themes.json, which holds several.
    static let maxPackBytes = 128 * 1024
    static let maxThemesInPack = 50

    /// Marks text as a Spotifast theme, and which version of the format.
    static let marker = "spotifastTheme"

    /// The colours of the theme's other look, light or dark: the same names inside.
    static let otherLook = "otherLook"

    static let layersKey = "layers"

    /// One of the app's own photos, and how it lies there. Yours is never written.
    static let photoKey = "photo"
    private static let photoPlaces: [(String, WritableKeyPath<ThemeSpec, Double?>, ClosedRange<Double>)] = [
        ("photoFade", \.pictureFade, OwnPicture.fades), ("photoX", \.pictureX, 0...1), ("photoY", \.pictureY, 0...1), ("photoZoom", \.pictureZoom, 1...3)]
    private static let photoKeys: [String] = [photoKey, "photoLook", "photoForm", "photoLit", "photoFade", "photoX", "photoY", "photoZoom"]

    static let colourKeys = ["background", "tile", "text", "dim", "accent"]
    static let fonts = TextLetters.all.map(\.id)

    struct Result {
        var spec: ThemeSpec
        /// What was left out (unknown keys, values out of range), for the preview.
        var ignored: [String]
        /// Every scheme of a colour file that holds several, this one first.
        var schemes: [ThemeSpec] = []
    }

    enum Problem: Error, Equatable {
        case tooBig, notText, notATheme, missingColour(String)

        var message: String {
            switch self {
            case .tooBig: "That's too big to be a theme."
            case .notText: "That isn't a theme. Copy the whole theme text and try again."
            case .notATheme: "That isn't a Spotifast theme."
            case .missingColour(let key): "The theme's \(key) color is missing or isn't a color like #1DB954."
            }
        }
    }

    /// The plain text to share for a theme: known keys only.
    static func text(for own: ThemeSpec) -> String {
        var spec = own
        // Your photo stays with you: whoever gets the theme sees the cover instead of nothing.
        let packed = PackedPhoto.of(own.picture)
        if own.picture != nil, packed == nil { spec.bringCoverBack() }
        var fields: [String: Any] = [
            marker: 1, "name": spec.name, "background": spec.background, "tile": spec.tile,
            "text": spec.text, "dim": spec.dim, "accent": spec.accent,
        ]
        if let v = spec.detail, !v.isEmpty { fields["detail"] = v }
        if let packed {
            fields[photoKey] = packed.rawValue
            if let v = spec.pictureLook { fields["photoLook"] = v }
            if let v = spec.pictureForm { fields["photoForm"] = v }
            if let v = spec.pictureLit { fields["photoLit"] = v }
            for (key, path, _) in photoPlaces { if let v = spec[keyPath: path] { fields[key] = v } }
        }
        if let v = spec.dark { fields["dark"] = v }
        if let v = spec.coverTint { fields["coverTint"] = v }
        if let v = spec.radius { fields["radius"] = v }
        if let v = spec.font { fields["font"] = v }
        if let v = spec.seekBar { fields["seekBar"] = v }
        if let v = spec.visualizer { fields["visualizer"] = v }
        if let v = spec.layout { fields["layout"] = v }
        if let v = spec.playButton { fields["playButton"] = v }
        if let v = spec.glass { fields["glass"] = v }
        if let v = spec.titleSpot { fields["titleSpot"] = v }
        if let v = spec.menus { fields["menus"] = v }
        if let v = spec.chrome { fields["chrome"] = v }
        if let v = spec.discStyle { fields["discStyle"] = v }
        if let v = spec.likeMark { fields["likeMark"] = v }
        if let v = spec.titleFace { fields["titleFace"] = v }
        if let v = spec.artistFace { fields["artistFace"] = v }
        if let v = spec.coverInk { fields["coverInk"] = v }
        if let v = spec.sideLook { fields["sideLook"] = v }
        if let v = spec.titleSize { fields["titleSize"] = v }
        if let v = spec.titleSide { fields["titleSide"] = v }
        if let v = spec.buttonsSide { fields["buttonsSide"] = v }
        if let v = spec.fadeTo { fields["fadeTo"] = v }
        if let v = spec.textSize { fields["textSize"] = v }
        if let v = spec.other {
            var look = ["background": v.background, "tile": v.tile, "text": v.text, "dim": v.dim, "accent": v.accent]
            look["fadeTo"] = v.fadeTo
            fields[otherLook] = look
        }
        if case let layers = (spec.layers ?? []).filter({ $0.kind != .cutout }), !layers.isEmpty { fields[layersKey] = layers.map(written) }
        for (key, path) in places { if let v = spec[keyPath: path] { fields[key] = v } }
        for page in ThemeSpec.pages { if let v = spec[keyPath: page.spec] { fields[page.name] = v } }
        for (key, path) in flags { if let v = spec[keyPath: path] { fields[key] = v } }
        guard let data = try? JSONSerialization.data(withJSONObject: fields, options: [.prettyPrinted, .sortedKeys]),
              let text = String(data: data, encoding: .utf8) else { return "" }
        return text
    }

    private static func written(_ layer: ThemeLayer) -> [String: Any] {
        func short(_ v: Double) -> Double { (v * 1000).rounded() / 1000 }
        var out: [String: Any] = ["shape": layer.shape, "x": short(layer.x), "y": short(layer.y), "size": short(layer.size),
                                  "turn": short(layer.turn), "colour": layer.colour, "strength": short(layer.strength)]
        if let v = layer.front { out["front"] = v }
        if let v = layer.pages { out["pages"] = v }
        if let v = layer.edge { out["edge"] = v }
        if let v = layer.ink { out["ink"] = v }
        if let v = layer.tall { out["tall"] = short(v) }
        if let v = layer.face, ThemeLayer.written.contains(layer.kind) { out["face"] = v }
        if ThemeLayer.sung.contains(layer.kind) {
            if layer.bent != .straight { out["bend"] = layer.bent.rawValue }
            if let v = layer.outline { out["outline"] = v }
            if let v = layer.stack { out["stack"] = v }
            if let v = layer.side { out["side"] = v }
            if let v = layer.leftward { out["leftward"] = v }
            if let v = layer.spread { out["spread"] = short(v) }
            if let v = layer.lead { out["lead"] = short(v) }
        }
        if let v = layer.words, layer.kind == .words { out["words"] = clean(v, max: ThemeLayer.longest) }
        return out
    }

    /// One layer of a shared theme, or nil if it isn't one of the app's shapes and colours.
    private static func layer(_ value: Any) -> ThemeLayer? {
        guard let fields = value as? [String: Any], let shape = fields["shape"] as? String, LayerShape.allCases.contains(where: { $0.rawValue == shape }) else { return nil }
        var layer = ThemeLayer(shape: shape)
        if let named = fields["colour"] as? String {
            if ThemeLayer.colours.contains(named) { layer.colour = named }
            else if let own = hex(named), own != CoverRole.album { layer.colour = own }
            else { return nil }
        }
        func number(_ key: String, _ usual: Double) -> Double {
            guard let n = fields[key] as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), n.doubleValue.isFinite else { return usual }
            return n.doubleValue
        }
        layer.x = number("x", layer.x); layer.y = number("y", layer.y); layer.size = number("size", layer.size)
        layer.turn = number("turn", 0); layer.strength = number("strength", 1)
        layer.front = fields["front"] as? Bool; layer.pages = fields["pages"] as? Bool
        layer.edge = fields["edge"] as? Bool; layer.ink = fields["ink"] as? Bool
        if fields["tall"] is NSNumber { layer.tall = number("tall", 1) }
        layer.bend = (fields["bend"] as? String).flatMap { LetterBend(rawValue: $0)?.rawValue }
        layer.outline = fields["outline"] as? Bool; layer.stack = fields["stack"] as? Bool
        if let own = (fields["side"] as? String).flatMap({ hex($0) }), own != CoverRole.album { layer.side = own }
        layer.leftward = fields["leftward"] as? Bool
        if fields["spread"] is NSNumber { layer.spread = number("spread", 0) }
        if fields["lead"] is NSNumber { layer.lead = number("lead", 1) }
        layer.face = (fields["face"] as? String).flatMap { TitleFace(rawValue: $0)?.rawValue }
        layer.words = (fields["words"] as? String).map { clean($0, max: ThemeLayer.longest) }
        return layer.tidy()
    }

    /// Reads one shared theme. `id` is made here, never taken from the text,
    /// so a theme can't replace a built-in one or another of yours.
    static func read(_ text: String, id: String = "own-" + UUID().uuidString.prefix(8).lowercased()) -> Swift.Result<Result, Problem> {
        // Colours made for the desktop app: `[Scheme]` headings, not JSON.
        if case let schemes = ColorIni.read(text, id: id), let first = schemes.first {
            return .success(Result(spec: first, ignored: [], schemes: schemes))
        }
        guard text.utf8.count <= maxBytes else { return .failure(.tooBig) }
        guard let data = text.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data, options: []),
              let fields = object as? [String: Any] else { return .failure(.notText) }
        return read(fields: fields, id: id, needsMarker: true)
    }

    /// Reads the PC script's extra-themes.json: `{"themes": [ ... ]}`. Bad
    /// themes are skipped; the rest still load.
    static func readPack(_ data: Data) -> [ThemeSpec] {
        guard data.count <= maxPackBytes,
              let object = try? JSONSerialization.jsonObject(with: data, options: []),
              let list = (object as? [String: Any])?["themes"] as? [Any] else { return [] }
        var specs: [ThemeSpec] = []
        var seen = Set<String>()
        for case let fields as [String: Any] in list.prefix(maxThemesInPack) {
            // Packed themes keep their own id (a saved choice points at it), cleaned to safe letters.
            let raw = (fields["id"] as? String) ?? ""
            let id = String(raw.lowercased().unicodeScalars.filter { CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789-").contains($0) }.prefix(40))
            guard !id.isEmpty, seen.insert(id).inserted,
                  case .success(let result) = read(fields: fields, id: id, needsMarker: false) else { continue }
            specs.append(result.spec)
        }
        return specs
    }

    /// The on/off options, by the name they're shared under.
    private static let flags: [(String, WritableKeyPath<ThemeSpec, Bool?>)] = [
        ("artBlur", \.artBlur), ("titleTags", \.titleTags), ("titleTicker", \.titleTicker), ("titleColoured", \.titleColoured), ("titleLaps", \.titleLaps), ("barFolds", \.barFolds), ("playerGrows", \.playerGrows), ("queueInside", \.queueInside), ("calmPlayer", \.calmPlayer), ("artistMiddle", \.artistMiddle), ("homeArt", \.homeArt), ("homeWash", \.homeWash), ("coverEdges", \.coverEdges), ("litRoom", \.litRoom), ("speedLine", \.speedLine), ("liveLyric", \.liveLyric),
        ("waveScroll", \.waveScroll), ("artDrift", \.artDrift), ("waveBubbles", \.waveBubbles),
        ("miniVisualizer", \.miniVisualizer),
        ("tapToPlay", \.tapToPlay), ("pillMini", \.pillMini), ("songLengths", \.songLengths), ("outlineIcons", \.outlineIcons), ("oneShape", \.oneShape),
        ("coverBars", \.coverBars), ("stripes", \.stripes), ("reflection", \.reflection), ("noSeek", \.noSeek), ("quiet", \.quiet), ("noTitle", \.noTitle), ("display", \.display), ("volumeBar", \.volumeBar), ("rowLines", \.rowLines),
        ("titleCaps", \.titleCaps), ("grain", \.grain), ("smallCover", \.smallCover),
        ("noCover", \.noCover), ("titleWraps", \.titleWraps), ("lightPlayer", \.lightPlayer),
    ]

    /// The cover's size and place, and the wear: each from 0 to 1.
    private static let places: [(String, WritableKeyPath<ThemeSpec, Double?>)] = [("coverScale", \.coverScale), ("coverX", \.coverX), ("coverY", \.coverY), ("wear", \.wear),
                                                                            ("coverTurn", \.coverTurn), ("titleTurn", \.titleTurn), ("buttonSize", \.buttonSize), ("seekPlace", \.seekPlace), ("buttonsPlace", \.buttonsPlace)]

    private static let known: Set<String> = {
        // In steps: as one sum it was too much for the compiler.
        let words: [String] = ["visualizer", "titleSpot", "menus", "chrome", "discStyle", "likeMark", "titleFace", "artistFace", "coverInk", "sideLook", "titleSize", "titleSide", "buttonsSide", "fadeTo", "textSize", otherLook, layersKey]
        let basics: [String] = [marker, "id", "name", "detail", "dark", "coverTint", "radius", "font",
                                                 "seekBar", "layout", "playButton", "glass"]
        var all = Set<String>(words)
        all.formUnion(basics)
        all.formUnion(places.map { $0.0 })
        all.formUnion(ThemeSpec.pages.map { $0.name })
        all.formUnion(flags.map { $0.0 })
        all.formUnion(colourKeys)
        all.formUnion(photoKeys)
        return all
    }()

    private static func read(fields: [String: Any], id: String, needsMarker: Bool) -> Swift.Result<Result, Problem> {
        if needsMarker {
            guard fields[marker] is NSNumber || fields[marker] is String else { return .failure(.notATheme) }
        }
        var ignored = fields.keys.filter { !known.contains($0) }.sorted().map { "\"\(clean($0, max: 30))\" (not a theme setting)" }

        var colours: [String: String] = [:]
        for key in colourKeys {
            guard let value = fields[key] as? String, let hex = hex(value) else { return .failure(.missingColour(key)) }
            colours[key] = hex
        }

        func flag(_ key: String) -> Bool? {
            guard let value = fields[key] else { return nil }
            // JSON true/false only, not numbers or text.
            if let n = value as? NSNumber, CFGetTypeID(n) == CFBooleanGetTypeID() { return n.boolValue }
            ignored.append("\(key) (not true or false)")
            return nil
        }
        func pick(_ key: String, from allowed: [String]) -> String? {
            guard let value = fields[key] else { return nil }
            if let s = value as? String, allowed.contains(s) { return s }
            ignored.append("\(key) (not one of the app's own)")
            return nil
        }

        func number(_ key: String) -> Double? {
            guard let value = fields[key] else { return nil }
            if let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), n.doubleValue.isFinite { return n.doubleValue }
            ignored.append("\(key) (not a number)")
            return nil
        }
        // As far as the editor's own slider goes.
        let radius = number("radius").map { min(24, max(0, $0.rounded())) }

        let rawName = (fields["name"] as? String) ?? ""
        let name = clean(rawName, max: 30)
        let detail = (fields["detail"] as? String).map { clean($0, max: 80) }

        var spec = ThemeSpec(
            id: id, name: name.isEmpty ? "Shared theme" : name, detail: detail?.isEmpty == false ? detail : nil,
            background: colours["background"]!, tile: colours["tile"]!, text: colours["text"]!,
            dim: colours["dim"]!, accent: colours["accent"]!,
            dark: flag("dark"), coverTint: flag("coverTint"), radius: radius,
            font: pick("font", from: fonts),
            seekBar: pick("seekBar", from: SeekBarStyle.allCases.map(\.rawValue)),
            layout: pick("layout", from: PlayerLayout.allCases.map(\.rawValue)),
            playButton: pick("playButton", from: PlayButtonStyle.allCases.map(\.rawValue)),
            glass: flag("glass"))
        if let photo = pick(photoKey, from: PackedPhoto.allCases.map(\.rawValue)).flatMap(PackedPhoto.init) {
            spec.picture = photo.id
            spec.pictureLook = pick("photoLook", from: PictureLook.allCases.map(\.rawValue))
            spec.pictureForm = pick("photoForm", from: PhotoForm.allCases.map(\.rawValue))
            spec.pictureLit = flag("photoLit")
            for (key, path, range) in photoPlaces { spec[keyPath: path] = number(key).map { min(range.upperBound, max(range.lowerBound, $0)) } }
        }
        spec.titleSpot = pick("titleSpot", from: TitleSpot.allCases.map(\.rawValue))
        spec.visualizer = pick("visualizer", from: VisualizerStyle.allCases.map(\.rawValue))
        spec.menus = pick("menus", from: MenuStyle.allCases.map(\.rawValue))
        spec.chrome = pick("chrome", from: PlayerChrome.allCases.map(\.rawValue))
        spec.discStyle = pick("discStyle", from: DiscStyle.allCases.map(\.rawValue))
        spec.likeMark = pick("likeMark", from: LikeMark.allCases.map(\.rawValue))
        spec.titleFace = pick("titleFace", from: TitleFace.allCases.map(\.rawValue))
        spec.coverInk = pick("coverInk", from: CoverInk.allCases.map(\.rawValue))
        spec.sideLook = pick("sideLook", from: SideLook.allCases.map(\.rawValue))
        spec.artistFace = pick("artistFace", from: TitleFace.allCases.map(\.rawValue))
        spec.titleSize = pick("titleSize", from: TitleSize.allCases.map(\.rawValue))
        spec.titleSide = pick("titleSide", from: TitleSide.allCases.map(\.rawValue))
        spec.buttonsSide = pick("buttonsSide", from: TitleSide.allCases.map(\.rawValue))
        if let value = fields["fadeTo"] {
            // A colour of its own: it never follows the cover.
            if let s = value as? String, let colour = hex(s), colour != CoverRole.album { spec.fadeTo = colour } else { ignored.append("fadeTo (not a color)") }
        }
        spec.textSize = pick("textSize", from: TextSize.allCases.map(\.rawValue))
        if let value = fields[otherLook] {
            let look = value as? [String: Any] ?? [:]
            func colour(_ key: String) -> String? { (look[key] as? String).flatMap(hex) }
            if let b = colour("background"), let t = colour("tile"), let w = colour("text"), let d = colour("dim"), let a = colour("accent") {
                spec.other = ThemeLook(background: b, tile: t, text: w, dim: d, accent: a, fadeTo: colour("fadeTo").flatMap { $0 == CoverRole.album ? nil : $0 })
            } else { ignored.append("\(otherLook) (a color is missing)") }
        }
        if let value = fields[layersKey] {
            let given = value as? [Any] ?? []
            let good = given.prefix(ThemeLayer.most).compactMap(layer)
            if good.count < max(given.count, 1) { ignored.append("\(layersKey) (\(max(given.count, 1) - good.count) left out)") }
            if !good.isEmpty { spec.layers = good }
        }
        for (key, path) in places { spec[keyPath: path] = number(key).map { min(key == "coverScale" ? CoverPlace.scales.upperBound : 1, max(0, $0)) } }
        for page in ThemeSpec.pages { spec[keyPath: page.spec] = pick(page.name, from: page.all) }
        for (key, path) in flags { spec[keyPath: path] = flag(key) }
        return .success(Result(spec: spec, ignored: ignored))
    }

    /// "#RRGGBB" from "#RRGGBB" or "RRGGBB", or "album"; nothing else.
    static func hex(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        // A colour that follows the song's cover.
        if trimmed.lowercased() == CoverRole.album { return CoverRole.album }
        let digits = trimmed.hasPrefix("#") ? String(trimmed.dropFirst()) : trimmed
        guard digits.count == 6, digits.allSatisfy(\.isHexDigit) else { return nil }
        return "#" + digits.uppercased()
    }

    /// Plain words only: no control or invisible characters, no line breaks, short.
    static func clean(_ text: String, max: Int) -> String {
        // Control, invisible and direction-flipping characters become spaces.
        let kept = text.unicodeScalars.map { s -> Character in
            CharacterSet.controlCharacters.contains(s) || CharacterSet.illegalCharacters.contains(s)
                || s.properties.generalCategory == .format ? " " : Character(s)
        }
        let words = String(kept).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return String(words.prefix(max))
    }
}
