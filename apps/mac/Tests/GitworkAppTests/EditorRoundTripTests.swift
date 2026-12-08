import AppKit
import Foundation
import Testing
@testable import GitworkApp
@testable import GitworkCore

/// The editor half of the round-trip exit check (spec Phase 6): every shared fixture goes through
/// the app's own TextKit 2 text view, with each op applied as an editor edit, then read back from
/// the text storage. The markdown styler runs on every edit, as in the app.
@MainActor
@Suite struct EditorRoundTripTests {
    nonisolated static let url = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("packages/core/fixtures/docs/round-trip.json")

    nonisolated static let cases: [FixtureCase] = {
        guard let data = try? Data(contentsOf: url), let file = try? JSONDecoder().decode(FixtureFile.self, from: data) else { return [] }
        return file.cases
    }()

    /// A view like the editor's: TextKit 2, styled, loaded with the file's text.
    func editor(_ text: String) -> (DocTextView, MarkdownStyler) {
        let tv = DocTextView.make()
        #expect(tv.textLayoutManager != nil, "the editor must run on TextKit 2")
        let styler = MarkdownStyler()
        tv.separator = DocText.lineSeparator(of: text)
        tv.textStorage!.replaceCharacters(in: NSRange(location: 0, length: tv.textStorage!.length), with: text)
        styler.styleAll(tv.textStorage!)
        tv.isEditable = true
        return (tv, styler)
    }

    @Test func loadsEveryCase() {
        #expect(Self.cases.count > 0, "no fixtures at \(Self.url.path)")
    }

    @Test(arguments: cases)
    func roundTripsThroughTheTextView(_ c: FixtureCase) throws {
        let text = DocText.text(fromBytes: c.bytes)
        if c.editable == false {
            #expect(text == nil, "\(c.name) must open read-only")
            return
        }
        let (tv, styler) = editor(try #require(text))
        // Load and save with no edit: the same bytes.
        #expect(DocText.bytes(of: tv.string) == c.bytes, "\(c.name): load changed bytes")
        #expect(tv.separator.rawValue == c.separator)

        for op in c.ops ?? [] {
            let change = try RoundTrip.change(for: op, in: tv.string)
            #expect(op.expectsRefusal == (change == nil), "\(c.name): \(op)")
            guard let change else { continue }
            // As the user types or the frontmatter panel edits: through the text view.
            let before = (tv.string as NSString).length
            tv.insertText(change.insert, replacementRange: change.range)
            let after = (tv.string as NSString).length
            styler.styleEdit(tv.textStorage!, edited: NSRange(location: change.from, length: (change.insert as NSString).length), delta: after - before)
        }
        #expect(DocText.bytes(of: tv.string) == DocText.bytes(of: c.expected!), "\(c.name): got \(tv.string.debugDescription)")
    }

    @Test func returnInsertsTheFilesSeparator() {
        let (crlf, _) = editor("a\r\nb\r\n")
        crlf.setSelectedRange(NSRange(location: 1, length: 0))
        crlf.insertNewline(nil)
        #expect(crlf.string == "a\r\n\r\nb\r\n")

        let (lf, _) = editor("a\nb\n")
        lf.setSelectedRange(NSRange(location: 1, length: 0))
        lf.insertNewline(nil)
        #expect(lf.string == "a\n\nb\n")
    }

    @Test func pastedBreaksTakeTheFilesSeparator() {
        #expect(DocTextView.normalizeBreaks("x\ny\r\nz\rw", to: .crlf) == "x\r\ny\r\nz\r\nw")
        #expect(DocTextView.normalizeBreaks("x\r\ny\rz", to: .lf) == "x\ny\nz")
    }

    @Test func noAutomaticSubstitutionChangesWhatIsTyped() {
        let (tv, _) = editor("")
        tv.insertText("\"quote\" -- (c) teh ", replacementRange: NSRange(location: 0, length: 0))
        #expect(tv.string == "\"quote\" -- (c) teh ")
        #expect(!tv.isAutomaticQuoteSubstitutionEnabled && !tv.isAutomaticDashSubstitutionEnabled && !tv.isAutomaticTextReplacementEnabled)
    }

    @Test func stylingNeverChangesCharacters() {
        let md = "---\ntitle: x\n---\n# H\n\n**b** *i* `c` [l](u)\n```\ncode\n```\n> q\n- item\n"
        let (tv, styler) = editor(md)
        styler.styleAll(tv.textStorage!)
        #expect(tv.string == md)
        // A fence typed mid-document restyles the rest, still without touching characters.
        tv.insertText("```\n", replacementRange: NSRange(location: (md as NSString).length, length: 0))
        styler.styleEdit(tv.textStorage!, edited: NSRange(location: (md as NSString).length, length: 4), delta: 4)
        #expect(tv.string == md + "```\n")
    }
}

extension FixtureCase: CustomTestStringConvertible {
    public var testDescription: String { name }
}
