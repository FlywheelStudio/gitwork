import Foundation
import Security

/// Session tokens, one per server, in the login keychain. Never written anywhere else.
public enum Keychain {
    static let service = "so.flywheel.gitwork.session"

    private static func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
    }

    public static func token(for server: URL) -> String? {
        var q = query(server.absoluteString)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    public static func setToken(_ token: String, for server: URL) -> Bool {
        let q = query(server.absoluteString)
        let data = Data(token.utf8)
        let update = SecItemUpdate(q as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if update == errSecSuccess { return true }
        var add = q
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        add[kSecAttrLabel as String] = "Gitwork session (\(server.host ?? server.absoluteString))"
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }

    public static func removeToken(for server: URL) {
        SecItemDelete(query(server.absoluteString) as CFDictionary)
    }
}
