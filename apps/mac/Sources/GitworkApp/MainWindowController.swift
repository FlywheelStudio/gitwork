import AppKit
import GitworkCore

/// The main window: sidebar | content (list, board or doc) | task panel.
@MainActor
final class MainWindowController: NSWindowController, NSWindowDelegate {
    enum Content: Equatable { case list, board, doc(String, String) }

    let model: AppModel
    private let split = NSSplitViewController()
    private let sidebar: SidebarViewController
    private let list = TaskListViewController()
    private let kanban = KanbanViewController()
    private let panel: TaskPanelViewController
    private let actions: TaskActions
    private let container = NSViewController()
    private let palette = CommandPalette()
    private let toast = NSTextField(labelWithString: "")
    private let search = NSSearchField()
    private let empty = NSTextField(wrappingLabelWithString: "")
    private var panelItem: NSSplitViewItem!
    private var editor: DocEditorViewController?
    private(set) var content: Content = .list
    private var matcher = KeyMatcher()
    private var monitor: Any?
    private var query = ""
    private var firstPaint = false

    init(model: AppModel) {
        self.model = model
        actions = TaskActions(model: model)
        sidebar = SidebarViewController(model: model)
        panel = TaskPanelViewController(model: model, actions: actions)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1180, height: 760),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = "Gitwork"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.minSize = NSSize(width: 720, height: 420)
        window.tabbingMode = .disallowed
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self
        build()
        // Setting the content view controller sized the window to its views' minimum.
        if !window.setFrameUsingName("GitworkMain") {
            window.setContentSize(NSSize(width: 1180, height: 760))
            window.center()
        }
        window.setFrameAutosaveName("GitworkMain")
        if UserDefaults.standard.string(forKey: "view") == "board" { content = .board }
        wire()
        render()
        sidebar.selectView(board: content == .board)
        installKeyRouter()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    // MARK: Layout

    private func build() {
        let sidebarItem = NSSplitViewItem(sidebarWithViewController: sidebar)
        sidebarItem.minimumThickness = 200
        sidebarItem.maximumThickness = 320
        sidebarItem.canCollapse = true

        search.placeholderString = "Filter tasks"
        search.sendsSearchStringImmediately = true
        search.target = self
        search.action = #selector(searchChanged)
        search.setAccessibilityLabel("Filter tasks")
        toast.font = Theme.small
        toast.textColor = .secondaryLabelColor
        toast.alignment = .right
        empty.alignment = .center
        empty.textColor = .secondaryLabelColor
        empty.isHidden = true
        let top = NSStackView(views: [search, toast])
        top.edgeInsets = NSEdgeInsets(top: 8, left: 12, bottom: 6, right: 12)
        search.widthAnchor.constraint(lessThanOrEqualToConstant: 280).isActive = true
        toast.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let body = NSView()
        for vc in [list, kanban] {
            container.addChild(vc)
            body.addSubview(vc.view)
            vc.view.frame = body.bounds
            vc.view.autoresizingMask = [.width, .height]
        }
        body.addSubview(empty)
        empty.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            empty.centerXAnchor.constraint(equalTo: body.centerXAnchor), empty.centerYAnchor.constraint(equalTo: body.centerYAnchor),
            empty.widthAnchor.constraint(lessThanOrEqualToConstant: 380),
        ])
        let stack = NSStackView(views: [top, body])
        stack.orientation = .vertical
        stack.spacing = 0
        for v in [top, body] { v.translatesAutoresizingMaskIntoConstraints = false; v.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true }
        container.view = stack
        topBar = top
        bodyView = body

        let contentItem = NSSplitViewItem(viewController: container)
        contentItem.minimumThickness = 360
        panelItem = NSSplitViewItem(inspectorWithViewController: panel)
        panelItem.minimumThickness = 260
        panelItem.maximumThickness = 420
        panelItem.isCollapsed = true
        split.addSplitViewItem(sidebarItem)
        split.addSplitViewItem(contentItem)
        split.addSplitViewItem(panelItem)
        split.splitView.autosaveName = "GitworkSplit"
        window?.contentViewController = split
    }

    private var topBar: NSView!
    private var bodyView: NSView!

    private func wire() {
        model.onChange = { [weak self] in self?.render() }
        sidebar.onSelectList = { [weak self] in self?.show(.list) }
        sidebar.onSelectBoard = { [weak self] in self?.show(.board) }
        sidebar.onOpenDoc = { [weak self] repo, path in self?.show(.doc(repo, path)) }
        sidebar.onOpenFile = { [weak self] repo, path in self?.openInBrowser(repo: repo, path: path) }
        list.onSelection = { [weak self] tasks in self?.selectionChanged(tasks) }
        list.onOpen = { [weak self] t in self?.openPanel(t) }
        kanban.onSelection = { [weak self] tasks in self?.selectionChanged(tasks) }
        kanban.onOpen = { [weak self] t in self?.openPanel(t) }
        kanban.onMove = { [weak self] task, option in
            guard let self, let field = self.model.store?.linked.map(RoleFields.init)?.status else { return }
            self.actions.setOption([task], field: field, optionId: option)
        }
        actions.onError = { [weak self] m in self?.flash(m, error: true) }
        actions.onNotice = { [weak self] m in self?.flash(m) }
    }

    // MARK: Rendering

    func render() {
        sidebar.refresh()
        guard let store = model.store else {
            showEmpty(model.me == nil ? "Loading…" : "You are not in a workspace yet. Create one in the browser.")
            return
        }
        kanban.canWrite = store.snapshot?.canWrite == true
        switch store.snapshot?.board {
        case .linked(let board)?:
            if !board.board.available { showEmpty("The board is not available. It may have been deleted on GitHub, or the GitHub App lost access.") }
            else if case .doc = content {
                empty.isHidden = true
            } else {
                empty.isHidden = true
                list.view.isHidden = content != .list
                kanban.view.isHidden = content != .board
                if content == .list { list.update(board, query: query) }
                if content == .board { kanban.update(board, query: query) }
            }
            if !panelItem.isCollapsed { panel.show(currentTargets) }
        case .unlinked?:
            showEmpty("This workspace has no board yet. An Admin links a GitHub board in the browser (Settings → GitHub).")
        case nil:
            showEmpty(model.offline ? "Offline, and this board is not cached on this Mac yet." : "Loading…")
        }
        if !firstPaint, store.snapshot != nil {
            firstPaint = true
            // Measured after the rows exist: the first frame with tasks.
            DispatchQueue.main.async { Perf.mark("first rows painted") }
        }
    }

    private func showEmpty(_ s: String) {
        empty.stringValue = s
        empty.isHidden = false
        list.view.isHidden = true
        kanban.view.isHidden = true
    }

    func show(_ c: Content) {
        if case .doc = content, c != content { editor?.close(); editor?.view.removeFromSuperview(); editor?.removeFromParent(); editor = nil }
        content = c
        switch c {
        case .list, .board:
            UserDefaults.standard.set(c == .board ? "board" : "list", forKey: "view")
            topBar.isHidden = false
            list.view.isHidden = c != .list
            kanban.view.isHidden = c != .board
            sidebar.selectView(board: c == .board)
            render()
            window?.makeFirstResponder(c == .list ? list.table : kanban.view)
        case let .doc(repo, path):
            topBar.isHidden = true
            list.view.isHidden = true
            kanban.view.isHidden = true
            empty.isHidden = true
            panelItem.animator().isCollapsed = true
            let e = DocEditorViewController(model: model, repo: repo, path: path)
            container.addChild(e)
            bodyView.addSubview(e.view)
            e.view.frame = bodyView.bounds
            e.view.autoresizingMask = [.width, .height]
            editor = e
            window?.makeFirstResponder(e.textView)
        }
    }

    // MARK: Selection and panel

    private var currentTargets: [TaskView] {
        let sel = content == .board ? kanban.selectedTasks : list.selectedTasks
        // Refresh from the store so the panel shows the newest values.
        guard let tasks = model.store?.linked?.tasks else { return sel }
        let byId = Dictionary(tasks.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return sel.compactMap { byId[$0.id] }
    }

    private var focused: TaskView? { content == .board ? kanban.focusedTask : list.focusedTask }

    private func selectionChanged(_ tasks: [TaskView]) {
        if !panelItem.isCollapsed { panel.show(currentTargets) }
    }

    private func openPanel(_ t: TaskView) {
        panelItem.animator().isCollapsed = false
        panel.show(currentTargets.isEmpty ? [t] : currentTargets)
    }

    private func togglePanel() {
        guard !currentTargets.isEmpty else { return flash("Move to a task first (J / K).") }
        panelItem.animator().isCollapsed.toggle()
        if !panelItem.isCollapsed { panel.show(currentTargets) }
    }

    private func flash(_ s: String, error: Bool = false) {
        toast.stringValue = s
        toast.textColor = error ? .systemRed : .secondaryLabelColor
        let current = s
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            if self?.toast.stringValue == current { self?.toast.stringValue = "" }
        }
        if error, case .doc = content { NSSound.beep() }
    }

    // MARK: Keyboard (the shared keymap, decision 028)

    private func installKeyRouter() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            // Local monitors run on the main thread.
            let handled = MainActor.assumeIsolated { self?.route(event) == true }
            return handled ? nil : event
        }
    }

    private static func keyName(_ e: NSEvent) -> String {
        switch e.specialKey {
        case .downArrow?: return "ArrowDown"
        case .upArrow?: return "ArrowUp"
        case .leftArrow?: return "ArrowLeft"
        case .rightArrow?: return "ArrowRight"
        case .carriageReturn?, .enter?: return "Enter"
        case .tab?: return "Tab"
        case .delete?: return "Backspace"
        default: break
        }
        if e.keyCode == 53 { return "Escape" }
        return e.charactersIgnoringModifiers ?? ""
    }

    /// True when the event ran a command and must not reach the responder chain.
    private func route(_ event: NSEvent) -> Bool {
        guard event.window === window, !palette.isOpen else { return false }
        let f = event.modifierFlags
        let input = KeyInput(key: Self.keyName(event), command: f.contains(.command), control: f.contains(.control), shift: f.contains(.shift), option: f.contains(.option))
        let typing: Bool = {
            guard let tv = window?.firstResponder as? NSTextView else { return false }
            return tv.isEditable
        }()
        var scopes = ["global"]
        if content == .list || content == .board {
            scopes.append("list")
            if !currentTargets.isEmpty || focused != nil { scopes.append("task") }
        }
        let result = matcher.press(input, active: scopes, now: event.timestamp)
        switch result {
        case .none: return false
        case .pending: return !typing
        case .command(let id):
            if typing && Keymap.command(id)?.inInputs != true { return false }
            // In the doc editor, ⌘Z is the text's own undo.
            if id == "edit.undo", case .doc = content { return false }
            return run(id)
        }
    }

    @discardableResult
    func run(_ id: String) -> Bool {
        let targets = currentTargets.isEmpty ? focused.map { [$0] } ?? [] : currentTargets
        let single = targets.count == 1 ? targets[0] : nil
        let roles = model.store?.linked.map(RoleFields.init)
        switch id {
        case "menu.open": openCommandMenu(nil)
        case "search.open": openSearch()
        case "help.shortcuts": showShortcuts(nil)
        case "task.create": newTask(nil)
        case "edit.undo": actions.undo()
        case "escape":
            if !panelItem.isCollapsed { panelItem.animator().isCollapsed = true }
            else if content == .list { list.table.deselectAll(nil) }
            else { return false }
        case "go.tasks": show(content == .board ? .board : .list)
        case "go.members": openWeb("members")
        case "go.settings": openWeb("settings")
        case "view.toggle": show(content == .list ? .board : .list)
        case "view.list": show(.list)
        case "view.board": show(.board)
        case "view.timeline": flash("The timeline comes to the Mac app in 1.1. Use the browser for now.")
        case "list.down", "list.up", "list.extendDown", "list.extendUp":
            let step = id.hasSuffix("own") ? 1 : -1
            let extend = id.contains("extend")
            if content == .board { kanban.move(step, extend: extend) } else { list.move(step, extend: extend) }
        case "list.select": if content == .list { list.toggleFocused() }
        case "list.selectAll": if content == .list { list.selectAll() } else { return false }
        case "list.peek": togglePanel()
        case "list.open": if let t = focused { openPanel(t) }
        case "task.status": pick(roles?.status, "status", targets)
        case "task.priority": pick(roles?.priority, "priority", targets)
        case "task.estimate", "task.dueDate", "task.cycle":
            flash("Edit this field in the browser for now; the Mac app sets status and priority.")
        case "task.close": if let t = single { actions.toggleState(t) }
        case "task.copyId": if let t = single { actions.copy(BoardGrouping.reference(t), what: "ID") }
        case "task.copyUrl": if let t = single { actions.copy(actions.appURL(t), what: "URL") }
        case "task.copyBranch": if let t = single, let b = BoardGrouping.branchName(t) { actions.copy(b, what: "branch name") }
        default: return false
        }
        return true
    }

    private func pick(_ field: FieldView?, _ name: String, _ targets: [TaskView]) {
        guard actions.canWrite else { return flash("Your role cannot edit tasks.") }
        guard let field else { return flash("This board has no \(name) field.") }
        guard !targets.isEmpty else { return flash("Move to a task first (J / K), or select some (X).") }
        var items = (field.options ?? []).map { o in
            PaletteItem(title: o.name, color: Theme.color(o.color)) { [weak self] in self?.actions.setOption(targets, field: field, optionId: o.id) }
        }
        items.append(PaletteItem(title: "No \(name)") { [weak self] in self?.actions.setOption(targets, field: field, optionId: nil) })
        palette.show(over: window, placeholder: targets.count == 1 ? "Set \(name)…" : "Set \(name) for \(targets.count) tasks…", items: items)
    }

    private func openSearch() {
        guard let tasks = model.store?.linked?.tasks else { return }
        palette.show(over: window, placeholder: "Search tasks…") { [weak self] q in
            let hits = q.isEmpty ? Array(tasks.prefix(50)) : tasks.lazy.filter {
                $0.title.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil || $0.shortId.localizedCaseInsensitiveContains(q)
            }.prefix(50).map { $0 }
            return hits.map { t in
                PaletteItem(title: t.title, detail: t.shortId) { [weak self] in
                    guard let self else { return }
                    if self.content != .list && self.content != .board { self.show(.list) }
                    if self.content == .board { self.kanban.select(id: t.id) } else { self.list.select(id: t.id) }
                    self.openPanel(t)
                }
            }
        }
    }

    private func openWeb(_ page: String) {
        guard let ws = model.workspace else { return }
        NSWorkspace.shared.open(model.server.appendingPathComponent("w/\(ws.id)/\(page)"))
    }

    private func openInBrowser(repo: String, path: String) {
        guard let ws = model.workspace else { return }
        var c = URLComponents(url: model.server, resolvingAgainstBaseURL: false)!
        c.path = "/w/\(ws.id)/docs/\(repo)/\(path)"
        if let url = c.url { NSWorkspace.shared.open(url) }
    }

    // MARK: Menu actions

    @objc func openCommandMenu(_ sender: Any?) {
        var items: [PaletteItem] = []
        for c in Keymap.commands where c.id != "menu.open" && c.id != "escape" {
            items.append(PaletteItem(title: c.label, detail: c.group, shortcut: Keymap.display(c.keys.first)) { [weak self] in self?.run(c.id) })
        }
        for d in model.docs?.repos.flatMap({ r in r.files.filter { $0.kind == "doc" }.map { (r, $0) } }) ?? [] {
            items.append(PaletteItem(title: "Open \(d.1.path)", detail: d.0.fullName) { [weak self] in self?.show(.doc(d.0.repoNodeId, d.1.path)) })
        }
        palette.show(over: window, placeholder: "Type a command or a doc…", items: items)
    }

    @objc func showShortcuts(_ sender: Any?) {
        let items = Keymap.commands.filter { !$0.keys.isEmpty }.map { c in
            PaletteItem(title: c.label, detail: c.group, shortcut: c.keys.map(Keymap.display).joined(separator: "  ")) { [weak self] in self?.run(c.id) }
        }
        palette.show(over: window, placeholder: "Keyboard shortcuts", items: items)
    }

    @objc func newTask(_ sender: Any?) {
        guard actions.canWrite else { return flash("Your role cannot create tasks.") }
        guard let board = model.store?.linked, board.board.available, !board.repos.isEmpty else { return flash("Link a board and a repo first.") }
        NewTaskSheet.present(on: window, board: board) { [weak self] title, repo, optionId in
            guard let self else { return }
            Task {
                if let t = await self.actions.create(title: title, repo: repo, statusField: RoleFields(board).status, optionId: optionId) {
                    if self.content == .board { self.kanban.select(id: t.id) } else { self.show(.list); self.list.select(id: t.id) }
                    self.flash("Created \(t.shortId)")
                }
            }
        }
    }

    @objc func refresh(_ sender: Any?) {
        model.store?.poll()
        model.loadDocs()
    }

    @objc func showList(_ sender: Any?) { show(.list) }
    @objc func showBoard(_ sender: Any?) { show(.board) }

    @objc private func searchChanged() {
        query = search.stringValue
        render()
    }

    func saveDraftsNow() { editor?.writeDraft() }

    /// Closing the window keeps the app (and the doc's draft); reopening shows the same window.
    func windowWillClose(_ notification: Notification) { editor?.writeDraft() }

    /// Sign-out: release the key monitor and the open doc.
    func teardown() {
        editor?.close()
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        model.onChange = nil
    }
}
