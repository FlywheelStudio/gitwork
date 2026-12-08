import AppKit
import GitworkCore

/// The side panel for the focused task (Space): title, status, priority, state, description.
/// The description loads on open (GET /tasks/:id); everything else comes from the store.
@MainActor
final class TaskPanelViewController: NSViewController, NSTextFieldDelegate {
    private let actions: TaskActions
    private let model: AppModel
    private let titleField = NSTextField(wrappingLabelWithString: "")
    private let ref = NSTextField(labelWithString: "")
    private let statusPopup = NSPopUpButton()
    private let priorityPopup = NSPopUpButton()
    private let priorityRow = NSStackView()
    private let stateButton = NSButton(title: "Close Task", target: nil, action: nil)
    private let githubButton = NSButton(title: "Open on GitHub", target: nil, action: nil)
    private let bodyView = NSTextView()
    private let multi = NSTextField(labelWithString: "")
    private let content = NSStackView()
    private var tasks: [TaskView] = []
    private var loadedBodyFor: String?

    init(model: AppModel, actions: TaskActions) {
        self.model = model
        self.actions = actions
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private func caption(_ s: String) -> NSTextField {
        let l = NSTextField(labelWithString: s)
        l.font = .systemFont(ofSize: 10, weight: .semibold)
        l.textColor = .tertiaryLabelColor
        return l
    }

    override func loadView() {
        ref.font = Theme.mono
        ref.textColor = .secondaryLabelColor
        titleField.font = .systemFont(ofSize: 16, weight: .semibold)
        titleField.isEditable = true
        titleField.isSelectable = true
        titleField.delegate = self
        titleField.setAccessibilityLabel("Title")
        statusPopup.target = self
        statusPopup.action = #selector(statusChanged)
        statusPopup.setAccessibilityLabel("Status")
        priorityPopup.target = self
        priorityPopup.action = #selector(priorityChanged)
        priorityPopup.setAccessibilityLabel("Priority")
        stateButton.target = self
        stateButton.action = #selector(toggleState)
        stateButton.bezelStyle = .push
        githubButton.target = self
        githubButton.action = #selector(openGitHub)
        githubButton.bezelStyle = .push
        multi.font = .systemFont(ofSize: 14, weight: .medium)

        bodyView.isEditable = false
        bodyView.isSelectable = true
        bodyView.drawsBackground = false
        bodyView.font = Theme.body
        bodyView.textContainerInset = NSSize(width: 0, height: 4)
        bodyView.isVerticallyResizable = true
        bodyView.autoresizingMask = [.width]
        bodyView.textContainer?.widthTracksTextView = true
        let bodyScroll = NSScrollView()
        bodyScroll.documentView = bodyView
        bodyScroll.hasVerticalScroller = true
        bodyScroll.drawsBackground = false

        let statusRow = NSStackView(views: [caption("STATUS"), statusPopup])
        statusRow.orientation = .vertical
        statusRow.alignment = .leading
        statusRow.spacing = 3
        priorityRow.orientation = .vertical
        priorityRow.alignment = .leading
        priorityRow.spacing = 3
        priorityRow.addArrangedSubview(caption("PRIORITY"))
        priorityRow.addArrangedSubview(priorityPopup)
        let buttons = NSStackView(views: [stateButton, githubButton])

        for v: NSView in [multi, ref, titleField, statusRow, priorityRow, buttons, caption("DESCRIPTION"), bodyScroll] {
            content.addArrangedSubview(v)
        }
        content.orientation = .vertical
        content.alignment = .leading
        content.spacing = 10
        content.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        content.translatesAutoresizingMaskIntoConstraints = false
        let root = NSView()
        root.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            content.topAnchor.constraint(equalTo: root.topAnchor),
            content.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            titleField.widthAnchor.constraint(equalTo: content.widthAnchor, constant: -32),
            bodyScroll.widthAnchor.constraint(equalTo: content.widthAnchor, constant: -32),
            statusPopup.widthAnchor.constraint(greaterThanOrEqualToConstant: 180),
        ])
        bodyScroll.setContentHuggingPriority(.defaultLow, for: .vertical)
        view = root
        root.setAccessibilityLabel("Task panel")
        show([])
    }

    func show(_ tasks: [TaskView]) {
        let previousId = self.tasks.count == 1 ? self.tasks[0].id : nil
        self.tasks = tasks
        guard isViewLoaded else { return }
        let board = model.store?.linked
        let roles = board.map(RoleFields.init)
        let single = tasks.count == 1 ? tasks[0] : nil
        let canWrite = actions.canWrite

        multi.isHidden = tasks.count == 1
        multi.stringValue = tasks.isEmpty ? "No task selected" : "\(tasks.count) tasks selected"
        for v in [ref, titleField, githubButton] { v.isHidden = single == nil }
        stateButton.isHidden = single == nil || single?.kind != "issue"
        content.arrangedSubviews.last?.isHidden = single == nil
        content.arrangedSubviews[content.arrangedSubviews.count - 2].isHidden = single == nil

        fill(statusPopup, field: roles?.status, tasks: tasks)
        statusPopup.superview?.isHidden = tasks.isEmpty || roles?.status == nil
        fill(priorityPopup, field: roles?.priority, tasks: tasks)
        priorityRow.isHidden = tasks.isEmpty || roles?.priority == nil
        statusPopup.isEnabled = canWrite
        priorityPopup.isEnabled = canWrite
        stateButton.isEnabled = canWrite
        titleField.isEditable = canWrite && single?.kind == "issue"

        guard let t = single else { return }
        ref.stringValue = BoardGrouping.reference(t) + (t.isClosed ? " · closed" : "")
        if view.window?.firstResponder !== titleField.currentEditor() { titleField.stringValue = t.title }
        stateButton.title = t.isClosed ? "Reopen Task" : "Close Task"
        githubButton.isEnabled = t.url != nil
        if previousId != t.id || loadedBodyFor != t.id { loadBody(t) }
    }

    private func fill(_ popup: NSPopUpButton, field: FieldView?, tasks: [TaskView]) {
        popup.removeAllItems()
        guard let field else { return }
        popup.addItem(withTitle: "None")
        popup.lastItem?.representedObject = nil
        for o in field.options ?? [] {
            popup.addItem(withTitle: o.name)
            popup.lastItem?.representedObject = o.id
            let img = NSImage(size: NSSize(width: 10, height: 10), flipped: false) { r in
                Theme.color(o.color).setFill()
                NSBezierPath(ovalIn: r.insetBy(dx: 1, dy: 1)).fill()
                return true
            }
            popup.lastItem?.image = img
        }
        let ids = Set(tasks.map { BoardGrouping.optionId(of: $0, field: field) ?? "" })
        if ids.count == 1, let id = ids.first {
            let i = popup.itemArray.firstIndex { ($0.representedObject as? String ?? "") == id } ?? 0
            popup.selectItem(at: i)
        } else {
            popup.addItem(withTitle: "Mixed")
            popup.selectItem(at: popup.numberOfItems - 1)
        }
    }

    private func loadBody(_ t: TaskView) {
        loadedBodyFor = t.id
        bodyView.string = ""
        guard let ws = model.workspace else { return }
        let client = model.client
        Task {
            let body: String
            do {
                body = try await client.task(workspace: ws.id, id: t.id).body ?? ""
            } catch {
                body = error.isOffline ? "Offline. The description loads when you reconnect." : error.message
                loadedBodyFor = nil
            }
            guard tasks.count == 1, tasks[0].id == t.id else { return }
            bodyView.string = body.isEmpty ? "No description." : body
            bodyView.textColor = body.isEmpty ? .secondaryLabelColor : .labelColor
        }
    }

    @objc private func statusChanged() {
        guard let f = model.store?.linked.map(RoleFields.init)?.status, statusPopup.selectedItem?.title != "Mixed" else { return }
        actions.setOption(tasks, field: f, optionId: statusPopup.selectedItem?.representedObject as? String)
    }

    @objc private func priorityChanged() {
        guard let f = model.store?.linked.map(RoleFields.init)?.priority, priorityPopup.selectedItem?.title != "Mixed" else { return }
        actions.setOption(tasks, field: f, optionId: priorityPopup.selectedItem?.representedObject as? String)
    }

    @objc private func toggleState() {
        if tasks.count == 1 { actions.toggleState(tasks[0]) }
    }

    @objc private func openGitHub() {
        if let s = tasks.first?.url, let url = URL(string: s) { NSWorkspace.shared.open(url) }
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        guard tasks.count == 1 else { return }
        actions.setTitle(tasks[0], titleField.stringValue)
    }
}
