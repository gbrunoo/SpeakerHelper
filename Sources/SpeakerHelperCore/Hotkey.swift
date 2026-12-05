import Foundation

/// "ctrl+alt+shift+q" <-> Carbon key code + modifier mask.
/// Keys are physical positions of a US keyboard (on AZERTY, "2" is the "é 2" key).
public struct Hotkey: Equatable, Hashable {
    // Carbon modifier bits (cmdKey, shiftKey, optionKey, controlKey)
    public static let cmd: UInt32 = 0x0100, shift: UInt32 = 0x0200, option: UInt32 = 0x0800, control: UInt32 = 0x1000

    public let keyCode: UInt32
    public let modifiers: UInt32

    static let modNames: [String: UInt32] = [
        "ctrl": control, "control": control, "alt": option, "opt": option, "option": option,
        "shift": shift, "cmd": cmd, "command": cmd, "meta": cmd, "super": cmd,
    ]

    /// macOS virtual key codes (kVK_ANSI_* and friends).
    public static let keyCodes: [String: UInt32] = {
        var m: [String: UInt32] = [:]
        for (i, ch) in "asdfhgzxcv".enumerated() { m[String(ch)] = UInt32(i) }
        let rest: [(String, UInt32)] = [
            ("b", 11), ("q", 12), ("w", 13), ("e", 14), ("r", 15), ("y", 16), ("t", 17),
            ("1", 18), ("2", 19), ("3", 20), ("4", 21), ("6", 22), ("5", 23), ("=", 24), ("9", 25), ("7", 26),
            ("-", 27), ("8", 28), ("0", 29), ("]", 30), ("o", 31), ("u", 32), ("[", 33), ("i", 34), ("p", 35),
            ("l", 37), ("j", 38), ("'", 39), ("k", 40), (";", 41), ("\\", 42), (",", 43), ("/", 44), ("n", 45),
            ("m", 46), (".", 47), ("`", 50),
            ("return", 36), ("enter", 36), ("tab", 48), ("space", 49), ("delete", 51), ("backspace", 51),
            ("escape", 53), ("esc", 53), ("forwarddelete", 117), ("home", 115), ("end", 119),
            ("pageup", 116), ("pagedown", 121), ("left", 123), ("right", 124), ("down", 125), ("up", 126),
            ("f1", 122), ("f2", 120), ("f3", 99), ("f4", 118), ("f5", 96), ("f6", 97), ("f7", 98), ("f8", 100),
            ("f9", 101), ("f10", 109), ("f11", 103), ("f12", 111), ("f13", 105), ("f14", 107), ("f15", 113),
            ("f16", 106), ("f17", 64), ("f18", 79), ("f19", 80), ("f20", 90),
        ]
        for (k, v) in rest { m[k] = v }
        return m
    }()

    public static let keyNames: [UInt32: String] = {
        var m: [UInt32: String] = [:]
        for (k, v) in keyCodes { m[v] = k }
        m[36] = "return"; m[53] = "escape"; m[51] = "delete" // two names for these keys: pick one
        return m
    }()

    public init(keyCode: UInt32, modifiers: UInt32) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    public init(parsing spec: String) throws {
        let parts = spec.split(separator: "+", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        guard !spec.isEmpty, !parts.contains("") else { throw HotkeyError("bad hotkey \"\(spec)\"") }
        var mods: UInt32 = 0
        var code: UInt32? = nil
        for p in parts {
            if let m = Hotkey.modNames[p] { mods |= m; continue }
            guard let c = Hotkey.keyCodes[p] else { throw HotkeyError("unknown key \"\(p)\" in \"\(spec)\"") }
            if code != nil { throw HotkeyError("two main keys in \"\(spec)\"") }
            code = c
        }
        guard let code else { throw HotkeyError("no main key in \"\(spec)\"") }
        self.init(keyCode: code, modifiers: mods)
    }

    /// "ctrl+alt+shift+q" form, for config.toml.
    public var spec: String {
        var p: [String] = []
        if modifiers & Hotkey.control != 0 { p.append("ctrl") }
        if modifiers & Hotkey.option != 0 { p.append("alt") }
        if modifiers & Hotkey.shift != 0 { p.append("shift") }
        if modifiers & Hotkey.cmd != 0 { p.append("cmd") }
        p.append(Hotkey.keyNames[keyCode] ?? "?")
        return p.joined(separator: "+")
    }

    /// "⌃⌥⇧Q" (Mac menu style).
    public var symbols: String {
        var s = ""
        if modifiers & Hotkey.control != 0 { s += "⌃" }
        if modifiers & Hotkey.option != 0 { s += "⌥" }
        if modifiers & Hotkey.shift != 0 { s += "⇧" }
        if modifiers & Hotkey.cmd != 0 { s += "⌘" }
        let name = Hotkey.keyNames[keyCode] ?? "?"
        let pretty: [String: String] = ["return": "↩", "escape": "⎋", "delete": "⌫", "tab": "⇥", "space": "Space",
                                        "left": "←", "right": "→", "up": "↑", "down": "↓"]
        return s + (pretty[name] ?? name.uppercased())
    }

    /// "Ctrl+Alt+Shift+Q" (for the menu bar item title).
    public var pretty: String {
        var p: [String] = []
        if modifiers & Hotkey.control != 0 { p.append("Ctrl") }
        if modifiers & Hotkey.option != 0 { p.append("Alt") }
        if modifiers & Hotkey.shift != 0 { p.append("Shift") }
        if modifiers & Hotkey.cmd != 0 { p.append("Cmd") }
        let name = Hotkey.keyNames[keyCode] ?? "?"
        p.append(name.count == 1 ? name.uppercased() : name.capitalized)
        return p.joined(separator: "+")
    }

    /// {name: spec} -> valid hotkeys, plus the problems found.
    public static func build(_ bindings: [(String, String)]) -> ([(String, Hotkey)], [String]) {
        var out: [(String, Hotkey)] = [], errors: [String] = []
        for (name, spec) in bindings where !spec.isEmpty {
            do {
                let hk = try Hotkey(parsing: spec)
                if let other = out.first(where: { $0.1 == hk }) {
                    errors.append("hotkey \(name) = \"\(spec)\" is the same as \(other.0)")
                } else {
                    out.append((name, hk))
                }
            } catch {
                errors.append("hotkey \(name): \(error)")
            }
        }
        return (out, errors)
    }
}

public struct HotkeyError: Error, CustomStringConvertible {
    public let description: String
    init(_ d: String) { description = d }
}
