import Foundation

/// When the Mac app looks for an update (decision 041). Sparkle's own scheduler is off: a check
/// runs only when the app becomes active, and at most once a day, so nothing wakes in the background.
public enum UpdatePolicy {
    public static let interval: TimeInterval = 24 * 60 * 60

    /// The updater runs only in a build that carries a feed and a real EdDSA public key.
    /// A development build leaves the bundle-time placeholder, and has no updater.
    public static func isConfigured(feedURL: String?, publicKey: String?) -> Bool {
        guard let feedURL, let url = URL(string: feedURL), url.scheme == "https" || url.scheme == "http" else { return false }
        guard let key = publicKey?.trimmingCharacters(in: .whitespaces), !key.isEmpty, !key.hasPrefix("__"),
              let raw = Data(base64Encoded: key), raw.count == 32 else { return false }
        return true
    }

    /// True when automatic checks are on and the last check is a day old (or never ran).
    public static func shouldCheck(enabled: Bool, lastCheck: Date?, now: Date = Date()) -> Bool {
        guard enabled else { return false }
        guard let lastCheck else { return true }
        return now.timeIntervalSince(lastCheck) >= interval || lastCheck > now
    }
}
