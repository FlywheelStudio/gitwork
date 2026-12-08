import AppKit
import GitworkCore

/// The doc editor's text view: TextKit 2, plain text, and nothing that rewrites what the user did
/// not type. Lines nobody edited stay byte-identical (decision 011).
@MainActor
final class DocTextView: NSTextView {
    /// The file's line separator: Return inserts it, and pasted line breaks are converted to it,
    /// so a CRLF file stays CRLF.
    var separator: DocText.LineSeparator = .lf

    static func make() -> DocTextView {
        let tv = DocTextView(usingTextLayoutManager: true)
        tv.configure()
        return tv
    }

    private func configure() {
        isRichText = false
        importsGraphics = false
        allowsUndo = true
        usesFindBar = true
        isIncrementalSearchingEnabled = true
        // Every automatic substitution changes bytes the user did not type.
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticTextReplacementEnabled = false
        isAutomaticSpellingCorrectionEnabled = false
        isAutomaticLinkDetectionEnabled = false
        isAutomaticDataDetectionEnabled = false
        isAutomaticTextCompletionEnabled = false
        smartInsertDeleteEnabled = false
        isContinuousSpellCheckingEnabled = false
        isGrammarCheckingEnabled = false
        textContainerInset = NSSize(width: 28, height: 20)
        isVerticallyResizable = true
        isHorizontallyResizable = false
        autoresizingMask = [.width]
        textContainer?.widthTracksTextView = true
        drawsBackground = true
        backgroundColor = .textBackgroundColor
        setAccessibilityLabel("Doc text")
    }

    override func insertNewline(_ sender: Any?) {
        insertText(separator.rawValue, replacementRange: selectedRange())
    }

    override func insertNewlineIgnoringFieldEditor(_ sender: Any?) { insertNewline(sender) }
    override func insertLineBreak(_ sender: Any?) { insertNewline(sender) }
    override func insertParagraphSeparator(_ sender: Any?) { insertNewline(sender) }

    /// "\r\n", lone "\r" and "\n" become the file's separator.
    static func normalizeBreaks(_ s: String, to sep: DocText.LineSeparator) -> String {
        let lf = s.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        return sep == .lf ? lf : lf.replacingOccurrences(of: "\n", with: "\r\n")
    }

    override func paste(_ sender: Any?) { pasteAsPlainText(sender) }

    override func pasteAsPlainText(_ sender: Any?) {
        guard let s = NSPasteboard.general.string(forType: .string) else { return }
        insertText(Self.normalizeBreaks(s, to: separator), replacementRange: selectedRange())
    }

    override var readablePasteboardTypes: [NSPasteboard.PasteboardType] { [.string] }

    /// Drops and services insert through here too.
    override func readSelection(from pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        guard let s = pboard.string(forType: .string) else { return false }
        insertText(Self.normalizeBreaks(s, to: separator), replacementRange: selectedRange())
        return true
    }
}
