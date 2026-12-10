import Foundation
import Security
import Synchronization
import os

/// Secrets in the login keychain (generic passwords, service = bundle id).
enum KeychainStore {
    static let transcriptionAPIKeyAccount = "transcription.apiKey"

    private static var service: String { Bundle.main.bundleIdentifier ?? "com.meetingrecorder.meety" }
    /// Answers of the keychain in this process, absent values included. Only for the app, where
    /// `set` (Settings) is the one writer; a change made elsewhere (Keychain Access, another
    /// process) is seen at the next launch. Long-lived readers that don't write use `uncachedString`.
    private static let cache = Mutex<[String: String?]>([:])

    static func string(for account: String) -> String? {
        if let cached = cache.withLock({ $0[account] }) { return cached }
        let (value, definitive) = read(account)
        // Absent is cached as `.some(nil)`; a refusal or a locked keychain is asked again next time.
        if definitive { cache.withLock { _ = $0.updateValue(value, forKey: account) } }
        return value
    }

    /// Straight from the keychain, for the MCP process: the app may change the key while it runs.
    static func uncachedString(for account: String) -> String? {
        read(account).value
    }

    /// `definitive`: found or not found, as opposed to an error (access refused, keychain locked).
    private static func read(_ account: String) -> (value: String?, definitive: Bool) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else {
            return (nil, status == errSecItemNotFound)
        }
        return (String(data: data, encoding: .utf8), true)
    }

    /// Stores `value`, or deletes the item when it is empty.
    static func set(_ value: String, for account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
        cache.withLock { $0[account] = nil }  // forgotten: the next read asks the keychain
        guard !value.isEmpty else { return }

        var attributes = query
        attributes[kSecValueData as String] = Data(value.utf8)
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        let status = SecItemAdd(attributes as CFDictionary, nil)
        if status != errSecSuccess {
            Log.settings.error("Keychain write failed for \(account, privacy: .public): \(status)")
        }
    }
}
