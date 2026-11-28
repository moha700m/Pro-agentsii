import Foundation
import Security

/// Provider keys and MCP tokens live in the iOS Keychain (this device only), never in the JSON store.
enum Keychain {
    private static let service = "com.moha700m.agentsii.keys"

    @discardableResult
    static func set(_ value: String, for account: String) -> Bool {
        delete(account)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: Data(value.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let status = SecItemAdd(query as CFDictionary, nil)
        if status == errSecSuccess { FallbackVault.delete(account); return true }
        // Some sideloading setups strip keychain entitlements; fall back to an encrypted, file-protected vault.
        return FallbackVault.set(value, for: account)
    }

    static func get(_ account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        if SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data {
            return String(data: data, encoding: .utf8)
        }
        return FallbackVault.get(account)
    }

    static func delete(_ account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
        FallbackVault.delete(account)
    }

    static func hint(for key: String) -> String {
        let k = key.trimmed
        guard k.count > 4 else { return "••••" }
        return "••••" + k.suffix(4)
    }
}

import CryptoKit

/// AES-GCM encrypted file vault used only if the Keychain refuses writes.
enum FallbackVault {
    private static var dir: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let d = base.appendingPathComponent("vault", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
    private static var keyURL: URL { dir.appendingPathComponent(".k") }
    private static func symmetricKey() -> SymmetricKey {
        if let d = try? Data(contentsOf: keyURL), d.count == 32 { return SymmetricKey(data: d) }
        let k = SymmetricKey(size: .bits256)
        let d = k.withUnsafeBytes { Data($0) }
        try? d.write(to: keyURL, options: [.atomic, .completeFileProtection])
        return k
    }
    private static func url(_ account: String) -> URL {
        let safe = account.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? account
        return dir.appendingPathComponent(safe + ".bin")
    }
    static func set(_ value: String, for account: String) -> Bool {
        guard let sealed = try? AES.GCM.seal(Data(value.utf8), using: symmetricKey()), let combined = sealed.combined else { return false }
        return (try? combined.write(to: url(account), options: [.atomic, .completeFileProtection])) != nil
    }
    static func get(_ account: String) -> String? {
        guard let d = try? Data(contentsOf: url(account)),
              let box = try? AES.GCM.SealedBox(combined: d),
              let plain = try? AES.GCM.open(box, using: symmetricKey()) else { return nil }
        return String(data: plain, encoding: .utf8)
    }
    static func delete(_ account: String) { try? FileManager.default.removeItem(at: url(account)) }
}
