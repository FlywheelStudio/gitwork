import Testing
@testable import GitworkCore

/// The Swift port of packages/core/src/keymap.test.ts (the Mac half of decision 028).
@Suite struct KeymapTests {
    let all = ["global", "list", "task"]

    @Test func loadsTheExportedCommands() {
        #expect(Keymap.commands.count > 20)
        #expect(Keymap.command("menu.open")?.keys == ["mod+k"])
        #expect(Keymap.reserved["g i"] == "Go to inbox")
    }

    @Test func noTwoCommandsShareKeysInAScope() {
        var seen: [String: String] = [:]
        for c in Keymap.commands {
            for k in c.keys {
                let slot = "\(c.scope):\(Keymap.normalize(k))"
                #expect(seen[slot] == nil, "\(c.id) and \(seen[slot] ?? "") both use \(k)")
                seen[slot] = c.id
            }
        }
    }

    @Test func chordNormalizesCommandAndShift() {
        #expect(Keymap.chord(of: KeyInput(key: "k", command: true)) == "mod+k")
        #expect(Keymap.chord(of: KeyInput(key: "k", control: true)) == "k") // Ctrl is not mod on a Mac
        #expect(Keymap.chord(of: KeyInput(key: "D", shift: true)) == "shift+d")
        #expect(Keymap.chord(of: KeyInput(key: "?", shift: true)) == "?")
        #expect(Keymap.chord(of: KeyInput(key: ">", command: true, shift: true)) == "mod+shift+.")
        #expect(Keymap.chord(of: KeyInput(key: "<", command: true, shift: true)) == "mod+shift+,")
        #expect(Keymap.chord(of: KeyInput(key: " ")) == "space")
        #expect(Keymap.chord(of: KeyInput(key: "ArrowDown", shift: true)) == "shift+arrowdown")
    }

    @Test func matchesSingleChords() {
        var m = KeyMatcher()
        #expect(m.press(KeyInput(key: "k", command: true), active: all, now: 0) == .command("menu.open"))
        #expect(m.press(KeyInput(key: "c"), active: all, now: 0) == .command("task.create"))
        #expect(m.press(KeyInput(key: "q"), active: all, now: 0) == .none)
    }

    @Test func matchesASequenceInTime() {
        var m = KeyMatcher(sequence: 1)
        #expect(m.press(KeyInput(key: "g"), active: all, now: 0) == .pending)
        #expect(m.press(KeyInput(key: "s"), active: all, now: 0.5) == .command("go.settings"))
    }

    @Test func dropsAStaleSequence() {
        var m = KeyMatcher(sequence: 1)
        #expect(m.press(KeyInput(key: "g"), active: all, now: 0) == .pending)
        #expect(m.press(KeyInput(key: "s"), active: all, now: 1.5) == .command("task.status"))
    }

    @Test func onlyMatchesActiveScopes() {
        var m = KeyMatcher()
        #expect(m.press(KeyInput(key: "s"), active: ["global"], now: 0) == .none)
        #expect(m.press(KeyInput(key: "j"), active: ["global"], now: 0) == .none)
        #expect(m.press(KeyInput(key: "j"), active: ["global", "list"], now: 0) == .command("list.down"))
    }

    @Test func displaysMacSymbols() {
        #expect(Keymap.display("mod+k") == "⌘K")
        #expect(Keymap.display("g s") == "G then S")
        #expect(Keymap.display("shift+d") == "⇧D")
        #expect(Keymap.display(nil) == "")
    }
}
