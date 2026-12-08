import Testing
@testable import GitworkCore

/// The Swift port of packages/core/src/docs/frontmatter.test.ts.
@Suite struct FrontmatterTests {
    @Test func readsSimpleKeysAndMarksComplexOnesReadOnly() throws {
        let fm = try #require(FrontmatterEditor.parse("---\ntitle: Hello\nquoted: \"a \\\"b\\\"\"\nlist: [1, 2]\nnested:\n  a: 1\nnote: x # comment\nempty:\n---\nBody"))
        let got = fm.entries.map { "\($0.key)|\($0.value)|\($0.editable)" }
        #expect(got == ["title|Hello|true", "quoted|a \"b\"|true", "list|[1, 2]|false", "nested||false", "note|x # comment|false", "empty||true"])
    }

    @Test func needsOpeningAndClosingLines() {
        #expect(FrontmatterEditor.parse("\n---\na: 1\n---\n") == nil)
        #expect(FrontmatterEditor.parse("---\na: 1\n") == nil)
        #expect(FrontmatterEditor.parse("---\na: 1\n...\n")?.entries.count == 1)
    }

    @Test func refusesEscapesItCannotRoundTrip() {
        #expect(FrontmatterEditor.parse("---\na: \"x\\ny\"\n---\n")?.entries.first?.editable == false)
    }

    @Test(arguments: [
        ("plain", "plain"),
        ("two words", "two words"),
        ("a: b", "\"a: b\""),
        ("#tag", "\"#tag\""),
        ("- item", "\"- item\""),
        ("null", "\"null\""),
        ("12", "\"12\""),
        (" padded", "\" padded\""),
        ("", "\"\""),
        ("say \"hi\"", "say \"hi\""),
        ("\"start", "\"\\\"start\""),
        ("line\nbreak", "\"line\\nbreak\""),
    ])
    func formatsValues(_ value: String, _ out: String) {
        #expect(FrontmatterEditor.format(value) == out)
    }

    @Test func offsetsAreUTF16LikeTheWeb() throws {
        // An emoji is two UTF-16 units; the value offsets must count it that way.
        let text = "---\nt: 😀x\n---\n"
        let e = try #require(FrontmatterEditor.parse(text)?.entries.first)
        #expect(e.valueFrom == 7)
        #expect(e.valueTo == 10)
        let change = try #require(FrontmatterEditor.setValue(text, key: "t", value: "y"))
        #expect(change.applied(to: text) == "---\nt: y\n---\n")
    }
}
