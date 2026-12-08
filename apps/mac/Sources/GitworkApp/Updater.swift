import AppKit
import GitworkCore
import Sparkle

/// Sparkle updates (decision 041). Starts after the first paint, never schedules its own timer, and
/// checks only when the app becomes active (`UpdatePolicy`). Every update must carry an EdDSA
/// signature from the key in Info.plist (`SUPublicEDKey`), and a Developer ID signature.
@MainActor
final class Updater: NSObject, SPUUpdaterDelegate {
    static let shared = Updater()
    static let autoCheckKey = "autoUpdateCheck"
    /// Test feeds only (`-updateFeed <url>`); the EdDSA signature check still applies.
    nonisolated static let feedOverrideKey = "updateFeed"

    private var updater: SPUUpdater?
    private var starting = false

    var isAvailable: Bool {
        let info = Bundle.main.infoDictionary
        let feed = UserDefaults.standard.string(forKey: Self.feedOverrideKey) ?? info?["SUFeedURL"] as? String
        return UpdatePolicy.isConfigured(feedURL: feed, publicKey: info?["SUPublicEDKey"] as? String)
    }

    var automaticChecks: Bool {
        get { UserDefaults.standard.object(forKey: Self.autoCheckKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: Self.autoCheckKey) }
    }

    /// Called once the main window has painted: launch never waits on Sparkle.
    func startSoon() {
        guard isAvailable, updater == nil, !starting else { return }
        starting = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            MainActor.assumeIsolated { self?.start() }
        }
    }

    private func start() {
        let driver = SPUStandardUserDriver(hostBundle: .main, delegate: nil)
        let u = SPUUpdater(hostBundle: .main, applicationBundle: .main, userDriver: driver, delegate: self)
        // Our activation check replaces Sparkle's scheduler (and its first-launch permission prompt;
        // the app menu has the switch).
        u.automaticallyChecksForUpdates = false
        do {
            try u.start()
            updater = u
        } catch {
            NSLog("Gitwork: updater did not start: %@", error.localizedDescription)
        }
        starting = false
        if NSApp.isActive || Perf.forceActive { appBecameActive() }
    }

    func appBecameActive() {
        guard let updater, !updater.sessionInProgress,
              UpdatePolicy.shouldCheck(enabled: automaticChecks, lastCheck: updater.lastUpdateCheckDate) else { return }
        updater.checkForUpdatesInBackground()
    }

    /// The menu command: shows Sparkle's window, including "You're up to date".
    func checkNow() {
        if updater == nil { start() }
        updater?.checkForUpdates()
    }

    var canCheck: Bool { isAvailable && (updater?.canCheckForUpdates ?? true) }

    // MARK: SPUUpdaterDelegate

    nonisolated func feedURLString(for updater: SPUUpdater) -> String? {
        UserDefaults.standard.string(forKey: Self.feedOverrideKey)
    }

    // Logged in --perf runs only, to test the update path end to end.
    nonisolated private func trace(_ s: String) {
        if CommandLine.arguments.contains("--perf") || CommandLine.arguments.contains("--perf-active") {
            FileHandle.standardError.write(Data("[update] \(s)\n".utf8))
        }
    }
    nonisolated func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) { trace("found \(item.displayVersionString)") }
    nonisolated func updaterDidNotFindUpdate(_ updater: SPUUpdater) { trace("no update") }
    nonisolated func updater(_ updater: SPUUpdater, didDownloadUpdate item: SUAppcastItem) { trace("downloaded \(item.displayVersionString)") }
    nonisolated func updater(_ updater: SPUUpdater, willInstallUpdate item: SUAppcastItem) { trace("installing \(item.displayVersionString)") }
    nonisolated func updater(_ updater: SPUUpdater, didAbortWithError error: Error) { trace("aborted: \(error.localizedDescription)") }
}
