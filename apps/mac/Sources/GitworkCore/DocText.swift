import Foundation

/// Byte-exact doc text (decision 011), ported from packages/core/src/docs/text.ts.
///
/// Offsets are UTF-16 code units, as in JavaScript and NSString, never Swift `Character`s: Swift
/// treats "\r\n" as one character, which would hide CRLF breaks from every count below.
public enum DocText {
    /// Docs larger than this open read-only.
    public static let maxEditableBytes = 1_000_000

    /// The text of a UTF-8 file, or nil when the bytes are not valid UTF-8 (open it read-only).
    /// A leading BOM stays in the string, so it is written back.
    public static func text(fromBytes bytes: Data) -> String? {
        // `String(decoding:)` repairs invalid bytes; a repair changes the bytes, so compare.
        let text = String(decoding: bytes, as: UTF8.self)
        return text.utf8.elementsEqual(bytes) ? text : nil
    }

    public static func bytes(of text: String) -> Data { Data(text.utf8) }

    /// GitHub wraps base64 at 60 columns; whitespace is not part of the data.
    public static func decodeBase64(_ b64: String) -> Data? {
        Data(base64Encoded: b64, options: .ignoreUnknownCharacters)
    }

    public enum LineSeparator: String, Sendable {
        case lf = "\n"
        case crlf = "\r\n"
    }

    /// "\r\n" only when every line break is CRLF. Otherwise "\n": a CR before a LF (mixed files) or
    /// alone stays part of the line's text.
    public static func lineSeparator(of text: String) -> LineSeparator {
        var lf = 0, cr = 0, crlf = 0
        var previous: UInt16 = 0
        for unit in text.utf16 {
            if unit == 0x0A {
                lf += 1
                if previous == 0x0D { crlf += 1 }
            } else if unit == 0x0D {
                cr += 1
            }
            previous = unit
        }
        if lf == 0 { return .lf }
        return crlf == lf && cr == crlf ? .crlf : .lf
    }
}

/// One text change in UTF-16 offsets, the same shape as `TextChange` in text.ts.
public struct TextChange: Equatable, Sendable {
    public var from: Int
    public var to: Int
    public var insert: String

    public init(from: Int, to: Int, insert: String) {
        self.from = from
        self.to = to
        self.insert = insert
    }

    public var range: NSRange { NSRange(location: from, length: to - from) }

    public func applied(to text: String) -> String {
        (text as NSString).replacingCharacters(in: range, with: insert)
    }
}
