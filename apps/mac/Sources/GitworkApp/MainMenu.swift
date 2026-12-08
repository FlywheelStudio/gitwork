import AppKit

/// The menu bar. Board shortcuts come from the shared keymap (KeyRouter); the menus show the
/// standard Mac ones and give every command a place to be found.
@MainActor
enum MainMenu {
    static func build() -> NSMenu {
        let bar = NSMenu()

        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About Gitwork", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(withTitle: "Check for Updates…", action: #selector(AppDelegate.checkForUpdates(_:)), keyEquivalent: "")
        appMenu.addItem(withTitle: "Check for Updates Automatically", action: #selector(AppDelegate.toggleAutomaticUpdates(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Open in Browser", action: #selector(AppDelegate.openWeb(_:)), keyEquivalent: "")
        appMenu.addItem(withTitle: "Sign Out…", action: #selector(AppDelegate.signOut(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide Gitwork", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let others = appMenu.addItem(withTitle: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        others.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Gitwork", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        add(appMenu, title: "Gitwork", to: bar)

        let file = NSMenu(title: "File")
        file.addItem(withTitle: "New Task", action: #selector(MainWindowController.newTask(_:)), keyEquivalent: "")
        file.addItem(withTitle: "Save Doc", action: #selector(DocEditorViewController.saveDocument(_:)), keyEquivalent: "s")
        file.addItem(withTitle: "Refresh", action: #selector(MainWindowController.refresh(_:)), keyEquivalent: "r")
        file.addItem(.separator())
        file.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        add(file, title: "File", to: bar)

        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.addItem(.separator())
        let find = edit.addItem(withTitle: "Find…", action: #selector(NSTextView.performFindPanelAction(_:)), keyEquivalent: "f")
        find.tag = Int(NSFindPanelAction.showFindPanel.rawValue)
        add(edit, title: "Edit", to: bar)

        let view = NSMenu(title: "View")
        view.addItem(withTitle: "List", action: #selector(MainWindowController.showList(_:)), keyEquivalent: "1")
        view.addItem(withTitle: "Board", action: #selector(MainWindowController.showBoard(_:)), keyEquivalent: "2")
        view.addItem(.separator())
        view.addItem(withTitle: "Command Menu", action: #selector(MainWindowController.openCommandMenu(_:)), keyEquivalent: "k")
        view.addItem(.separator())
        let sidebar = view.addItem(withTitle: "Toggle Sidebar", action: #selector(NSSplitViewController.toggleSidebar(_:)), keyEquivalent: "s")
        sidebar.keyEquivalentModifierMask = [.command, .control]
        add(view, title: "View", to: bar)

        let window = NSMenu(title: "Window")
        window.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        window.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        add(window, title: "Window", to: bar)
        NSApp.windowsMenu = window

        let help = NSMenu(title: "Help")
        help.addItem(withTitle: "Keyboard Shortcuts", action: #selector(MainWindowController.showShortcuts(_:)), keyEquivalent: "/")
        add(help, title: "Help", to: bar)
        NSApp.helpMenu = help
        return bar
    }

    private static func add(_ menu: NSMenu, title: String, to bar: NSMenu) {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = menu
        bar.addItem(item)
    }
}
