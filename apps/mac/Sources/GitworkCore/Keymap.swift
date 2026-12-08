import Foundation

/// The shared keymap (decision 028). The data comes from packages/core/src/keymap.ts through
/// Generated/KeymapData.swift; this file ports the matcher.
public struct KeyCommand: Decodable, Sendable, Equatable {
    public var id: String
    public var label: String
    public var keys: [String]
    public var scope: String
    public var group: String
    public var inInputs: Bool
}

public struct KeyInput: Sendable {
    public var key: String
    public var command: Bool
    public var control: Bool
    public var shift: Bool
    public var option: Bool

    public init(key: String, command: Bool = false, control: Bool = false, shift: Bool = false, option: Bool = false) {
        self.key = key
        self.command = command
        self.control = control
        self.shift = shift
        self.option = option
    }
}

public enum MatchResult: Equatable, Sendable {
    case command(String)
    case pending
    case none
}

public enum Keymap {
    private struct Payload: Decodable {
        var commands: [KeyCommand]
        var reserved: [String: String]
    }

    private static let payload: Payload = {
        // The JSON is generated and checked in CI; a decode failure is a build bug.
        // swiftlint:disable:next force_try
        try! JSONDecoder().decode(Payload.self, from: Data(keymapJSON.utf8))
    }()

    public static var commands: [KeyCommand] { payload.commands }
    public static var reserved: [String: String] { payload.reserved }

    public static func command(_ id: String) -> KeyCommand? { commands.first { $0.id == id } }

    /// A normalized chord, "mod+shift+d". On the Mac, "mod" is Command.
    public static func chord(of e: KeyInput) -> String {
        let mod = e.command
        let unshifted: String? = mod && e.shift ? ["<": ",", ">": "."][e.key] : nil
        let key = normalizeKey(unshifted ?? e.key)
        // "?" already implies Shift; keep Shift only where it changes meaning.
        let shiftImplied = key.count == 1 && !key.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) } && !mod
        var parts: [String] = []
        if mod { parts.append("mod") }
        if e.option { parts.append("alt") }
        if e.shift && !shiftImplied { parts.append("shift") }
        parts.append(key)
        return parts.joined(separator: "+")
    }

    private static func normalizeKey(_ key: String) -> String {
        if key == " " { return "space" }
        if key == "Esc" { return "escape" }
        return key.lowercased()
    }

    /// Canonical form of a binding string, so "Shift+D" and "shift+d" compare equal.
    public static func normalize(_ binding: String) -> String {
        binding.split(separator: " ").map { chord -> String in
            var parts = chord.lowercased().split(separator: "+", omittingEmptySubsequences: false).map(String.init)
            let key = parts.removeLast()
            let mods = ["mod", "alt", "shift"].filter { parts.contains($0) }
            return (mods + [key]).joined(separator: "+")
        }.joined(separator: " ")
    }

    /// Display form: "⌘K", "G then S".
    public static func display(_ binding: String?) -> String {
        guard let binding, !binding.isEmpty else { return "" }
        let names = ["mod": "⌘", "shift": "⇧", "alt": "⌥", "escape": "Esc", "enter": "↵", "space": "Space", "arrowdown": "↓", "arrowup": "↑"]
        return normalize(binding).split(separator: " ").map { chord in
            chord.split(separator: "+").map { names[String($0)] ?? $0.uppercased() }.joined()
        }.joined(separator: " then ")
    }
}

/// A stateful matcher, the port of `createMatcher`. Sequences time out after `sequence` seconds.
public struct KeyMatcher: Sendable {
    private var prefix: (chord: String, at: TimeInterval)?
    private let table: [String: [(id: String, scope: String)]]
    private let sequenceStarts: Set<String>
    private let sequence: TimeInterval

    public init(sequence: TimeInterval = 1.0) {
        var table: [String: [(id: String, scope: String)]] = [:]
        var starts = Set<String>()
        for c in Keymap.commands {
            for k in c.keys {
                let b = Keymap.normalize(k)
                table[b, default: []].append((c.id, c.scope))
                if b.contains(" ") { starts.insert(String(b.split(separator: " ")[0])) }
            }
        }
        self.table = table
        self.sequenceStarts = starts
        self.sequence = sequence
    }

    private func find(_ binding: String, _ active: [String]) -> String? {
        let hits = table[binding] ?? []
        // The most specific active scope wins: task over list over global.
        for scope in ["task", "list", "global"] where active.contains(scope) {
            if let hit = hits.first(where: { $0.scope == scope }) { return hit.id }
        }
        return nil
    }

    public mutating func press(_ e: KeyInput, active: [String], now: TimeInterval) -> MatchResult {
        let chord = Keymap.chord(of: e)
        if let p = prefix, now - p.at <= sequence {
            prefix = nil
            if let id = find("\(p.chord) \(chord)", active) { return .command(id) }
        }
        prefix = nil
        if sequenceStarts.contains(chord) {
            prefix = (chord, now)
            return .pending
        }
        return find(chord, active).map(MatchResult.command) ?? .none
    }
}
