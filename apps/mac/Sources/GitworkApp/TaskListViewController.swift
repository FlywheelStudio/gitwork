import AppKit
import GitworkCore

/// The list view: tasks grouped by status. One NSTableView with fixed row heights and reused,
/// frame-laid-out cells: a 2,000-task board builds views only for the rows on screen.
@MainActor
final class TaskListViewController: NSViewController, NSTableViewDataSource, NSTableViewDelegate {
    enum Row: Equatable {
        case group(TaskGroup)
        case task(TaskView, color: String?)
    }

    let table = KeyTableView()
    private(set) var rows: [Row] = []
    var onSelection: (([TaskView]) -> Void)?
    var onOpen: ((TaskView) -> Void)?

    override func loadView() {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        let column = NSTableColumn(identifier: .init("task"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.headerView = nil
        table.style = .plain
        table.rowHeight = Theme.rowHeight
        table.usesAutomaticRowHeights = false
        table.intercellSpacing = NSSize(width: 0, height: 0)
        table.allowsMultipleSelection = true
        table.floatsGroupRows = true
        table.backgroundColor = .clear
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(doubleClicked)
        table.setAccessibilityLabel("Tasks")
        scroll.documentView = table
        view = scroll
    }

    /// Rebuilds rows only when something visible changed.
    func update(_ board: LinkedBoard, query: String) {
        let field = BoardGrouping.kanbanField(board)
        var next: [Row] = []
        for g in BoardGrouping.groups(board, query: query) where !g.tasks.isEmpty {
            next.append(.group(g))
            for t in g.tasks { next.append(.task(t, color: field == nil ? nil : g.color)) }
        }
        guard next != rows else { return }
        let selected = Set(selectedTasks.map(\.id))
        rows = next
        table.reloadData()
        let restore = IndexSet(rows.indices.filter { if case .task(let t, _) = rows[$0] { return selected.contains(t.id) }; return false })
        table.selectRowIndexes(restore, byExtendingSelection: false)
    }

    var selectedTasks: [TaskView] {
        table.selectedRowIndexes.compactMap { i in
            if case .task(let t, _) = rows[i] { return t }
            return nil
        }
    }

    /// The task under the keyboard focus: the last selected row.
    var focusedTask: TaskView? {
        let i = table.selectedRow
        guard i >= 0, i < rows.count, case .task(let t, _) = rows[i] else { return selectedTasks.last }
        return t
    }

    func select(id: String) {
        guard let i = rows.firstIndex(where: { if case .task(let t, _) = $0 { return t.id == id }; return false }) else { return }
        table.selectRowIndexes([i], byExtendingSelection: false)
        table.scrollRowToVisible(i)
    }

    // MARK: Keyboard commands (KeyRouter)

    func move(_ step: Int, extend: Bool) {
        guard !rows.isEmpty else { return }
        var i = table.selectedRowIndexes.isEmpty ? (step > 0 ? -1 : rows.count) : (step > 0 ? table.selectedRowIndexes.last! : table.selectedRowIndexes.first!)
        repeat { i += step } while i >= 0 && i < rows.count && !isTask(i)
        guard i >= 0, i < rows.count else { return }
        table.selectRowIndexes([i], byExtendingSelection: extend)
        table.scrollRowToVisible(i)
    }

    private func isTask(_ i: Int) -> Bool { if case .task = rows[i] { return true }; return false }

    func toggleFocused() {
        let i = table.selectedRow
        guard i >= 0 else { return }
        if table.isRowSelected(i) && table.selectedRowIndexes.count > 1 { table.deselectRow(i) } else { table.selectRowIndexes([i], byExtendingSelection: true) }
    }

    func selectAll() {
        table.selectRowIndexes(IndexSet(rows.indices.filter(isTask)), byExtendingSelection: false)
    }

    @objc private func doubleClicked() {
        let i = table.clickedRow
        guard i >= 0, case .task(let t, _) = rows[i] else { return }
        onOpen?(t)
    }

    // MARK: Table

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, isGroupRow row: Int) -> Bool { !isTask(row) }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat { isTask(row) ? Theme.rowHeight : Theme.groupRowHeight }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { isTask(row) }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        switch rows[row] {
        case .group(let g):
            let cell = tableView.makeView(withIdentifier: GroupCell.id, owner: nil) as? GroupCell ?? GroupCell()
            cell.configure(g)
            return cell
        case let .task(t, color):
            let cell = tableView.makeView(withIdentifier: TaskCell.id, owner: nil) as? TaskCell ?? TaskCell()
            cell.configure(t, color: color)
            return cell
        }
    }

    func tableViewSelectionDidChange(_ notification: Notification) { onSelection?(selectedTasks) }
}

/// A table view that leaves letter keys to the KeyRouter instead of type-select.
final class KeyTableView: NSTableView {
    override func keyDown(with event: NSEvent) {
        if event.specialKey == .upArrow || event.specialKey == .downArrow { super.keyDown(with: event) } else { nextResponder?.keyDown(with: event) }
    }
}

final class GroupCell: NSTableCellView {
    static let id = NSUserInterfaceItemIdentifier("group")
    private let dot = Dot()
    private let name = NSTextField(labelWithString: "")
    private let count = NSTextField(labelWithString: "")

    init() {
        super.init(frame: .zero)
        identifier = Self.id
        name.font = Theme.groupFont
        count.font = Theme.mono
        count.textColor = .tertiaryLabelColor
        for v in [dot, name, count] { addSubview(v) }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func configure(_ g: TaskGroup) {
        dot.color = Theme.color(g.color)
        dot.hollow = g.optionId == nil
        name.stringValue = g.name
        count.stringValue = "\(g.tasks.count)"
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let h = bounds.height
        dot.frame = NSRect(x: 14, y: (h - 10) / 2, width: 10, height: 10)
        name.sizeToFit()
        name.frame.origin = NSPoint(x: 32, y: (h - name.frame.height) / 2)
        count.sizeToFit()
        count.frame.origin = NSPoint(x: name.frame.maxX + 6, y: (h - count.frame.height) / 2)
    }
}

final class TaskCell: NSTableCellView {
    static let id = NSUserInterfaceItemIdentifier("task")
    private let dot = Dot()
    private let ref = NSTextField(labelWithString: "")
    private let title = NSTextField(labelWithString: "")
    private let meta = NSTextField(labelWithString: "")

    init() {
        super.init(frame: .zero)
        identifier = Self.id
        ref.font = Theme.mono
        ref.textColor = .secondaryLabelColor
        title.font = Theme.body
        title.lineBreakMode = .byTruncatingTail
        title.cell?.truncatesLastVisibleLine = true
        meta.font = Theme.small
        meta.textColor = .secondaryLabelColor
        meta.alignment = .right
        for v in [dot, ref, title, meta] { addSubview(v) }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func configure(_ t: TaskView, color: String?) {
        dot.color = Theme.color(color)
        dot.hollow = t.isClosed
        ref.stringValue = t.shortId
        title.stringValue = t.title
        title.textColor = t.isClosed ? .secondaryLabelColor : .labelColor
        var bits: [String] = t.labels.prefix(2).map(\.name)
        if let a = t.assignees.first { bits.append("@\(a.login)") }
        meta.stringValue = bits.joined(separator: "  ")
        setAccessibilityLabel("\(t.shortId) \(t.title)")
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let h = bounds.height, w = bounds.width
        dot.frame = NSRect(x: 14, y: (h - 10) / 2, width: 10, height: 10)
        // Each label centered on its own height, so the small mono id shares the title's middle.
        let centered = { (f: NSTextField, x: CGFloat, width: CGFloat) in
            let lh = f.cell?.cellSize.height ?? 17
            f.frame = NSRect(x: x, y: ((h - lh) / 2).rounded(), width: width, height: lh)
        }
        centered(ref, 32, 78)
        meta.sizeToFit()
        let metaW = min(meta.frame.width, 180)
        centered(meta, w - metaW - 14, metaW)
        centered(title, 112, max(0, w - metaW - 14 - 124))
    }
}
