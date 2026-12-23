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

    /// The picked room, less when the phone is nearly full: other apps and
    /// iOS need what's left more than old songs do.
    static func fitting(_ limit: Int64, free: Int64?, used: Int64) -> Int64 {
        guard let free else { return limit }
        return min(limit, max(0, used + free - Storage.reserve))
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

    /// Free room the app leaves alone.
    static let reserve: Int64 = 500_000_000
    /// So little room that nothing more is kept, only played.
    static var isTight: Bool { free.map { $0 < reserve } ?? false }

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
        let free = free
        return UInt64(SongCacheSize.fitting(SongCacheSize.chosen.bytes(free: free, used: used), free: free, used: used))
    }

    /// Half-downloaded songs left when iOS closed the app mid-download. Only
    /// before the engine starts, whose own downloads look the same.
    static func removeLeftoverDownloads(in folder: URL = FileManager.default.temporaryDirectory) {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.lastPathComponent.hasPrefix(".tmp") || file.lastPathComponent.hasPrefix(DayReport.name) { try? FileManager.default.removeItem(at: file) }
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

    /// Keeps a folder's files within `room`; the longest untouched go first.
    static func keep(_ folder: URL, within room: Int64) {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .totalFileAllocatedSizeKey]
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys))) ?? []
        let known = files.map { url in (url: url, values: try? url.resourceValues(forKeys: keys)) }
            .sorted { ($0.values?.contentModificationDate ?? .distantPast) > ($1.values?.contentModificationDate ?? .distantPast) }
        var total: Int64 = 0
        for file in known {
            total += Int64(file.values?.totalFileAllocatedSize ?? 0)
            if total > room { try? FileManager.default.removeItem(at: file.url) }
        }
    }

    /// Every ten minutes the app is awake, off the main thread: the folders
    /// stay within their room, and songs make way when the phone fills up.
    static func upkeep(engine: Engine?) {
        tidy()
        engine?.setCacheLimit(bytes: songLimit())
        if isTight { CoverCache.urlCache.removeAllCachedResponses(); keep(CanvasStore.folder, within: 0) }
    }

    /// For the day log: what takes how much.
    static var summary: String {
        let all = size(of: caches), songs = size(of: songs), canvas = size(of: CanvasStore.folder)
        return "songs \(text(songs)), Canvas \(text(canvas)), covers and the rest \(text(max(0, all - songs - canvas))), log \(text(size(ofFile: DayLog.shared.file))), free \(free.map(text) ?? "?")"
    }

    private static func size(ofFile url: URL) -> Int64 { Int64((try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) }

    /// Lyrics are looked up again after a month, so older files are no use;
    /// song lists of pages not opened for two months go too.
    static func tidy() {
        removeOld(in: caches.appendingPathComponent("lyrics"), days: 30)
        CanvasStore.trim()
        removeOld(in: AnswerStore.shared.folder, days: 1)
        TrackStore.shared.tidy()
        // Text and tiny files: these only stop them piling up for years.
        for folder in [caches.appendingPathComponent("lyrics"), AnswerStore.shared.folder, songs.appendingPathComponent("waveforms")] {
            keep(folder, within: 20_000_000)
        }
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
