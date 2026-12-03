import Foundation
import Security

/// Minimal Keychain wrapper for the single secret Aura stores: the AEMET API key.
///
/// The key never lives in the binary or the repo — only here, in the Keychain. Later phases
/// move this into a shared access group so widgets and the Watch read the same item; for now
/// it is app-local.
public enum AuraKeychain {
    /// Account under which the AEMET key is stored.
    public static let apiKeyAccount = "aemet-api-key"

    private static let service = "com.mab.Aura"

    /// Store (or replace) the AEMET API key. Passing an empty string deletes it.
    ///
    /// A valid AEMET key is a JWT with no internal whitespace, but email clients line-wrap it, so a
    /// paste can carry a newline or space in the middle that end-trimming leaves in place. That
    /// corrupts the stored key and AEMET rejects it with a 401, so strip every whitespace character,
    /// not just the ends.
    /// Returns false when the Keychain rejected the write, so a caller can tell the key was not saved.
    @discardableResult
    public static func setAPIKey(_ key: String) -> Bool {
        // A new (or removed) key voids any backoff earned by the old one.
        SharedCache.refreshBackoffUntil = nil
        let cleaned = key.filter { !$0.isWhitespace }
        guard !cleaned.isEmpty else { delete(account: apiKeyAccount); return true }
        return save(cleaned, account: apiKeyAccount)
    }

    /// The stored AEMET API key, or nil if none has been set.
    public static func apiKey() -> String? {
        load(account: apiKeyAccount)
    }

    /// When the stored key stops working, read from the `exp` claim of the key (an AEMET key is a JWT).
    /// Nil when there is no key or it carries no readable expiry. Decoded on the device; the key goes nowhere.
    public static func apiKeyExpiry() -> Date? {
        apiKey().flatMap(expiry(ofKey:))
    }

    /// The `exp` claim of a JWT-shaped key, as a date, or nil if the key isn't a JWT or has no `exp`.
    public static func expiry(ofKey key: String) -> Date? {
        let parts = key.filter { !$0.isWhitespace }.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3 else { return nil }
        var b64 = parts[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        b64 += String(repeating: "=", count: (4 - b64.count % 4) % 4)
        guard let data = Data(base64Encoded: b64),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let exp = json["exp"] as? Double else { return nil }
        return Date(timeIntervalSince1970: exp)
    }

    /// Whether `text` is shaped like an AEMET key: three dot-separated base64url segments (a JWT), after
    /// whitespace is stripped. A shape check only, so a stray clipboard (a URL, a sentence) is never saved.
    public static func looksLikeKey(_ text: String) -> Bool {
        let parts = text.filter { !$0.isWhitespace }.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3 else { return false }
        let allowed = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_=")
        return parts.allSatisfy { !$0.isEmpty && $0.allSatisfy(allowed.contains) } && parts[0].count > 8
    }

    /// The portal page where a new key is requested.
    public static let requestURL = URL(string: "https://opendata.aemet.es/")!

    // MARK: - Generic item access

    private static func save(_ value: String, account: String) -> Bool {
        let data = Data(value.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        // `ThisDeviceOnly`: a credential should never leave this device. Without it the key is copied
        // into encrypted device backups and restored onto a new device; with it, a device migration
        // simply re-prompts for the key. Setting it on the update path too migrates existing installs
        // the next time the key is saved.
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var insert = query
            insert[kSecValueData as String] = data
            insert[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            return SecItemAdd(insert as CFDictionary, nil) == errSecSuccess
        }
        return status == errSecSuccess
    }

    private static func load(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data,
              let value = String(data: data, encoding: .utf8) else { return nil }
        return value
    }

    private static func delete(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }
}
