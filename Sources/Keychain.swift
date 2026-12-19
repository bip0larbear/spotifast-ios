import Foundation
import Security

/// Keeps the Spotify sign-in in the iPhone's Keychain, which survives
/// reinstalling the app (Sideloadly), unlike the app's own folder.
enum Keychain {
    private static let service = "app.spotifast.remote.sign-in"
    private static let defaultAccount = "spotify"

    private static func query(_ account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    static func save(_ text: String, account: String = defaultAccount) {
        let data = Data(text.utf8)
        let update: [String: Any] = [
            kSecValueData as String: data,
            // Readable with the phone locked once it was unlocked after a
            // restart, so a sign-in in the car still works.
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
        ]
        if SecItemUpdate(query(account) as CFDictionary, update as CFDictionary) == errSecItemNotFound {
            var item = query(account)
            item.merge(update) { _, new in new }
            SecItemAdd(item as CFDictionary, nil)
        }
    }

    static func load(account: String = defaultAccount) -> String? {
        var item = query(account)
        item[kSecReturnData as String] = true
        item[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(item as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func delete(account: String) {
        SecItemDelete(query(account) as CFDictionary)
    }
}
