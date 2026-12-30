import Foundation

/// The few photos that come with the app, for themes that start from one.
/// A theme names one of these and nothing else: never a file or an address.
/// Who took them is in THIRD_PARTY_NOTICES.md.
enum PackedPhoto: String, CaseIterable {
    case nightDrive = "night-drive", rainyWindow = "rainy-window", blueRidge = "blue-ridge", dunes, deepWater = "deep-water"

    private static let mark = "packed-"
    /// What a theme's `picture` holds for it: your own photos have a random name.
    var id: String { Self.mark + rawValue }
    var url: URL? { Bundle.main.url(forResource: "photo-" + rawValue, withExtension: "jpg") }

    static func of(_ id: String?) -> PackedPhoto? {
        guard let id, id.hasPrefix(mark) else { return nil }
        return PackedPhoto(rawValue: String(id.dropFirst(mark.count)))
    }

    /// The ready themes made from them, to start your own from.
    static let themes: [ThemeSpec] = Gallery.packed().filter { of($0.picture) != nil }
}
