import AppKit
import GitworkCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    private var mainWindow: MainWindowController?
    private var signInWindow: SignInWindowController?
    private(set) var model: AppModel?
    /// A `gitwork://sign-in` link that arrived before the sign-in window existed.
    private var pendingLink: URL?

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSAppleEventManager.shared().setEventHandler(self, andSelector: #selector(handleURL(_:reply:)),
                                                     forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL))
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = MainMenu.build()
        if let server = UserDefaults.standard.url(forKey: "server"), let token = Keychain.token(for: server) {
            openMain(server: server, token: token)
        } else {
            showSignIn()
        }
        Perf.mark("didFinishLaunching")
        Updater.shared.startSoon()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { (mainWindow?.window ?? signInWindow?.window)?.makeKeyAndOrderFront(nil) }
        return true
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        model?.appBecameActive()
        Updater.shared.appBecameActive()
    }
    func applicationDidResignActive(_ notification: Notification) {
        if !Perf.forceActive { model?.appResignedActive() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        mainWindow?.saveDraftsNow()
        model?.cache.flush()
    }

    // MARK: Windows

    func openMain(server: URL, token: String) {
        signInWindow?.close()
        signInWindow = nil
        let model = AppModel(server: server, token: token)
        model.onSignedOut = { [weak self] in self?.signedOut() }
        self.model = model
        let wc = MainWindowController(model: model)
        mainWindow = wc
        wc.showWindow(nil)
        model.start()
        if NSApp.isActive || Perf.forceActive { model.appBecameActive() }
    }

    private func signedOut() {
        mainWindow?.teardown()
        mainWindow?.close()
        mainWindow = nil
        model = nil
        showSignIn()
    }

    func showSignIn() {
        let wc = SignInWindowController { [weak self] server, token in
            UserDefaults.standard.set(server, forKey: "server")
            Keychain.setToken(token, for: server)
            self?.openMain(server: server, token: token)
        }
        signInWindow = wc
        wc.showWindow(nil)
        NSApp.activate()
        if let link = pendingLink {
            pendingLink = nil
            wc.handle(link: link)
        }
    }

    @objc private func handleURL(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
        guard let s = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue, let url = URL(string: s), url.scheme == "gitwork" else { return }
        // gitwork://sign-in#server=…&email=…&code=… (the "Open in the Mac app" link on /sign-in/verify).
        guard url.host == "sign-in" else { return }
        if model != nil { return } // Already signed in: ignore, never switch accounts from a link.
        if let signInWindow { signInWindow.handle(link: url) } else { pendingLink = url }
    }

    // MARK: Menu actions

    @objc func signOut(_ sender: Any?) {
        guard let model else { return }
        let drafts = model.cache.drafts().count
        if drafts > 0 {
            let alert = NSAlert()
            alert.messageText = "Sign out and discard \(drafts) unsaved draft\(drafts == 1 ? "" : "s")?"
            alert.informativeText = "Drafts are doc edits that are not on GitHub yet. Signing out deletes them from this Mac."
            alert.addButton(withTitle: "Cancel")
            alert.addButton(withTitle: "Sign Out")
            alert.alertStyle = .warning
            guard alert.runModal() == .alertSecondButtonReturn else { return }
        }
        model.signOut()
    }

    @objc func checkForUpdates(_ sender: Any?) { Updater.shared.checkNow() }

    @objc func toggleAutomaticUpdates(_ sender: Any?) { Updater.shared.automaticChecks.toggle() }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(checkForUpdates(_:)):
            return Updater.shared.canCheck
        case #selector(toggleAutomaticUpdates(_:)):
            item.state = Updater.shared.automaticChecks ? .on : .off
            return Updater.shared.isAvailable
        case #selector(signOut(_:)), #selector(openWeb(_:)):
            return model != nil
        default:
            return true
        }
    }

    @objc func openWeb(_ sender: Any?) {
        guard let model else { return }
        var url = model.server
        if let ws = model.workspace { url = url.appendingPathComponent("w/\(ws.id)") }
        NSWorkspace.shared.open(url)
    }
}

/// Launch timing for `--perf` runs: prints milliseconds since process start.
enum Perf {
    static let enabled = CommandLine.arguments.contains("--perf") || forceActive
    /// `--perf-active`: run the active-state timers (sync poll) without focus, to measure their
    /// cost from a script. macOS does not let a launched app take focus from the user's app.
    static let forceActive = CommandLine.arguments.contains("--perf-active")
    private static let start: Double = {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        sysctl(&mib, 4, &info, &size, nil, 0)
        let t = info.kp_proc.p_starttime
        return Double(t.tv_sec) + Double(t.tv_usec) / 1_000_000
    }()

    static func mark(_ label: String) {
        guard enabled else { return }
        let now = Date().timeIntervalSince1970
        FileHandle.standardError.write(Data(String(format: "[perf] %@ %.1f ms\n", label, (now - start) * 1000).utf8))
    }
}
