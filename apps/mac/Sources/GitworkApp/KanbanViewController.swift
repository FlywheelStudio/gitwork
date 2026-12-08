import AppKit
import GitworkCore

/// The board view: one column per status option. Each column is its own NSTableView, so a column
/// with 500 cards still builds only the cards on screen. Drag a card to another column to set its
/// status.
@MainActor
final class KanbanViewController: NSViewController {
    static let pasteType = NSPasteboard.PasteboardType("so.flywheel.gitwork.task")
    private let stack = NSStackView()
    private var columns: [KanbanColumn] = []
    private var groups: [TaskGroup] = []
    var canWrite = false
    var onSelection: (([TaskView]) -> Void)?
    var onOpen: ((TaskView) -> Void)?
    /// A card dropped on a column: the task and the column's option (nil = clear).
    var onMove: ((TaskView, String?) -> Void)?

    override func loadView() {
        let scroll = NSScrollView()
        scroll.hasHorizontalScroller = true
        scroll.hasVerticalScroller = false
        scroll.drawsBackground = false
        stack.orientation = .horizontal
        stack.alignment = .top
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 10, left: 12, bottom: 10, right: 12)
        stack.distribution = .fill
        let doc = FlippedView()
        doc.addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        doc.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = doc
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: doc.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: doc.trailingAnchor),
            stack.topAnchor.constraint(equalTo: doc.topAnchor),
            stack.bottomAnchor.constraint(equalTo: doc.bottomAnchor),
            doc.heightAnchor.constraint(equalTo: scroll.contentView.heightAnchor),
        ])
        view = scroll
    }

    func update(_ board: LinkedBoard, query: String) {
        let next = BoardGrouping.groups(board, query: query)
        guard next != groups else { return }
        groups = next
        if columns.count != next.count || zip(columns, next).contains(where: { $0.optionId != $1.optionId }) {
            for c in columns { c.removeFromSuperview() }
            columns = next.map { g in
                let c = KanbanColumn(optionId: g.optionId)
                c.owner = self
                stack.addArrangedSubview(c)
                c.translatesAutoresizingMaskIntoConstraints = false
                c.widthAnchor.constraint(equalToConstant: 280).isActive = true
                c.heightAnchor.constraint(equalTo: stack.heightAnchor, constant: -20).isActive = true
                return c
            }
        }
        for (c, g) in zip(columns, next) { c.show(g) }
    }

    var selectedTasks: [TaskView] { columns.flatMap(\.selectedTasks) }
    var focusedTask: TaskView? { columns.first { $0.table.window?.firstResponder === $0.table }?.selectedTasks.last ?? selectedTasks.last }

    fileprivate func columnSelected(_ column: KanbanColumn) {
        // One selection across the board: picking a card clears the other columns.
        for c in columns where c !== column { c.table.deselectAll(nil) }
        onSelection?(selectedTasks)
    }

    func select(id: String) {
        for c in columns {
            if let i = c.tasks.firstIndex(where: { $0.id == id }) {
                c.table.selectRowIndexes([i], byExtendingSelection: false)
                c.table.scrollRowToVisible(i)
                view.window?.makeFirstResponder(c.table)
                return
            }
        }
    }

    /// J / K move within a column; nothing selected starts at the first card.
    func move(_ step: Int, extend: Bool) {
        guard let c = columns.first(where: { !$0.table.selectedRowIndexes.isEmpty }) ?? columns.first(where: { !$0.tasks.isEmpty }) else { return }
        let rows = c.tasks.count
        guard rows > 0 else { return }
        let cur = c.table.selectedRowIndexes.isEmpty ? (step > 0 ? -1 : rows) : (step > 0 ? c.table.selectedRowIndexes.last! : c.table.selectedRowIndexes.first!)
        let i = min(max(cur + step, 0), rows - 1)
        c.table.selectRowIndexes([i], byExtendingSelection: extend)
        c.table.scrollRowToVisible(i)
        view.window?.makeFirstResponder(c.table)
    }

    func task(id: String) -> TaskView? { groups.lazy.flatMap(\.tasks).first { $0.id == id } }
}

final class FlippedView: NSView { override var isFlipped: Bool { true } }

@MainActor
final class KanbanColumn: NSView, NSTableViewDataSource, NSTableViewDelegate {
    let optionId: String?
    weak var owner: KanbanViewController?
    let table = KeyTableView()
    private(set) var tasks: [TaskView] = []
    private let dot = Dot()
    private let title = NSTextField(labelWithString: "")
    private let count = NSTextField(labelWithString: "")
    private var color: String?

    init(optionId: String?) {
        self.optionId = optionId
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.backgroundColor = NSColor.quaternaryLabelColor.withAlphaComponent(0.06).cgColor
        title.font = Theme.groupFont
        count.font = Theme.mono
        count.textColor = .tertiaryLabelColor
        let header = NSStackView(views: [dot, title, count])
        header.spacing = 6
        header.edgeInsets = NSEdgeInsets(top: 8, left: 10, bottom: 4, right: 10)

        let column = NSTableColumn(identifier: .init("card"))
        table.addTableColumn(column)
        table.headerView = nil
        table.style = .plain
        table.rowHeight = Theme.cardHeight
        table.usesAutomaticRowHeights = false
        table.intercellSpacing = NSSize(width: 0, height: 6)
        table.backgroundColor = .clear
        table.selectionHighlightStyle = .none
        table.allowsMultipleSelection = true
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(doubleClicked)
        table.registerForDraggedTypes([KanbanViewController.pasteType])
        table.setDraggingSourceOperationMask(.move, forLocal: true)
        table.draggingDestinationFeedbackStyle = .gap
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.automaticallyAdjustsContentInsets = false
        scroll.contentInsets = NSEdgeInsets(top: 0, left: 8, bottom: 8, right: 8)

        let v = NSStackView(views: [header, scroll])
        v.orientation = .vertical
        v.alignment = .leading
        v.spacing = 0
        v.translatesAutoresizingMaskIntoConstraints = false
        addSubview(v)
        NSLayoutConstraint.activate([
            v.leadingAnchor.constraint(equalTo: leadingAnchor), v.trailingAnchor.constraint(equalTo: trailingAnchor),
            v.topAnchor.constraint(equalTo: topAnchor), v.bottomAnchor.constraint(equalTo: bottomAnchor),
            scroll.widthAnchor.constraint(equalTo: v.widthAnchor),
        ])
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func show(_ g: TaskGroup) {
        title.stringValue = g.name
        count.stringValue = "\(g.tasks.count)"
        dot.color = Theme.color(g.color)
        dot.hollow = g.optionId == nil
        color = g.color
        guard g.tasks != tasks else { return }
        let selected = Set(selectedTasks.map(\.id))
        tasks = g.tasks
        table.reloadData()
        table.selectRowIndexes(IndexSet(tasks.indices.filter { selected.contains(tasks[$0].id) }), byExtendingSelection: false)
    }

    var selectedTasks: [TaskView] { table.selectedRowIndexes.compactMap { $0 < tasks.count ? tasks[$0] : nil } }

    @objc private func doubleClicked() {
        let i = table.clickedRow
        if i >= 0, i < tasks.count { owner?.onOpen?(tasks[i]) }
    }

    func numberOfRows(in tableView: NSTableView) -> Int { tasks.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let card = tableView.makeView(withIdentifier: CardView.id, owner: nil) as? CardView ?? CardView()
        card.configure(tasks[row], color: color)
        return card
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { CardRowView() }

    func tableView(_ tableView: NSTableView, didAdd rowView: NSTableRowView, forRow row: Int) {
        (rowView.view(atColumn: 0) as? CardView)?.selected = tableView.isRowSelected(row)
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        for i in 0..<table.numberOfRows { (table.view(atColumn: 0, row: i, makeIfNecessary: false) as? CardView)?.selected = table.isRowSelected(i) }
        owner?.columnSelected(self)
    }

    // MARK: Drag and drop

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        guard owner?.canWrite == true else { return nil }
        let item = NSPasteboardItem()
        item.setString(tasks[row].id, forType: KanbanViewController.pasteType)
        return item
    }

    func tableView(_ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int, proposedDropOperation op: NSTableView.DropOperation) -> NSDragOperation {
        guard let id = info.draggingPasteboard.string(forType: KanbanViewController.pasteType), !tasks.contains(where: { $0.id == id }) else { return [] }
        tableView.setDropRow(tasks.count, dropOperation: .above)
        return .move
    }

    func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
        guard let id = info.draggingPasteboard.string(forType: KanbanViewController.pasteType), let task = owner?.task(id: id) else { return false }
        owner?.onMove?(task, optionId)
        return true
    }
}

final class CardRowView: NSTableRowView {
    override func drawSelection(in dirtyRect: NSRect) {}
}

final class CardView: NSTableCellView {
    static let id = NSUserInterfaceItemIdentifier("card")
    private let ref = NSTextField(labelWithString: "")
    private let title = NSTextField(labelWithString: "")
    var selected = false { didSet { if selected != oldValue { updateLayer() } } }

    init() {
        super.init(frame: .zero)
        identifier = Self.id
        wantsLayer = true
        layer?.cornerRadius = 6
        layer?.borderWidth = 1
        ref.font = Theme.mono
        ref.textColor = .secondaryLabelColor
        title.font = Theme.body
        title.maximumNumberOfLines = 2
        title.lineBreakMode = .byTruncatingTail
        title.cell?.wraps = true
        title.cell?.truncatesLastVisibleLine = true
        addSubview(ref)
        addSubview(title)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
        layer?.borderColor = (selected ? NSColor.controlAccentColor : NSColor.separatorColor).cgColor
        layer?.borderWidth = selected ? 2 : 1
    }

    func configure(_ t: TaskView, color: String?) {
        ref.stringValue = t.shortId + (t.isClosed ? " · closed" : "")
        title.stringValue = t.title
        title.textColor = t.isClosed ? .secondaryLabelColor : .labelColor
        setAccessibilityLabel("\(t.shortId) \(t.title)")
        selected = false
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let w = bounds.width
        ref.frame = NSRect(x: 10, y: bounds.height - 22, width: w - 20, height: 15)
        title.frame = NSRect(x: 10, y: 4, width: w - 20, height: bounds.height - 26)
    }
}
