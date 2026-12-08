import AppKit

/// Live-preview styling over the markdown source (decision 037): headings, emphasis, code, links
/// and quotes get attributes; the characters never change, so the file round-trips byte for byte.
///
/// Cost: an edit restyles only the paragraphs it touched. A full pass runs on load and when an edit
/// adds or removes a code fence (which can restyle everything below it).
@MainActor
final class MarkdownStyler {
    let baseFont: NSFont
    private let mono: NSFont
    private let baseAttrs: [NSAttributedString.Key: Any]
    private let paragraph: NSParagraphStyle
    /// UTF-16 offsets of fence lines ("```" or "~~~" at a line start), in order.
    private var fences: [Int] = []
    private var frontmatterEnd = 0

    init(size: CGFloat = 14) {
        baseFont = .systemFont(ofSize: size)
        mono = .monospacedSystemFont(ofSize: size - 1, weight: .regular)
        let p = NSMutableParagraphStyle()
        p.lineSpacing = 3
        p.paragraphSpacing = 2
        paragraph = p
        baseAttrs = [.font: baseFont, .foregroundColor: NSColor.labelColor, .paragraphStyle: p]
    }

    var typingAttributes: [NSAttributedString.Key: Any] { baseAttrs }

    private static func re(_ p: String, _ o: NSRegularExpression.Options = []) -> NSRegularExpression {
        // swiftlint:disable:next force_try
        try! NSRegularExpression(pattern: p, options: o)
    }

    private static let fenceLine = re(#"^[ ]{0,3}(```|~~~)"#, .anchorsMatchLines)
    private static let heading = re(#"^(#{1,6})[ \t]+.*$"#)
    private static let quote = re(#"^[ ]{0,3}>.*$"#)
    private static let listMarker = re(#"^[ \t]*([-*+]|\d+[.)])[ \t]"#)
    private static let bold = re(#"(\*\*|__)(?=\S)(.+?)(?<=\S)\1"#)
    private static let italic = re(#"(?<![*_\w])([*_])(?=\S)([^*_\n]+?)(?<=\S)\1(?![*_\w])"#)
    private static let code = re(#"(`+)([^`\n]+?)\1"#)
    private static let link = re(#"\[([^\]\n]+)\]\(([^)\n]+)\)"#)

    /// Styles the whole text. Call after loading.
    func styleAll(_ storage: NSTextStorage) {
        let ns = storage.string as NSString
        fences = Self.fenceLine.matches(in: storage.string, range: NSRange(location: 0, length: ns.length)).map(\.range.location)
        frontmatterEnd = Self.frontmatterLength(ns)
        storage.beginEditing()
        style(storage, ns, range: NSRange(location: 0, length: ns.length))
        storage.endEditing()
    }

    /// Restyles after an edit. Returns quickly when the edit stays inside a paragraph.
    func styleEdit(_ storage: NSTextStorage, edited: NSRange, delta: Int) {
        let ns = storage.string as NSString
        let paragraphs = ns.paragraphRange(for: NSRange(location: min(edited.location, ns.length), length: min(edited.length, ns.length - min(edited.location, ns.length))))
        let touched = ns.substring(with: paragraphs)
        // The edit replaced old [location, location + oldLength) with `edited`.
        let oldEnd = edited.location + edited.length - delta
        var shifted: [Int] = []
        var removedFence = false
        for f in fences {
            if f < edited.location { shifted.append(f) } else if f >= oldEnd { shifted.append(f + delta) } else { removedFence = true }
        }
        // A fence typed, deleted, or edited: every code block below may change.
        let hasFence = touched.contains("```") || touched.contains("~~~")
        let fmBefore = frontmatterEnd
        frontmatterEnd = Self.frontmatterLength(ns)
        // The block appeared, vanished, or its end moved other than by this edit's own length.
        let expectedEnd = edited.location < fmBefore ? fmBefore + delta : fmBefore
        let frontmatterMoved = (fmBefore == 0) != (frontmatterEnd == 0) || (frontmatterEnd != 0 && frontmatterEnd != expectedEnd)
        if hasFence || removedFence || frontmatterMoved {
            styleAll(storage)
            return
        }
        fences = shifted
        style(storage, ns, range: paragraphs)
    }

    private static func frontmatterLength(_ ns: NSString) -> Int {
        let start = ns.hasPrefix("\u{FEFF}") ? 1 : 0
        guard ns.length >= start + 4, ns.substring(with: NSRange(location: start, length: 3)) == "---" else { return 0 }
        var pos = start
        var first = true
        while pos < ns.length {
            let line = ns.lineRange(for: NSRange(location: pos, length: 0))
            let content = ns.substring(with: line).trimmingCharacters(in: .newlines)
            if first {
                if content != "---" { return 0 }
                first = false
            } else if content == "---" || content == "..." {
                return NSMaxRange(line)
            }
            pos = NSMaxRange(line)
        }
        return 0
    }

    private func inCodeBlock(_ location: Int) -> Bool {
        // Inside when an odd number of fences start before this line.
        var n = 0
        for f in fences { if f < location { n += 1 } else { break } }
        return n % 2 == 1
    }

    private func style(_ storage: NSTextStorage, _ ns: NSString, range: NSRange) {
        storage.setAttributes(baseAttrs, range: range)
        var pos = range.location
        let end = NSMaxRange(range)
        while pos < end {
            let line = ns.lineRange(for: NSRange(location: pos, length: 0))
            styleLine(storage, ns, line)
            pos = NSMaxRange(line)
            if line.length == 0 { break }
        }
    }

    private func dim(_ s: NSTextStorage, _ r: NSRange) {
        if r.length > 0 { s.addAttribute(.foregroundColor, value: NSColor.tertiaryLabelColor, range: r) }
    }

    private func styleLine(_ s: NSTextStorage, _ ns: NSString, _ line: NSRange) {
        let text = ns.substring(with: line)
        let whole = NSRange(location: 0, length: (text as NSString).length)
        if line.location < frontmatterEnd {
            s.addAttributes([.font: mono, .foregroundColor: NSColor.secondaryLabelColor], range: line)
            return
        }
        let isFence = Self.fenceLine.firstMatch(in: text, range: whole) != nil
        if isFence || inCodeBlock(line.location) {
            s.addAttribute(.font, value: mono, range: line)
            if isFence { dim(s, line) } else { s.addAttribute(.foregroundColor, value: NSColor.systemBrown, range: line) }
            return
        }
        if let m = Self.heading.firstMatch(in: text, range: whole) {
            let level = m.range(at: 1).length
            let size: CGFloat = [0, 24, 20, 17, 15, 14, 14][level]
            s.addAttribute(.font, value: NSFont.systemFont(ofSize: size, weight: level <= 2 ? .bold : .semibold), range: line)
            dim(s, NSRange(location: line.location, length: m.range(at: 1).length))
            return
        }
        if Self.quote.firstMatch(in: text, range: whole) != nil {
            s.addAttribute(.foregroundColor, value: NSColor.secondaryLabelColor, range: line)
        }
        if let m = Self.listMarker.firstMatch(in: text, range: whole) {
            s.addAttribute(.foregroundColor, value: NSColor.controlAccentColor, range: NSRange(location: line.location + m.range(at: 1).location, length: m.range(at: 1).length))
        }
        let shift = { (r: NSRange) in NSRange(location: r.location + line.location, length: r.length) }
        for m in Self.code.matches(in: text, range: whole) {
            s.addAttributes([.font: mono, .backgroundColor: NSColor.quaternaryLabelColor.withAlphaComponent(0.12)], range: shift(m.range))
            dim(s, shift(m.range(at: 1)))
            dim(s, NSRange(location: line.location + NSMaxRange(m.range) - m.range(at: 1).length, length: m.range(at: 1).length))
        }
        for m in Self.bold.matches(in: text, range: whole) {
            s.addAttribute(.font, value: NSFont.systemFont(ofSize: baseFont.pointSize, weight: .bold), range: shift(m.range))
            dim(s, shift(m.range(at: 1)))
            dim(s, NSRange(location: line.location + NSMaxRange(m.range) - 2, length: 2))
        }
        for m in Self.italic.matches(in: text, range: whole) {
            let italic = NSFontManager.shared.convert(baseFont, toHaveTrait: .italicFontMask)
            s.addAttribute(.font, value: italic, range: shift(m.range))
            dim(s, shift(m.range(at: 1)))
            dim(s, NSRange(location: line.location + NSMaxRange(m.range) - 1, length: 1))
        }
        for m in Self.link.matches(in: text, range: whole) {
            s.addAttribute(.foregroundColor, value: NSColor.linkColor, range: shift(m.range(at: 1)))
            dim(s, NSRange(location: line.location + m.range.location, length: 1))
            dim(s, NSRange(location: line.location + NSMaxRange(m.range(at: 1)), length: m.range(at: 2).length + 3))
        }
    }
}
