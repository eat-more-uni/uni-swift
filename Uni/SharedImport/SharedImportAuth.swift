import Foundation
import Security

enum SharedImportAuth {
    private static let service = "com.eatmoreuni.uni.share-import"
    private static let account = "session"

    private struct Credential: Codable {
        let accessToken: String
        let expiresAt: TimeInterval
    }

    static func store(accessToken: String, expiresAt: TimeInterval) {
        guard let data = try? JSONEncoder().encode(Credential(
            accessToken: accessToken,
            expiresAt: expiresAt
        )) else { return }
        clear()
        var query = itemQuery
        query[kSecValueData as String] = data
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(query as CFDictionary, nil)
    }

    static func accessToken() -> String? {
        var query = itemQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data,
              let credential = try? JSONDecoder().decode(Credential.self, from: data),
              credential.expiresAt > Date().timeIntervalSince1970 + 30
        else { return nil }
        return credential.accessToken
    }

    static func clear() {
        SecItemDelete(itemQuery as CFDictionary)
    }

    private static var itemQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessGroup as String: SharedImportInbox.groupIdentifier,
        ]
    }
}
