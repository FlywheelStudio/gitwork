import Foundation
import Testing
@testable import GitworkCore

/// The shared fixture file, read in place: a copy would drift from the web's.
enum Fixtures {
    static let url = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent() // GitworkCoreTests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // apps/mac
        .deletingLastPathComponent() // apps
        .deletingLastPathComponent() // repo root
        .appendingPathComponent("packages/core/fixtures/docs/round-trip.json")

    static let cases: [FixtureCase] = {
        guard let data = try? Data(contentsOf: url), let file = try? JSONDecoder().decode(FixtureFile.self, from: data) else {
            return []
        }
        return file.cases
    }()

    /// The number of cases in the raw JSON, counted without the decoder, so a decode that drops
    /// cases cannot pass unnoticed.
    static let rawCount: Int = {
        guard let data = try? Data(contentsOf: url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let cases = obj["cases"] as? [Any] else { return -1 }
        return cases.count
    }()
}

@Suite struct RoundTripFixtureLoading {
    @Test func loadsEveryCase() {
        #expect(Fixtures.rawCount > 0, "no fixtures at \(Fixtures.url.path)")
        #expect(Fixtures.cases.count == Fixtures.rawCount)
    }
}

/// Lines with their own line break, so a changed ending counts as a changed line.
private func linesOf(_ s: String) -> [String] {
    let ns = s as NSString
    var out: [String] = []
    var pos = 0
    while pos < ns.length {
        let nl = ns.range(of: "\n", options: .literal, range: NSRange(location: pos, length: ns.length - pos)).location
        let end = nl == NSNotFound ? ns.length : nl + 1
        out.append(ns.substring(with: NSRange(location: pos, length: end - pos)))
        pos = end
    }
    return out
}

@Suite struct RoundTripStringLevel {
    @Test(arguments: Fixtures.cases)
    func noEditKeepsBytes(_ c: FixtureCase) throws {
        let bytes = c.bytes
        // Through base64, as GitHub sends files.
        let decoded = try #require(DocText.decodeBase64(bytes.base64EncodedString()))
        let text = DocText.text(fromBytes: decoded)
        if c.editable == false {
            #expect(text == nil, "\(c.name) must open read-only")
            return
        }
        let t = try #require(text, "\(c.name) did not decode")
        #expect(t == c.input)
        #expect(DocText.bytes(of: t) == bytes, "\(c.name) changed bytes on load and save")
    }

    @Test(arguments: Fixtures.cases.filter { $0.editable != false })
    func separator(_ c: FixtureCase) {
        #expect(DocText.lineSeparator(of: c.input!).rawValue == c.separator, "\(c.name)")
    }

    @Test(arguments: Fixtures.cases.filter { $0.editable != false })
    func opsLeaveUntouchedLinesIdentical(_ c: FixtureCase) throws {
        let input = c.input!
        let out = try RoundTrip.run(input, ops: c.ops ?? [])
        #expect(DocText.bytes(of: out) == DocText.bytes(of: c.expected!), "\(c.name): got \(out.debugDescription)")
        let before = linesOf(input), after = linesOf(out)
        var head = 0
        while head < before.count, head < after.count, before[head].utf8.elementsEqual(after[head].utf8) { head += 1 }
        var tail = 0
        while tail < before.count - head, tail < after.count - head, before[before.count - 1 - tail].utf8.elementsEqual(after[after.count - 1 - tail].utf8) { tail += 1 }
        #expect(before.count - head - tail <= max(1, (c.ops ?? []).count * 2), "\(c.name): too many lines changed")
    }
}

extension FixtureCase: CustomTestStringConvertible {
    public var testDescription: String { name }
}
