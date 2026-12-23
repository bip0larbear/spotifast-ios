import CryptoKit
import Foundation

/// Spotify's answers that don't change from day to day (albums, artists,
/// songs), kept on the phone: a page you've opened shows at once next time,
/// also on a weak signal, and costs nothing from the request budget.
final class AnswerStore: @unchecked Sendable {
    static let shared = AnswerStore(folder: Storage.caches.appendingPathComponent("answers", isDirectory: true))
    let folder: URL
    private let queue = DispatchQueue(label: "answers", qos: .utility)

    init(folder: URL) {
        self.folder = folder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    /// How long an answer to `path` stays good, or nil when it's always asked.
    static func age(_ path: String) -> TimeInterval? {
        switch RequestGate.area(path) {
        case "albums", "tracks", "artists", "users": return 24 * 3600
        case "search": return 3600
        default: return nil
        }
    }

    private func file(_ path: String) -> URL {
        folder.appendingPathComponent(SHA256.hash(data: Data(path.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined())
    }

    func has(_ path: String, now: Date = Date()) -> Bool {
        guard let age = Self.age(path),
              let at = (try? FileManager.default.attributesOfItem(atPath: file(path).path))?[.modificationDate] as? Date else { return false }
        return now.timeIntervalSince(at) < age
    }

    func read(_ path: String, now: Date = Date()) -> Data? { has(path, now: now) ? try? Data(contentsOf: file(path)) : nil }

    func write(_ path: String, _ data: Data) {
        guard Self.age(path) != nil else { return }
        let url = file(path)
        queue.async { try? data.write(to: url, options: .atomic) }
    }

    func settle() { queue.sync {} }
}
