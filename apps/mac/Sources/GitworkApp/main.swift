import AppKit

// No storyboard, no nib: the window and menus are built in code, so launch reads nothing it does
// not need.
MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.regular)
    app.run()
}
