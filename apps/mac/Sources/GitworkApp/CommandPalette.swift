import AppKit
import GitworkCore

struct PaletteItem {
    var title: String
    var detail: String = ""
    var shortcut: String = ""
    var color: NSColor?
    var run: @MainActor () -> Void
}

/// The command menu (⌘K), task search (/), and option pickers (S, P): one text field over one
/// filtered table, in a sheet-like panel over the main window.
@MainActor
final class CommandPalette: NSObject, NSTextFieldDelegate, NSTableViewDataSource, NSTableViewDelegate {
    private let panel: NSPanel
    private let field = NSTextField()
    private let table = NSTableView()
    private var all: [PaletteItem] = []
    private var shown: [PaletteItem] = []
    private var filter: ((PaletteItem, String) -> Bool)?
    /// Items computed per query (task search), instead of filtering a fixed list.
    private var source: ((String) -> [PaletteItem])?

    override init() {
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 560, height: 360), styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: true)
        super.init()
        panel.titlebarAppearsTransparent = true
        panel.titleVisibility = .hidden
        panel.isMovableByWindowBackground = false
        panel.hidesOnDeactivate = true
        panel.becomesKeyOnlyIfNeeded = false

        field.font = .systemFont(ofSize: 17)
        field.isBordered = false
        field.focusRingType = .none
        field.drawsBackground = false
        field.delegate = self
        field.setAccessibilityLabel("Command")

        let col = NSTableColumn(identifier: .init("c"))
        table.addTableColumn(col)
        table.headerView = nil
        table.rowHeight = 30
        table.style = .plain
        table.intercellSpacing = NSSize(width: 0, height: 0)
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(choose)
        table.backgroundColor = .clear
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true

        let sep = NSBox()
        sep.boxType = .separator
        let stack = NSStackView(views: [field, sep, scroll])
        stack.orientation = .vertical
        stack.spacing = 6
        stack.edgeInsets = NSEdgeInsets(top: 34, left: 14, bottom: 10, right: 14)
        for v in [field, sep, scroll] { v.translatesAutoresizingMaskIntoConstraints = false; v.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -28).isActive = true }
        panel.contentView = stack
    }

    var isOpen: Bool { panel.isVisible }

    func show(over window: NSWindow?, placeholder: String, items: [PaletteItem] = [], source: ((String) -> [PaletteItem])? = nil) {
        all = items
        self.source = source
        field.placeholderString = placeholder
        field.stringValue = ""
        refilter()
        if let window {
            let f = window.frame
            panel.setFrameOrigin(NSPoint(x: f.midX - panel.frame.width / 2, y: f.maxY - panel.frame.height - 90))
            if panel.parent == nil { window.addChildWindow(panel, ordered: .above) }
        }
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(field)
    }

    func close() {
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil)
    }

    private func refilter() {
        let q = field.stringValue.trimmingCharacters(in: .whitespaces)
        if let source {
            shown = source(q)
        } else if q.isEmpty {
            shown = all
        } else {
            let words = q.lowercased().split(separator: " ")
            shown = all.filter { item in
                let hay = (item.title + " " + item.detail).lowercased()
                return words.allSatisfy { hay.contains($0) }
            }
        }
        table.reloadData()
        if !shown.isEmpty { table.selectRowIndexes([0], byExtendingSelection: false) }
    }

    func controlTextDidChange(_ obj: Notification) { refilter() }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.moveDown(_:)): step(1); return true
        case #selector(NSResponder.moveUp(_:)): step(-1); return true
        case #selector(NSResponder.insertNewline(_:)): choose(); return true
        case #selector(NSResponder.cancelOperation(_:)): close(); return true
        default: return false
        }
    }

    private func step(_ d: Int) {
        guard !shown.isEmpty else { return }
        let i = min(max(table.selectedRow + d, 0), shown.count - 1)
        table.selectRowIndexes([i], byExtendingSelection: false)
        table.scrollRowToVisible(i)
    }

    @objc private func choose() {
        let i = table.selectedRow
        guard i >= 0, i < shown.count else { return }
        let item = shown[i]
        close()
        item.run()
    }

    func numberOfRows(in tableView: NSTableView) -> Int { shown.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let cell = tableView.makeView(withIdentifier: PaletteCell.id, owner: nil) as? PaletteCell ?? PaletteCell()
        cell.configure(shown[row])
        return cell
    }
}

final class PaletteCell: NSTableCellView {
    static let id = NSUserInterfaceItemIdentifier("palette")
    private let title = NSTextField(labelWithString: "")
    private let detail = NSTextField(labelWithString: "")
    private let shortcut = NSTextField(labelWithString: "")
    private let dot = Dot()

    init() {
        super.init(frame: .zero)
        identifier = Self.id
        title.font = Theme.body
        title.lineBreakMode = .byTruncatingTail
        detail.font = Theme.small
        detail.textColor = .secondaryLabelColor
        shortcut.font = Theme.mono
        shortcut.textColor = .secondaryLabelColor
        shortcut.alignment = .right
        for v in [dot, title, detail, shortcut] { addSubview(v) }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func configure(_ item: PaletteItem) {
        title.stringValue = item.title
        detail.stringValue = item.detail
        shortcut.stringValue = item.shortcut
        dot.isHidden = item.color == nil
        dot.color = item.color ?? .clear
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let h = bounds.height, w = bounds.width
        let x: CGFloat = dot.isHidden ? 8 : 26
        dot.frame = NSRect(x: 8, y: (h - 10) / 2, width: 10, height: 10)
        shortcut.sizeToFit()
        shortcut.frame = NSRect(x: w - shortcut.frame.width - 8, y: (h - 16) / 2, width: shortcut.frame.width, height: 16)
        detail.sizeToFit()
        let detailW = min(detail.frame.width, 160)
        detail.frame = NSRect(x: shortcut.frame.minX - detailW - 10, y: (h - 15) / 2, width: detailW, height: 15)
        title.frame = NSRect(x: x, y: (h - 17) / 2, width: max(0, detail.frame.minX - x - 8), height: 17)
    }
}
