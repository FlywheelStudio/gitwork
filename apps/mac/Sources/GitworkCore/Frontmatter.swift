import Foundation

/// The frontmatter panel (decision 011), ported from packages/core/src/docs/frontmatter.ts. It
/// never parses and re-dumps YAML: each edit replaces the value text on one line, so every other
/// byte stays. All offsets are UTF-16 (NSString), the same numbers the web port computes.
public struct FrontmatterEntry: Equatable, Sendable {
    public var key: String
    /// The value as shown: quotes removed for simple strings, the raw text otherwise.
    public var value: String
    /// False for lists, maps, multi-line, and commented values: edit those in the source.
    public var editable: Bool
    public var valueFrom: Int
    public var valueTo: Int
    /// The whole line, including its line break.
    public var lineFrom: Int
    public var lineTo: Int
    public var quote: Character?
}

public struct Frontmatter: Equatable, Sendable {
    public var entries: [FrontmatterEntry]
    /// Offset of the closing "---" line's start: new keys go here.
    public var insertAt: Int
    public var lineBreak: String
}

public enum FrontmatterEditor {
    // JavaScript's \w is ASCII; ICU's is Unicode. Spell the ASCII class out.
    private static let key = regex(#"^([A-Za-z_][A-Za-z0-9_-]*(?: [A-Za-z0-9_-]+)*):(?:[ \t]+(.*?))?[ \t]*$"#)
    private static let badDoubleEscape = regex(#"\\[^"\\]"#)
    private static let bareDoubleQuote = regex(#"(^|[^\\])""#)
    private static let bareSingleQuote = regex(#"(^|[^'])'(?!')"#)
    private static let complexStart = regex(#"^[\[{|>&*!%@`]"#)
    private static let spaceHash = regex(#"\s#"#)
    private static let nonSpace = regex(#"\S"#)
    private static let indentedOrList = regex(#"^[ \t-]"#)
    private static let reserved = regex(
        #"^(?:true|false|yes|no|on|off|null|~|[-+]?(?:\d[\d_]*(?:\.\d*)?|\.\d+)(?:e[-+]?\d+)?|0x[0-9a-f]+|\.inf|\.nan)$"#,
        caseInsensitive: true)
    private static let plainBadStart = regex(#"^[-?:,\[\]{}#&*!|>'"%@`]"#)
    private static let plainBadInner = regex(#": |\s#|:$"#)
    private static let newKey = regex(#"^[A-Za-z_][A-Za-z0-9_-]*$"#)

    private static func regex(_ pattern: String, caseInsensitive: Bool = false) -> NSRegularExpression {
        // swiftlint:disable:next force_try
        try! NSRegularExpression(pattern: pattern, options: caseInsensitive ? [.caseInsensitive] : [])
    }

    private static func test(_ re: NSRegularExpression, _ s: String) -> Bool {
        re.firstMatch(in: s, range: NSRange(location: 0, length: (s as NSString).length)) != nil
    }

    private struct Line {
        var start: Int
        var end: Int
        var content: String
        var br: String
    }

    private static func lines(_ text: NSString, from: Int, to: Int) -> [Line] {
        var out: [Line] = []
        var pos = from
        while pos < to {
            let nl = text.range(of: "\n", options: .literal, range: NSRange(location: pos, length: to - pos)).location
            let end = nl == NSNotFound ? to : nl + 1
            var content = text.substring(with: NSRange(location: pos, length: end - pos)) as NSString
            var br = ""
            if content.hasSuffix("\r\n") {
                content = content.substring(to: content.length - 2) as NSString
                br = "\r\n"
            } else if content.hasSuffix("\n") {
                content = content.substring(to: content.length - 1) as NSString
                br = "\n"
            }
            out.append(Line(start: pos, end: end, content: content as String, br: br))
            pos = end
        }
        return out
    }

    private static func unquote(_ raw: String) -> (value: String, quote: Character?, simple: Bool) {
        let ns = raw as NSString
        if ns.length >= 2, raw.hasPrefix("\""), raw.hasSuffix("\"") {
            let inner = ns.substring(with: NSRange(location: 1, length: ns.length - 2))
            if test(badDoubleEscape, inner) || test(bareDoubleQuote, inner.replacingOccurrences(of: "\\\\", with: "")) {
                return (raw, nil, false)
            }
            var value = ""
            var escaped = false
            for ch in inner {
                if escaped {
                    value.append(ch)
                    escaped = false
                } else if ch == "\\" {
                    escaped = true
                } else {
                    value.append(ch)
                }
            }
            if escaped { value.append("\\") }
            return (value, "\"", true)
        }
        if ns.length >= 2, raw.hasPrefix("'"), raw.hasSuffix("'") {
            let inner = ns.substring(with: NSRange(location: 1, length: ns.length - 2))
            if test(bareSingleQuote, inner) { return (raw, nil, false) }
            return (inner.replacingOccurrences(of: "''", with: "'"), "'", true)
        }
        let simple = !raw.isEmpty && !test(complexStart, raw) && !test(spaceHash, raw)
        return (raw, nil, simple)
    }

    /// The frontmatter block at the top of a doc (after an optional BOM), or nil when there is none.
    public static func parse(_ text: String) -> Frontmatter? {
        let ns = text as NSString
        let start = text.hasPrefix("\u{FEFF}") ? 1 : 0
        let all = lines(ns, from: start, to: ns.length)
        guard all.count >= 2, all[0].content == "---" else { return nil }
        guard let close = all.indices.first(where: { $0 > 0 && (all[$0].content == "---" || all[$0].content == "...") }) else {
            return nil
        }
        var entries: [FrontmatterEntry] = []
        for i in 1..<close {
            let line = all[i]
            let content = line.content as NSString
            guard let m = key.firstMatch(in: line.content, range: NSRange(location: 0, length: content.length)) else {
                // An indented or list line belongs to the key above it: that value is not simple.
                if !entries.isEmpty, test(indentedOrList, line.content) {
                    entries[entries.count - 1].editable = false
                    entries[entries.count - 1].lineTo = line.end
                }
                continue
            }
            let keyText = content.substring(with: m.range(at: 1))
            let rawRange = m.range(at: 2)
            let raw = rawRange.location == NSNotFound ? "" : content.substring(with: rawRange)
            let rawLength = (raw as NSString).length
            // The key cannot contain ":", so the first one ends it.
            let afterColon = line.start + content.range(of: ":").location + 1
            var valueFrom = afterColon
            if !raw.isEmpty {
                let rest = ns.substring(with: NSRange(location: afterColon, length: line.start + content.length - afterColon))
                let hit = nonSpace.firstMatch(in: rest, range: NSRange(location: 0, length: (rest as NSString).length))
                valueFrom = afterColon + (hit?.range.location ?? -1)
            }
            let parsed = unquote(raw)
            entries.append(FrontmatterEntry(
                key: keyText,
                value: parsed.value,
                editable: raw.isEmpty ? true : parsed.simple,
                valueFrom: valueFrom,
                valueTo: valueFrom + rawLength,
                lineFrom: line.start,
                lineTo: line.end,
                quote: parsed.quote))
        }
        return Frontmatter(entries: entries, insertAt: all[close].start, lineBreak: all[0].br.isEmpty ? "\n" : all[0].br)
    }

    /// YAML text for a string value. Keeps the old quote style; quotes when plain text would change.
    public static func format(_ value: String, quote: Character? = nil) -> String {
        if quote == "'" { return "'\(value.replacingOccurrences(of: "'", with: "''"))'" }
        let plainOK = !value.isEmpty
            && value.trimmingCharacters(in: .whitespacesAndNewlines) == value
            && !value.unicodeScalars.contains(where: { $0 == "\r" || $0 == "\n" })
            && !test(plainBadStart, value)
            && !test(plainBadInner, value)
            && !test(reserved, value)
        if quote == nil && plainOK { return value }
        var escaped = ""
        for scalar in value.unicodeScalars {
            switch scalar {
            case "\\": escaped += "\\\\"
            case "\"": escaped += "\\\""
            case "\r": escaped += "\\r"
            case "\n": escaped += "\\n"
            default: escaped.unicodeScalars.append(scalar)
            }
        }
        return "\"\(escaped)\""
    }

    /// The change that sets one editable key, or nil when the key is missing or not editable.
    public static func setValue(_ text: String, key: String, value: String) -> TextChange? {
        guard let entry = parse(text)?.entries.first(where: { $0.key == key }), entry.editable else { return nil }
        let formatted = format(value, quote: entry.quote)
        if entry.valueFrom == entry.valueTo { return TextChange(from: entry.valueFrom, to: entry.valueTo, insert: " \(formatted)") }
        return TextChange(from: entry.valueFrom, to: entry.valueTo, insert: formatted)
    }

    /// The change that adds a key at the end of the block, or creates the block at the top.
    public static func addKey(_ text: String, key: String, value: String, lineBreak: String = "\n") -> TextChange? {
        guard test(newKey, key) else { return nil }
        let fm = parse(text)
        if fm?.entries.contains(where: { $0.key == key }) == true { return nil }
        if let fm {
            return TextChange(from: fm.insertAt, to: fm.insertAt, insert: "\(key): \(format(value))\(fm.lineBreak)")
        }
        let at = text.hasPrefix("\u{FEFF}") ? 1 : 0
        return TextChange(from: at, to: at, insert: "---\(lineBreak)\(key): \(format(value))\(lineBreak)---\(lineBreak)")
    }

    /// The change that removes one key and its value lines.
    public static func removeKey(_ text: String, key: String) -> TextChange? {
        guard let entry = parse(text)?.entries.first(where: { $0.key == key }) else { return nil }
        return TextChange(from: entry.lineFrom, to: entry.lineTo, insert: "")
    }
}
