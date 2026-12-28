import Foundation

/// An equalizer setting with a name: one that comes with the app, or yours.
struct SoundPreset: Codable, Equatable, Identifiable {
    var name: String
    var gains: [Double]
    var id: String { name }
}

/// The equalizer settings you saved, like the buttons on a car stereo. Kept
/// apart from the screen so the rules can be tested.
struct OwnSounds: Codable, Equatable {
    private(set) var all: [SoundPreset] = []
    static let key = "ownSounds"
    static let longest = 24

    static func clean(_ name: String) -> String {
        String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(longest)).trimmingCharacters(in: .whitespaces)
    }

    func named(_ name: String) -> SoundPreset? {
        let wanted = Self.clean(name).lowercased()
        return all.first { $0.name.lowercased() == wanted }
    }

    /// Under a name you used before, the new sound takes the old one's place.
    @discardableResult mutating func save(_ gains: [Double], as name: String) -> SoundPreset? {
        let name = Self.clean(name)
        guard !name.isEmpty, gains.count == 10 else { return nil }
        let new = SoundPreset(name: name, gains: gains.map { min(12, max(-12, $0)) })
        if let at = all.firstIndex(where: { $0.name.lowercased() == name.lowercased() }) { all[at] = new } else { all.append(new) }
        return new
    }

    /// Not onto another one's name: that would lose a sound.
    @discardableResult mutating func rename(_ old: String, to name: String) -> Bool {
        let name = Self.clean(name)
        guard !name.isEmpty, let at = all.firstIndex(where: { $0.name == old }) else { return false }
        if let other = named(name), other.name != old { return false }
        all[at].name = name
        return true
    }

    /// The one taken out, with its place, to put back.
    mutating func remove(_ name: String) -> (at: Int, sound: SoundPreset)? {
        guard let at = all.firstIndex(where: { $0.name == name }) else { return nil }
        return (at, all.remove(at: at))
    }

    mutating func putBack(_ sound: SoundPreset, at: Int) {
        guard named(sound.name) == nil else { return }
        all.insert(sound, at: min(at, all.count))
    }

    /// "My sound", then "My sound 2" and so on.
    var freeName: String {
        var name = "My sound", n = 2
        while named(name) != nil { name = "My sound \(n)"; n += 1 }
        return name
    }

    static func saved(in store: UserDefaults = .standard) -> OwnSounds {
        guard !Demo.on, let data = store.data(forKey: key), let own = try? JSONDecoder().decode(OwnSounds.self, from: data) else { return OwnSounds() }
        return OwnSounds(all: own.all.filter { $0.gains.count == 10 && !$0.name.isEmpty })
    }

    func keep(in store: UserDefaults = .standard) {
        guard !Demo.on, let data = try? JSONEncoder().encode(self) else { return }
        store.set(data, forKey: Self.key)
    }
}

extension AppModel {
    /// The bands: 32, 64, 125, 250, 500, 1k, 2k, 4k, 8k and 16k hertz.
    static let eqPresets: [SoundPreset] = [
        SoundPreset(name: "Flat", gains: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
        SoundPreset(name: "Bass boost", gains: [6, 5, 4, 2, 0, 0, 0, 0, 0, 0]),
        SoundPreset(name: "Treble boost", gains: [0, 0, 0, 0, 0, 1, 2, 4, 5, 6]),
        SoundPreset(name: "Vocal", gains: [-2, -2, -1, 1, 3, 3, 2, 0, -1, -2]),
        SoundPreset(name: "Loudness", gains: [5, 3, 0, 0, -1, 0, 0, 2, 4, 5]),
        SoundPreset(name: "Late night", gains: [-3, -2, 0, 1, 2, 2, 1, 0, -2, -3]),
        SoundPreset(name: "Acoustic", gains: [3, 3, 2, 1, 1, 1, 2, 3, 2, 1]),
        SoundPreset(name: "Classical", gains: [3, 3, 2, 1, -1, -1, 0, 2, 3, 3]),
        SoundPreset(name: "Dance", gains: [4, 6, 4, 0, 1, 2, 4, 3, 2, 0]),
        SoundPreset(name: "Deep", gains: [4, 3, 2, 1, 2, 2, 0, -2, -3, -4]),
        SoundPreset(name: "Electronic", gains: [5, 4, 1, 0, -2, 1, 0, 1, 4, 5]),
        SoundPreset(name: "Hip-hop", gains: [5, 4, 2, 3, -1, -1, 1, 0, 2, 3]),
        SoundPreset(name: "Jazz", gains: [3, 2, 1, 2, -1, -1, 0, 1, 2, 3]),
        SoundPreset(name: "Latin", gains: [4, 2, 0, 0, -1, -1, -1, 0, 3, 5]),
        SoundPreset(name: "Lounge", gains: [-2, -1, 0, 1, 3, 2, 0, -1, 1, 1]),
        SoundPreset(name: "Piano", gains: [2, 1, 0, 2, 2, 1, 3, 4, 2, 3]),
        SoundPreset(name: "Pop", gains: [-1, 0, 1, 2, 4, 4, 2, 0, -1, -1]),
        SoundPreset(name: "R&B", gains: [3, 6, 5, 1, -2, -1, 2, 2, 3, 3]),
        SoundPreset(name: "Rock", gains: [5, 4, 3, 1, -1, -1, 1, 3, 4, 4]),
        SoundPreset(name: "Small speakers", gains: [-4, 2, 5, 4, 2, 1, 0, 1, 2, 2]),
        SoundPreset(name: "Spoken word", gains: [-5, -3, 0, 1, 3, 4, 4, 3, 1, -1]),
        SoundPreset(name: "Less bass", gains: [-6, -5, -4, -2, 0, 0, 0, 0, 0, 0]),
        SoundPreset(name: "Less treble", gains: [0, 0, 0, 0, 0, -1, -2, -4, -5, -6]),
    ]
}
