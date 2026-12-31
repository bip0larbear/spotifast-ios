import Foundation

/// Settings > Developer: the app as someone new sees it. What you have is put
/// aside, whole, and comes back with one tap; or it is erased for good.
/// Asked for in the app, done when it next opens, before anything reads a
/// setting or a file. Each step can be done twice: an app closed halfway
/// goes on where it was.
struct FreshStart {
    enum Wish: String { case aside, back, erase }
    private enum Step: String { case putting, away, clearing, returning }

    /// The sign-ins, wherever they are kept.
    struct Vault {
        var load: (String) -> String?
        var save: (String, String) -> Void
        var delete: (String) -> Void
        static let keychain = Vault(load: { Keychain.load(account: $0) }, save: { Keychain.save($0, account: $1) }, delete: { Keychain.delete(account: $0) })
    }

    /// The folder above the ones that are moved.
    let library: URL
    let folders: [URL]
    let settings: UserDefaults
    let domain: String
    var vault = Vault.keychain
    static let accounts = ["spotify", "web-tokens"]

    static let app = FreshStart(library: FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0],
                                folders: [FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0], Storage.caches],
                                settings: .standard, domain: Bundle.main.bundleIdentifier ?? "spotifast")

    private var files: FileManager { .default }
    private var aside: URL { library.appendingPathComponent("Set aside", isDirectory: true) }
    private var wishFile: URL { library.appendingPathComponent("fresh-start.txt") }
    private var stepFile: URL { aside.appendingPathComponent("step.txt") }
    private var settingsFile: URL { aside.appendingPathComponent("settings.plist") }
    private func kept(_ folder: URL) -> URL { aside.appendingPathComponent(folder.lastPathComponent, isDirectory: true) }
    private func put(_ account: String) -> String { "aside-" + account }

    /// Your things are waiting.
    var isAway: Bool { step != nil }
    private var step: Step? { (try? String(contentsOf: stepFile, encoding: .utf8)).flatMap(Step.init) }
    private func reach(_ step: Step) throws { try step.rawValue.write(to: stepFile, atomically: true, encoding: .utf8) }

    /// For when the app next opens. Nothing is touched before that.
    func ask(_ wish: Wish) -> Bool { (try? wish.rawValue.write(to: wishFile, atomically: true, encoding: .utf8)) != nil }

    /// First thing at launch.
    func run() {
        let wish = (try? String(contentsOf: wishFile, encoding: .utf8)).flatMap(Wish.init)
        guard wish != nil || (step != nil && step != .away) else { return }
        do {
            switch wish {
            case .aside: try putAside()
            case .back: try bringBack()
            // Never while your own things are away: they would be all that is left.
            case .erase: if !isAway { try erase() }
            // Closed halfway, and the wish already gone.
            case nil: if step == .putting { try putAside() } else { try bringBack() }
            }
            try? files.removeItem(at: wishFile)
        } catch {
            // As it was, or as far as it got: the next launch goes on.
            if step == nil { try? files.removeItem(at: wishFile) }
        }
    }

    // MARK: The three

    private func putAside() throws {
        if step == .away { return }
        if step == nil {
            try? files.removeItem(at: aside)
            try files.createDirectory(at: aside, withIntermediateDirectories: true)
            var folder = aside
            var values = URLResourceValues()
            // Holds the sign-in, which stays off backups.
            values.isExcludedFromBackup = true
            try folder.setResourceValues(values)
            for account in Self.accounts { vault.delete(put(account)) }
            let all = settings.persistentDomain(forName: domain) ?? [:]
            try PropertyListSerialization.data(fromPropertyList: all, format: .binary, options: 0).write(to: settingsFile, options: .atomic)
            try reach(.putting)
        }
        for account in Self.accounts {
            guard let secret = vault.load(account) else { continue }
            vault.save(secret, put(account))
            // Never gone from one place before it is in the other.
            guard vault.load(put(account)) == secret else { throw CocoaError(.fileWriteUnknown) }
            vault.delete(account)
        }
        for folder in folders { try move(from: folder, to: kept(folder)) }
        clearSettings()
        try reach(.away)
    }

    private func bringBack() throws {
        guard let now = step else { return }
        if now == .putting || now == .away { try reach(.clearing) }
        if now != .returning {
            // Only what the new user made is in these now.
            for folder in folders { clear(folder) }
            try reach(.returning)
        }
        for folder in folders { try move(from: kept(folder), to: folder) }
        for account in Self.accounts {
            guard let secret = vault.load(put(account)) else { vault.delete(account); continue }
            vault.save(secret, account)
            guard vault.load(account) == secret else { throw CocoaError(.fileWriteUnknown) }
        }
        let all = try PropertyListSerialization.propertyList(from: Data(contentsOf: settingsFile), format: nil) as? [String: Any] ?? [:]
        settings.setPersistentDomain(all, forName: domain)
        settings.synchronize()
        try files.removeItem(at: aside)
        for account in Self.accounts { vault.delete(put(account)) }
    }

    private func erase() throws {
        for folder in folders { clear(folder) }
        for account in Self.accounts { vault.delete(account) }
        clearSettings()
    }

    // MARK: Parts

    private func clearSettings() {
        settings.removePersistentDomain(forName: domain)
        settings.synchronize()
    }

    /// iOS keeps things of its own in Caches.
    private func ours(in folder: URL) -> [URL] {
        ((try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { !$0.lastPathComponent.hasPrefix("com.apple.") && $0.lastPathComponent != domain }
    }

    private func clear(_ folder: URL) { ours(in: folder).forEach { try? files.removeItem(at: $0) } }

    private func move(from: URL, to: URL) throws {
        try files.createDirectory(at: to, withIntermediateDirectories: true)
        for item in ours(in: from) {
            let place = to.appendingPathComponent(item.lastPathComponent)
            if files.fileExists(atPath: place.path) { try files.removeItem(at: place) }
            try files.moveItem(at: item, to: place)
        }
    }
}
