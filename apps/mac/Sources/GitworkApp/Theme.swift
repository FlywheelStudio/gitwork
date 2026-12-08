import AppKit

@MainActor
enum Theme {
    static let rowHeight: CGFloat = 30
    static let groupRowHeight: CGFloat = 28
    static let cardHeight: CGFloat = 58
    static let body = NSFont.systemFont(ofSize: 13)
    static let small = NSFont.systemFont(ofSize: 11)
    static let mono = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
    static let groupFont = NSFont.systemFont(ofSize: 12, weight: .semibold)

    /// GitHub's single-select option colors.
    static func color(_ name: String?) -> NSColor {
        switch name?.uppercased() {
        case "BLUE": return .systemBlue
        case "GREEN": return .systemGreen
        case "YELLOW": return .systemYellow
        case "ORANGE": return .systemOrange
        case "RED": return .systemRed
        case "PINK": return .systemPink
        case "PURPLE": return .systemPurple
        default: return .systemGray
        }
    }
}

/// A small filled circle: the status color in rows, cards and headers. Draws itself; no layers.
final class Dot: NSView {
    var color: NSColor = .systemGray { didSet { needsDisplay = true } }
    var hollow = false { didSet { needsDisplay = true } }

    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: 10, height: 10) }

    override func draw(_ dirtyRect: NSRect) {
        let r = bounds.insetBy(dx: 1, dy: 1)
        let path = NSBezierPath(ovalIn: r)
        if hollow {
            color.setStroke()
            path.lineWidth = 1.5
            path.stroke()
        } else {
            color.setFill()
            path.fill()
        }
    }
}
