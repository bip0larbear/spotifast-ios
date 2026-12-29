import SwiftUI

/// What fits on a car's screen. Head-up displays and many radios show a song's
/// name on one short line and cut the rest off, so everything told to the
/// system (Bluetooth, CarPlay, the lock screen) is made to fit beforehand:
/// lyrics in pieces, one after another; names shortened between words.
enum CarText {
    static let key = "carDisplayWidth"
    /// A head-up display that cut lines off at 25 to 27 set this.
    static let standard = 24
    static let widths = 12...60
    struct Preset { let name: String, width: Int }
    static let presets = [Preset(name: "Small radio", width: 16), Preset(name: "Head-up display", width: standard),
                          Preset(name: "Wide screen", width: 32), Preset(name: "Don’t shorten", width: 0)]

    /// 0: nothing is cut.
    static var width: Int { width(stored: UserDefaults.standard.object(forKey: key) as? Int) }
    static func width(stored: Int?) -> Int {
        guard let stored else { return standard }
        return stored <= 0 ? 0 : min(widths.upperBound, max(widths.lowerBound, stored))
    }
    /// The room for one piece of a lyric: also uncut, a long line comes in
    /// pieces, as the lock screen scrolls too slowly to sing along with.
    static var lyric: Int { lyric(width) }
    static func lyric(_ width: Int) -> Int { width == 0 ? PlayerLine.fits : width }

    struct Song {
        var name: String
        /// "0.85×", when it isn't at its normal speed.
        var speed: String?
        var reverb = false
        var artist: String
        var album = ""
    }

    struct Fields: Equatable { var title, artist, album: String }

    /// Every word the system is told about the song playing here.
    static func fields(_ song: Song, line: String?, next: String?, later: String?, below: PlayerLine.Below, width: Int) -> Fields {
        let album = fit([song.reverb ? "\(song.album) · reverb" : song.album, song.album, plain(song.album)], width)
        guard let line else { return Fields(title: title(song, width), artist: fit([song.artist], width), album: album) }
        let named = titleAndArtist(song, width)
        var third = album
        if below == .lyric, let later { third = later } else if below != .album, next != nil { third = named }
        // Pieces fit already; a line that came whole is cut like the rest.
        return Fields(title: fit([line], lyric(width)), artist: next.map { fit([$0], lyric(width)) } ?? named, album: fit([third], width == 0 ? 0 : lyric(width)))
    }

    /// Another device's song: which device it is stays readable.
    static func elsewhere(name: String, artist: String, device: String, width: Int) -> Fields {
        let on = " · on \(device)", room = width - PlayerLine.width(on)
        let second = width == 0 ? artist + on : room >= 8 ? fit([artist], room) + on : fit([artist], width)
        return Fields(title: fit([name, plain(name)], width), artist: second, album: "")
    }

    /// The speed goes before any of the name does.
    static func title(_ song: Song, _ width: Int) -> String {
        let name = song.name.isEmpty ? "Spotifast" : song.name, bare = plain(name)
        guard song.speed != nil || song.reverb else { return fit([name, bare], width) }
        let speed = " · " + (song.speed ?? "1×")
        return fit([name + speed + (song.reverb ? " + reverb" : ""), name + speed, name, bare + speed, bare], width)
    }

    static func titleAndArtist(_ song: Song, _ width: Int) -> String {
        let whole = title(song, 0), name = song.name.isEmpty ? "Spotifast" : song.name, bare = plain(name)
        guard !song.artist.isEmpty else { return title(song, width) }
        return fit(["\(whole) · \(song.artist)", "\(name) · \(song.artist)", "\(bare) · \(song.artist)", name, bare], width)
    }

    /// The first that fits, or the last one shortened.
    static func fit(_ choices: [String], _ width: Int) -> String {
        guard width > 0 else { return choices.first ?? "" }
        return choices.first { PlayerLine.width($0) <= width } ?? cut(choices.last ?? "", width)
    }

    /// Without what stands after the name: "(feat. …)", "- Remastered 2011".
    static func plain(_ name: String) -> String {
        var out = name
        for mark in [" (", " [", " - "] {
            if let at = out.range(of: mark), at.lowerBound > out.startIndex { out = String(out[..<at.lowerBound]) }
        }
        return out
    }

    /// Between two words, with "…" to say so; inside a word only when it's the first.
    static func cut(_ text: String, _ width: Int) -> String {
        guard PlayerLine.width(text) > width else { return text }
        var out = ""
        for letter in text {
            if PlayerLine.width(out) + PlayerLine.width(String(letter)) > width - 1 { break }
            out.append(letter)
        }
        let rest = text.dropFirst(out.count).first
        if rest != " ", let space = out.lastIndex(of: " "), space > out.startIndex { out = String(out[..<space]) }
        return out.trimmingCharacters(in: CharacterSet(charactersIn: " ,;:-–·&([")) + "…"
    }
}

/// Settings: how much fits on the car's display.
struct CarDisplaySection: View {
    @AppStorage(CarText.key) private var width = CarText.standard
    /// Kept, so a number of your own that equals one of the choices stays yours.
    @AppStorage("carDisplayOwnWidth") private var custom = false

    private var isCustom: Bool { custom || !CarText.presets.contains { $0.width == width } }

    var body: some View {
        Section {
            Picker("Fit text to", selection: Binding(get: { isCustom ? -1 : width }, set: pick)) {
                ForEach(CarText.presets, id: \.width) { Text($0.name).tag($0.width) }
                Text("Custom").tag(-1)
            }
            .accessibilityIdentifier("carDisplayWidth")
            if isCustom {
                Stepper("\(width) characters", value: $width, in: CarText.widths)
                    .accessibilityIdentifier("carDisplayCustom")
                // What that many looks like, letter by letter.
                Text(CarText.cut("A song with a really long name that goes on and on, live", width))
                    .font(.body.monospaced()).lineLimit(1).minimumScaleFactor(0.4)
                    .accessibilityLabel("Example").accessibilityIdentifier("carDisplayExample")
            }
        } header: { Text("Car display") } footer: {
            Text("Many cars cut off a long song name or lyric. Lyrics come in pieces that fit\(width > 0 ? ", up to \(width) characters" : ""), one after another as they’re sung, and long names are shortened between words. It also counts on the Lock Screen, which gets the same text as the car. If yours still cuts words off, pick Custom and lower the number.")
        }
    }

    private func pick(_ new: Int) {
        custom = new == -1
        if new != -1 { width = new } else if width == 0 { width = CarText.standard }
    }
}
