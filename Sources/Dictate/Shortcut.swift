import AppKit

/// A key or keys to press: modifiers alone (fn, right option), or a key with or without modifiers (⌃⌥D, F5).
/// Left and right modifiers are different keys here.
struct Shortcut: Codable, Equatable {
    var modifiers: Set<Int64> = []
    var key: Int64?
    var keyName: String?

    static func == (a: Shortcut, b: Shortcut) -> Bool { a.modifiers == b.modifiers && a.key == b.key }

    static let space: Int64 = 49, escape: Int64 = 53
    static let fn = Shortcut(modifiers: [63]), rightControl = Shortcut(modifiers: [62])
    static let rightOption = Shortcut(modifiers: [61]), rightCommand = Shortcut(modifiers: [54])
    static let common = [fn, rightControl, rightOption, rightCommand]

    /// Every modifier: its key code, the bit that says exactly that key is down, its name and symbol, and whether it is a right-hand one.
    private static let all: [(code: Int64, bit: UInt64, name: String, symbol: String, right: Bool)] = [
        (63, 0x800000, "fn", "globe", false),
        (59, 0x1, "control", "control", false), (62, 0x2000, "control", "control", true),
        (58, 0x20, "option", "option", false), (61, 0x40, "option", "option", true),
        (56, 0x2, "shift", "shift", false), (60, 0x4, "shift", "shift", true),
        (55, 0x8, "command", "command", false), (54, 0x10, "command", "command", true),
    ]

    static func held(_ flags: CGEventFlags) -> Set<Int64> { Set(all.filter { flags.rawValue & $0.bit != 0 }.map(\.code)) }
    static func bits(_ codes: Set<Int64>) -> UInt64 { all.filter { codes.contains($0.code) }.reduce(0) { $0 | $1.bit } }

    struct Cap: Hashable { let text: String; let symbol: String? }

    /// What to draw, one per key.
    var caps: [Cap] {
        let mods = Shortcut.all.filter { modifiers.contains($0.code) }
        return mods.map { m in
            let side = m.right ? "right " : (key == nil && mods.count == 1 && m.name != "fn" ? "left " : "")
            return Cap(text: side + m.name, symbol: m.symbol)
        } + (key == nil ? [] : [Cap(text: keyName ?? "key", symbol: nil)])
    }
    var label: String { caps.map(\.text).joined(separator: " + ") }

    /// The same keys with space added, the usual hands-free shortcut. Only possible when this one is modifiers alone.
    var plusSpace: Shortcut? { key == nil ? Shortcut(modifiers: modifiers, key: Shortcut.space, keyName: "space") : nil }

    /// Why this can't be used, or nil when it can.
    var problem: String? {
        guard let key else { return modifiers == [56] || modifiers == [60] ? "Shift is needed for capitals. Try another key." : nil }
        let strong = modifiers.subtracting([56, 60])
        if strong.isEmpty && !Shortcut.functionKeys.keys.contains(key) {
            return "You need that key for typing. Add control, option or command to it."
        }
        // ⌘ with A C V X Z S Q W or tab.
        if strong.isSubset(of: [54, 55]) && !strong.isEmpty && [0, 8, 9, 7, 6, 1, 12, 13, 48].contains(key) {
            return "Your Mac already uses that one. Try another."
        }
        return nil
    }

    private static let functionKeys: [Int64: String] = [
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12",
        105: "F13", 107: "F14", 113: "F15", 106: "F16", 64: "F17", 79: "F18", 80: "F19", 90: "F20",
    ]
    private static let named: [Int64: String] = [
        49: "space", 36: "return", 76: "enter", 48: "tab", 51: "delete", 117: "forward delete", 53: "esc", 123: "←", 124: "→", 125: "↓", 126: "↑",
        115: "home", 119: "end", 116: "page up", 121: "page down",
    ]

    static func name(_ code: Int64, _ event: CGEvent) -> String {
        if let n = functionKeys[code] ?? named[code] { return n }
        let typed = NSEvent(cgEvent: event)?.characters(byApplyingModifiers: [])?.uppercased() ?? ""
        return typed.isEmpty ? "key \(code)" : typed
    }
}
