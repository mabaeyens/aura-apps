import Foundation

/// The line the hero shows when the AEMET key needs attention: already expired or rejected by AEMET, or about
/// to expire. AEMET keys now last 3 months, so every user meets this, and it has to be visible without opening
/// Ajustes. Pure so the wording and thresholds can be tested.
public enum KeyNotice {
    /// How far ahead of the expiry the hero starts to warn.
    public static let warningWindow: TimeInterval = 7 * 86_400

    /// The text to show, or nil when the key is fine (or there is no key; that case has its own banner).
    public static func text(expiry: Date?, rejected: Bool, now: Date) -> String? {
        if rejected { return auraString("key.notice.expired") }
        guard let expiry else { return nil }
        let remaining = expiry.timeIntervalSince(now)
        if remaining <= 0 { return auraString("key.notice.expired") }
        guard remaining <= warningWindow else { return nil }
        let days = Int((remaining / 86_400).rounded(.up))
        switch days {
        case ...1: return auraString("key.notice.expiresTomorrow")
        default:   return auraString("key.notice.expiresIn", days)
        }
    }

    /// `text` for the stored key and the shared rejection flag.
    public static func current(now: Date = Date()) -> String? {
        guard AuraKeychain.apiKey() != nil else { return nil }
        return text(expiry: AuraKeychain.apiKeyExpiry(), rejected: SharedCache.keyRejected, now: now)
    }
}
