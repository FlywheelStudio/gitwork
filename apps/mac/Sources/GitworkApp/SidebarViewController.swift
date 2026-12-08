import AppKit
import GitworkCore

/// The sidebar: workspace picker, the task views, and the docs tree (each repo a folder,
/// decision 038). A status line at the bottom says whether the board is live, syncing or offline.
@MainActor
final class SidebarViewController: NSViewController, NSOutlineViewDataSource, NSOutlineViewDelegate {
    final class Node: NSObject {
        enum Kind { case section, list, board, repo, folder, doc, file }
        let kind: Kind
        let title: String
        let repo: String?
        let path: String?
        var children: [Node] = []
        var badge: String?

        init(_ kind: Kind, _ title: String, repo: String? = nil, path: String? = nil, children: [Node] = []) {
            self.kind = kind
            self.title = title
            self.repo = repo
            self.path = path
            self.children = children
        }

        var key: String { "\(kind)|\(repo ?? "")|\(path ?? title)" }
    }

    private let outline = NSOutlineView()
    private let workspacePopup = NSPopUpButton()
    private let status = NSTextField(labelWithString: "")
    private var roots: [Node] = []
    private var docsSignature: [String] = []
    private let model: AppModel
    var onSelectList: (() -> Void)?
    var onSelectBoard: (() -> Void)?
    var onOpenDoc: ((String, String) -> Void)?
    var onOpenFile: ((String, String) -> Void)?

    init(model: AppModel) {
        self.model = model
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        workspacePopup.target = self
        workspacePopup.action = #selector(workspaceChanged)
        workspacePopup.isBordered = false
        workspacePopup.font = .systemFont(ofSize: 13, weight: .semibold)
        workspacePopup.setAccessibilityLabel("Workspace")

        let column = NSTableColumn(identifier: .init("main"))
        outline.addTableColumn(column)
        outline.outlineTableColumn = column
        outline.headerView = nil
        outline.style = .sourceList
        outline.rowSizeStyle = .default
        outline.floatsGroupRows = false
        outline.dataSource = self
        outline.delegate = self
        outline.autosaveExpandedItems = false
        outline.setAccessibilityLabel("Sidebar")
        let scroll = NSScrollView()
        scroll.documentView = outline
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true

        status.font = Theme.small
        status.textColor = .secondaryLabelColor
        status.lineBreakMode = .byTruncatingTail

        let stack = NSStackView(views: [workspacePopup, scroll, status])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.edgeInsets = NSEdgeInsets(top: 8, left: 8, bottom: 10, right: 8)
        for v in [workspacePopup, scroll, status] {
            v.translatesAutoresizingMaskIntoConstraints = false
            v.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -16).isActive = true
        }
        let effect = NSVisualEffectView()
        effect.material = .sidebar
        effect.blendingMode = .behindWindow
        stack.translatesAutoresizingMaskIntoConstraints = false
        effect.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: effect.leadingAnchor), stack.trailingAnchor.constraint(equalTo: effect.trailingAnchor),
            stack.topAnchor.constraint(equalTo: effect.safeAreaLayoutGuide.topAnchor), stack.bottomAnchor.constraint(equalTo: effect.bottomAnchor),
        ])
        view = effect
    }

    func refresh() {
        // Workspaces
        let list = model.me?.workspaces ?? []
        if workspacePopup.numberOfItems != list.count || zip(workspacePopup.itemArray, list).contains(where: { ($0.representedObject as? String) != $1.id }) {
            workspacePopup.removeAllItems()
            for w in list {
                workspacePopup.addItem(withTitle: list.count > 1 && Set(list.map(\.accountName)).count > 1 ? "\(w.accountName) / \(w.name)" : w.name)
                workspacePopup.lastItem?.representedObject = w.id
            }
        }
        if let ws = model.workspace, let i = workspacePopup.itemArray.firstIndex(where: { ($0.representedObject as? String) == ws.id }) {
            workspacePopup.selectItem(at: i)
        }

        // Tree: rebuild only when the docs list changed.
        let sig = (model.docs?.repos ?? []).map { "\($0.repoNodeId)|\($0.status)|\($0.files.map(\.path).joined(separator: ","))" }
        let drafts = Set(model.cache.drafts().map { "\($0.repo)|\($0.path)" })
        if roots.isEmpty || sig != docsSignature {
            docsSignature = sig
            let selectedKey = (outline.item(atRow: outline.selectedRow) as? Node)?.key
            roots = [
                Node(.section, "Tasks", children: [Node(.list, "List"), Node(.board, "Board")]),
                Node(.section, "Docs", children: docTree()),
            ]
            outline.reloadData()
            outline.expandItem(roots[0])
            outline.expandItem(roots[1])
            for r in roots[1].children { outline.expandItem(r) }
            if let selectedKey { select(key: selectedKey) }
        }
        for r in roots[1].children { markDrafts(r, drafts) }

        // Status line
        var parts: [String] = []
        if model.offline { parts.append("Offline · showing cached data") } else if let s = model.store, s.syncing && s.lastSyncedAt == nil { parts.append("Loading…") } else if let e = model.store?.lastError { parts.append(e.message) } else { parts.append("Live") }
        if !drafts.isEmpty { parts.append("\(drafts.count) draft\(drafts.count == 1 ? "" : "s")") }
        status.stringValue = parts.joined(separator: " · ")
        status.textColor = model.offline ? .systemOrange : .secondaryLabelColor
    }

    private func markDrafts(_ node: Node, _ drafts: Set<String>) {
        let had = node.badge
        node.badge = node.kind == .doc && drafts.contains("\(node.repo ?? "")|\(node.path ?? "")") ? "●" : nil
        if had != node.badge { outline.reloadItem(node) }
        for c in node.children { markDrafts(c, drafts) }
    }

    private func docTree() -> [Node] {
        guard let docs = model.docs else { return [Node(.file, "Loading…")] }
        if !docs.linked { return [Node(.file, "No repos linked")] }
        return docs.repos.map { repo in
            let node = Node(.repo, repo.fullName.split(separator: "/").last.map(String.init) ?? repo.fullName, repo: repo.repoNodeId)
            if repo.status != "ok" {
                node.children = [Node(.file, repo.status == "unsynced" ? "Not loaded from GitHub yet" : repo.status == "missing" ? "No such folder" : "Unavailable")]
                return node
            }
            var folders: [String: Node] = ["": node]
            func folder(_ path: String) -> Node {
                if let f = folders[path] { return f }
                let parentPath = (path as NSString).deletingLastPathComponent
                let f = Node(.folder, (path as NSString).lastPathComponent, repo: repo.repoNodeId, path: path)
                folder(parentPath).children.append(f)
                folders[path] = f
                return f
            }
            for file in repo.files {
                let rel = repo.root.isEmpty ? file.path : String(file.path.dropFirst(repo.root.count + 1))
                let dir = (rel as NSString).deletingLastPathComponent
                let leaf = Node(file.kind == "doc" ? .doc : .file, (rel as NSString).lastPathComponent, repo: repo.repoNodeId, path: file.path)
                folder(dir).children.append(leaf)
            }
            sort(node)
            return node
        }
    }

    /// Folders first, then files, each by name.
    private func sort(_ n: Node) {
        n.children.sort { a, b in
            let af = a.kind == .folder, bf = b.kind == .folder
            if af != bf { return af }
            return a.title.localizedStandardCompare(b.title) == .orderedAscending
        }
        n.children.forEach(sort)
    }

    func select(key: String) {
        func find(_ nodes: [Node]) -> Node? {
            for n in nodes { if n.key == key { return n }; if let f = find(n.children) { return f } }
            return nil
        }
        guard let n = find(roots) else { return }
        let row = outline.row(forItem: n)
        if row >= 0 { outline.selectRowIndexes([row], byExtendingSelection: false) }
    }

    func selectView(board: Bool) { select(key: "\(board ? Node.Kind.board : .list)||\(board ? "Board" : "List")") }

    @objc private func workspaceChanged() {
        guard let id = workspacePopup.selectedItem?.representedObject as? String, id != model.workspace?.id,
              let ws = model.me?.workspaces.first(where: { $0.id == id }) else { return }
        roots = []
        model.selectWorkspace(ws)
    }

    // MARK: Outline

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        (item as? Node)?.children.count ?? roots.count
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        (item as? Node)?.children[index] ?? roots[index]
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool { !((item as? Node)?.children.isEmpty ?? true) }

    func outlineView(_ outlineView: NSOutlineView, isGroupItem item: Any) -> Bool { (item as? Node)?.kind == .section }

    func outlineView(_ outlineView: NSOutlineView, shouldSelectItem item: Any) -> Bool {
        guard let n = item as? Node else { return false }
        return n.kind == .list || n.kind == .board || n.kind == .doc || (n.kind == .file && n.path != nil)
    }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let n = item as? Node else { return nil }
        let id = NSUserInterfaceItemIdentifier(n.kind == .section ? "HeaderCell" : "DataCell")
        let cell = outlineView.makeView(withIdentifier: id, owner: nil) as? NSTableCellView ?? {
            let c = NSTableCellView()
            c.identifier = id
            let tf = NSTextField(labelWithString: "")
            tf.lineBreakMode = .byTruncatingTail
            tf.translatesAutoresizingMaskIntoConstraints = false
            c.addSubview(tf)
            c.textField = tf
            if n.kind != .section {
                let iv = NSImageView()
                iv.translatesAutoresizingMaskIntoConstraints = false
                c.addSubview(iv)
                c.imageView = iv
                NSLayoutConstraint.activate([
                    iv.leadingAnchor.constraint(equalTo: c.leadingAnchor, constant: 2), iv.centerYAnchor.constraint(equalTo: c.centerYAnchor),
                    iv.widthAnchor.constraint(equalToConstant: 16), iv.heightAnchor.constraint(equalToConstant: 16),
                    tf.leadingAnchor.constraint(equalTo: iv.trailingAnchor, constant: 6),
                ])
            } else {
                tf.leadingAnchor.constraint(equalTo: c.leadingAnchor, constant: 2).isActive = true
            }
            NSLayoutConstraint.activate([tf.centerYAnchor.constraint(equalTo: c.centerYAnchor), tf.trailingAnchor.constraint(lessThanOrEqualTo: c.trailingAnchor, constant: -4)])
            return c
        }()
        cell.textField?.stringValue = n.badge.map { "\(n.title)  \($0)" } ?? n.title
        let symbol: String? = switch n.kind {
        case .list: "list.bullet"
        case .board: "rectangle.split.3x1"
        case .repo: "shippingbox"
        case .folder: "folder"
        case .doc: "doc.text"
        case .file: n.path == nil ? nil : "doc"
        case .section: nil
        }
        cell.imageView?.image = symbol.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }
        return cell
    }

    func outlineViewSelectionDidChange(_ notification: Notification) {
        guard let n = outline.item(atRow: outline.selectedRow) as? Node else { return }
        switch n.kind {
        case .list: onSelectList?()
        case .board: onSelectBoard?()
        case .doc: if let r = n.repo, let p = n.path { onOpenDoc?(r, p) }
        case .file: if let r = n.repo, let p = n.path { onOpenFile?(r, p) }
        default: break
        }
    }
}
