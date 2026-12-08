import AppKit
import GitworkCore

/// "New task" (C): a title, the repo (the last one used first, decision 009), and a status.
@MainActor
enum NewTaskSheet {
    static func present(on window: NSWindow?, board: LinkedBoard, done: @escaping (String, String, String?) -> Void) {
        guard let window else { return }
        let alert = NSAlert()
        alert.messageText = "New Task"
        alert.addButton(withTitle: "Create")
        alert.addButton(withTitle: "Cancel")

        let title = NSTextField(frame: NSRect(x: 0, y: 58, width: 320, height: 24))
        title.placeholderString = "Title"
        title.setAccessibilityLabel("Title")
        let repo = NSPopUpButton(frame: NSRect(x: 0, y: 28, width: 320, height: 26))
        for r in board.repos {
            repo.addItem(withTitle: r.fullName)
            repo.lastItem?.representedObject = r.nodeId
        }
        if let last = board.lastRepoNodeId, let i = board.repos.firstIndex(where: { $0.nodeId == last }) { repo.selectItem(at: i) }
        let status = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 320, height: 26))
        status.addItem(withTitle: "No status")
        for o in RoleFields(board).status?.options ?? [] {
            status.addItem(withTitle: o.name)
            status.lastItem?.representedObject = o.id
        }
        if status.numberOfItems > 1 { status.selectItem(at: 1) }
        let box = NSView(frame: NSRect(x: 0, y: 0, width: 320, height: 84))
        for v in [title, repo, status] { box.addSubview(v) }
        alert.accessoryView = box
        alert.window.initialFirstResponder = title
        alert.beginSheetModal(for: window) { response in
            let t = title.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard response == .alertFirstButtonReturn, !t.isEmpty, let repoId = repo.selectedItem?.representedObject as? String else { return }
            done(t, repoId, status.selectedItem?.representedObject as? String)
        }
    }
}
