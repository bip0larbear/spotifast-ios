import SwiftUI

/// How much room songs may take, picked in Settings > Storage.
enum SongCacheSize: Int, CaseIterable, Identifiable {
    /// By how much room the phone has.
    case automatic = 0
    case mb500 = 500, gb1 = 1000, gb2 = 2000, gb5 = 5000

    static let key = "songCacheMB"
    var id: Int { rawValue }

    static var chosen: SongCacheSize {
        SongCacheSize(rawValue: UserDefaults.standard.integer(forKey: key)) ?? .automatic
    }

    var name: String {
        self == .automatic ? "Automatic" : Storage.text(Int64(rawValue) * 1_000_000)
    }

    func bytes(free: Int64?, used: Int64) -> Int64 {
        self == .automatic ? Self.automatic(free: free, used: used) : Int64(rawValue) * 1_000_000
    }

    /// A twentieth of the room there would be without the cache, from 100 MB
    /// (about 10 songs) to 2 GB: 500 MB on a phone with 10 GB free. Counting
    /// what the cache uses keeps the size steady as it fills.
    static func automatic(free: Int64?, used: Int64) -> Int64 {
        guard let free, free > 0 else { return 500_000_000 }
        return min(2_000_000_000, max(100_000_000, (free + used) / 20))
    }
}

/// Everything Spotifast keeps only to be quick: songs, waveforms, covers
/// and lyrics. All of it is in Caches, which iOS may empty when
/// the phone is full, and can be fetched again. The sign-in, themes,
/// settings, queue and song lists (`TrackStore`) live elsewhere and are never touched here.
enum Storage {
    static var caches: URL { FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0] }
    static var songs: URL { caches.appendingPathComponent("Spotifast", isDirectory: true) }

    static func text(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }

    static func size(of folder: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey, .isRegularFileKey]
        guard let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: Array(keys)) else { return 0 }
        var total: Int64 = 0
        for case let file as URL in files {
            guard let values = try? file.resourceValues(forKeys: keys), values.isRegularFile == true else { continue }
            total += Int64(values.totalFileAllocatedSize ?? 0)
        }
        return total
    }

    static var free: Int64? {
        try? caches.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage
    }

    /// Room for songs right now. `old`: where earlier builds kept them.
    static func songLimit(old: URL? = nil) -> UInt64 {
        let used = size(of: songs) + (old.map(size(of:)) ?? 0)
        return UInt64(SongCacheSize.chosen.bytes(free: free, used: used))
    }

    /// Half-downloaded songs left when iOS closed the app mid-download. Only
    /// before the engine starts, whose own downloads look the same.
    static func removeLeftoverDownloads(in folder: URL = FileManager.default.temporaryDirectory) {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.lastPathComponent.hasPrefix(".tmp") { try? FileManager.default.removeItem(at: file) }
    }

    /// Files in a folder not written for `days` days.
    static func removeOld(in folder: URL, days: Double, keeping: String? = nil) {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for file in files where keeping.map({ !file.lastPathComponent.hasPrefix($0) }) ?? true {
            guard let date = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                  Date().timeIntervalSince(date) > days * 24 * 3600 else { continue }
            try? FileManager.default.removeItem(at: file)
        }
    }

    /// Lyrics are looked up again after a month, so older files are no use;
    /// song lists of pages not opened for two months go too.
    static func tidy() {
        removeOld(in: caches.appendingPathComponent("lyrics"), days: 30)
        CanvasStore.trim()
        removeOld(in: AnswerStore.shared.folder, days: 1)
        TrackStore.shared.tidy()
    }

    static func clear(engine: Engine?) {
        engine?.clearCache()
        CoverCache.urlCache.removeAllCachedResponses()
        removeOld(in: caches.appendingPathComponent("lyrics"), days: -1)
        removeOld(in: CanvasStore.folder, days: -1)
        removeOld(in: AnswerStore.shared.folder, days: -1)
    }
}

/// Settings > Storage: what the app keeps, how much it may, and clearing it.
struct StorageSection: View {
    @Environment(\.theme) private var theme
    @EnvironmentObject private var model: AppModel
    @AppStorage(SongCacheSize.key) private var choice = SongCacheSize.automatic.rawValue
    @State private var used: Int64?
    @State private var limit: Int64?
    @State private var working = false
    @State private var cleared: String?

    var body: some View {
        Section {
            LabeledContent {
                Text(used.map(Storage.text) ?? "Checking…")
            } label: { Label("Used for quick starts", systemImage: "internaldrive") }
                .accessibilityIdentifier("storageUsed")
                .task { await measure() }
            Picker("Room for songs", selection: $choice) {
                ForEach(SongCacheSize.allCases) { size in
                    Text(size == .automatic && choice == size.rawValue && limit != nil
                         ? "Automatic (\(Storage.text(limit!)))" : size.name).tag(size.rawValue)
                }
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("songCacheSize")
            .onChange(of: choice) { _, _ in
                Task {
                    let engine = model.engine
                    await Task.detached { engine?.setCacheLimit(bytes: Storage.songLimit()) }.value
                    await measure()
                }
            }
            Button(working ? "Clearing…" : cleared ?? "Clear cache") { clear() }
                .disabled(working || cleared != nil)
                .accessibilityIdentifier("clearCache")
        } header: {
            Text("Storage")
        } footer: {
            Text("Songs you've played, covers, lyrics and Canvas videos stay on this \(UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone") so they start at once and use less data. When it's full, the songs you haven't played for longest go first. Clearing keeps your sign-in, themes and settings.")
        }
    }

    private func measure() async {
        let found = await Task.detached { (Storage.size(of: Storage.caches), Int64(Storage.songLimit())) }.value
        used = found.0
        limit = found.1
    }

    private func clear() {
        working = true
        Task {
            let engine = model.engine
            let before = used ?? 0
            await Task.detached { Storage.clear(engine: engine) }.value
            await measure()
            Haptics.success()
            working = false
            cleared = "Cleared \(Storage.text(max(0, before - (used ?? 0))))"
        }
    }
}
