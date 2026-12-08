import Foundation

/// The shared round-trip fixtures (packages/core/fixtures/docs/README.md), ported from
/// packages/core/src/docs/fixtures.ts. Both Swift runners (string level and TextKit 2) use this.
public struct FixtureFile: Decodable, Sendable {
    public var cases: [FixtureCase]
}

public struct FixtureCase: Decodable, Sendable {
    public var name: String
    public var input: String?
    public var inputBase64: String?
    public var editable: Bool?
    public var separator: String?
    public var ops: [FixtureOp]?
    public var expected: String?

    /// The file's bytes, exactly as GitHub would send them.
    public var bytes: Data {
        if let inputBase64 { return Data(base64Encoded: inputBase64) ?? Data() }
        return Data((input ?? "").utf8)
    }
}

public enum FixtureOp: Decodable, Sendable {
    case find(find: String, replace: String)
    case frontmatter(action: String, key: String, value: String?, expectNull: Bool)

    private enum Keys: String, CodingKey { case find, replace, frontmatter, key, value, expectNull }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        if let find = try c.decodeIfPresent(String.self, forKey: .find) {
            self = .find(find: find, replace: try c.decode(String.self, forKey: .replace))
        } else {
            self = .frontmatter(
                action: try c.decode(String.self, forKey: .frontmatter),
                key: try c.decode(String.self, forKey: .key),
                value: try c.decodeIfPresent(String.self, forKey: .value),
                expectNull: try c.decodeIfPresent(Bool.self, forKey: .expectNull) ?? false)
        }
    }

    public var expectsRefusal: Bool {
        if case .frontmatter(_, _, _, let expectNull) = self { return expectNull }
        return false
    }
}

public enum FixtureError: Error, CustomStringConvertible {
    case notFound(String)
    case refusal(String)

    public var description: String {
        switch self {
        case .notFound(let s): return "fixture: \"\(s)\" not found"
        case .refusal(let s): return s
        }
    }
}

public enum RoundTrip {
    /// The change one op makes to `text`, or nil when the op must be refused.
    public static func change(for op: FixtureOp, in text: String) throws -> TextChange? {
        switch op {
        case let .find(find, replace):
            let ns = text as NSString
            let r = ns.range(of: find, options: .literal)
            guard r.location != NSNotFound else { throw FixtureError.notFound(find) }
            return TextChange(from: r.location, to: r.location + r.length, insert: replace)
        case let .frontmatter(action, key, value, _):
            switch action {
            case "set": return FrontmatterEditor.setValue(text, key: key, value: value ?? "")
            case "add": return FrontmatterEditor.addKey(text, key: key, value: value ?? "", lineBreak: DocText.lineSeparator(of: text).rawValue)
            default: return FrontmatterEditor.removeKey(text, key: key)
            }
        }
    }

    /// Runs every op on a plain string.
    public static func run(_ text: String, ops: [FixtureOp]) throws -> String {
        var out = text
        for op in ops {
            let change = try change(for: op, in: out)
            if op.expectsRefusal != (change == nil) {
                throw FixtureError.refusal("fixture op \(op): \(op.expectsRefusal ? "should be refused" : "was refused")")
            }
            if let change {
                out = change.applied(to: out)
            }
        }
        return out
    }
}
