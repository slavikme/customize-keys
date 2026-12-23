import Foundation

public struct Modifiers: OptionSet, Hashable, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let control = Modifiers(rawValue: 1), option = Modifiers(rawValue: 2)
    public static let shift = Modifiers(rawValue: 4), command = Modifiers(rawValue: 8), function = Modifiers(rawValue: 16)

    static let order: [(Modifiers, String, String)] = [
        (.function, "fn", "fn "), (.control, "ctrl", "⌃"), (.option, "option", "⌥"), (.shift, "shift", "⇧"), (.command, "cmd", "⌘"),
    ]
}

/// A keyboard shortcut to send, written like `cmd+shift+4`.
public struct KeyCombo: Hashable, Sendable, CustomStringConvertible {
    public var modifiers: Modifiers
    public var key: String

    public init(modifiers: Modifiers, key: String) { self.modifiers = modifiers; self.key = key }

    public init?(_ text: String) {
        var modifiers: Modifiers = [], key: String?
        var parts = text.lowercased().split(separator: "+", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        // "cmd++" means Command and the plus key, which is Shift and "=".
        if parts.count >= 2, parts.suffix(2) == ["", ""] { parts.removeLast(2); parts += ["shift", "="] }
        for part in parts {
            switch part {
            case "cmd", "command", "⌘": modifiers.insert(.command)
            case "shift", "⇧": modifiers.insert(.shift)
            case "alt", "opt", "option", "⌥": modifiers.insert(.option)
            case "ctrl", "control", "⌃": modifiers.insert(.control)
            case "fn", "globe": modifiers.insert(.function)
            default:
                let name = Self.aliases[part] ?? part
                guard key == nil, Self.keyCodes[name] != nil else { return nil }
                key = name
            }
        }
        guard let key else { return nil }
        self.init(modifiers: modifiers, key: key)
    }

    public init?(keyCode: UInt16, modifiers: Modifiers) {
        guard let key = Self.keyCodes.first(where: { $0.value == keyCode })?.key else { return nil }
        self.init(modifiers: modifiers, key: key)
    }

    public var keyCode: UInt16 { Self.keyCodes[key] ?? 0 }

    public var description: String {
        (Modifiers.order.filter { modifiers.contains($0.0) }.map(\.1) + [key]).joined(separator: "+")
    }

    /// As shown in menus, for example ⇧⌘4.
    public var symbols: String {
        let label = Self.symbols[key] ?? (key.count == 1 || key.hasPrefix("f") ? key.uppercased() : key.capitalized)
        return Modifiers.order.filter { modifiers.contains($0.0) }.map(\.2).joined() + label
    }

    static let aliases = ["enter": "return", "esc": "escape", "backspace": "delete", "del": "forwarddelete", "spacebar": "space",
                          "arrowleft": "left", "arrowright": "right", "arrowup": "up", "arrowdown": "down", "minus": "-", "equals": "="]
    static let symbols = ["return": "↩", "escape": "⎋", "delete": "⌫", "forwarddelete": "⌦", "tab": "⇥", "space": "Space",
                          "left": "←", "right": "→", "up": "↑", "down": "↓", "pageup": "⇞", "pagedown": "⇟", "home": "↖", "end": "↘"]

    /// macOS virtual key codes (ANSI positions).
    public static let keyCodes: [String: UInt16] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12, "w": 13, "e": 14,
        "r": 15, "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23, "=": 24, "9": 25, "7": 26, "-": 27,
        "8": 28, "0": 29, "]": 30, "o": 31, "u": 32, "[": 33, "i": 34, "p": 35, "return": 36, "l": 37, "j": 38, "'": 39,
        "k": 40, ";": 41, "\\": 42, ",": 43, "/": 44, "n": 45, "m": 46, ".": 47, "tab": 48, "space": 49, "`": 50,
        "delete": 51, "escape": 53, "f17": 64, "f18": 79, "f19": 80, "f20": 90, "f5": 96, "f6": 97, "f7": 98, "f3": 99,
        "f8": 100, "f9": 101, "f11": 103, "f13": 105, "f16": 106, "f14": 107, "f10": 109, "f12": 111, "f15": 113,
        "help": 114, "home": 115, "pageup": 116, "forwarddelete": 117, "f4": 118, "end": 119, "f2": 120, "pagedown": 121,
        "f1": 122, "left": 123, "right": 124, "down": 125, "up": 126,
        "keypad0": 82, "keypad1": 83, "keypad2": 84, "keypad3": 85, "keypad4": 86, "keypad5": 87, "keypad6": 88,
        "keypad7": 89, "keypad8": 91, "keypad9": 92, "keypadenter": 76,
    ]
}

/// A lone modifier key that can be tapped, as in "double-tap Option".
public enum ModifierKey: String, CaseIterable, Sendable {
    case option, rightOption, command, rightCommand, control, shift, fn

    public var label: String {
        switch self {
        case .option: "Option ⌥"
        case .rightOption: "Right Option ⌥"
        case .command: "Command ⌘"
        case .rightCommand: "Right Command ⌘"
        case .control: "Control ⌃"
        case .shift: "Shift ⇧"
        case .fn: "fn / Globe"
        }
    }

    public var keyCode: UInt16 {
        switch self {
        case .option: 58
        case .rightOption: 61
        case .command: 55
        case .rightCommand: 54
        case .control: 59
        case .shift: 56
        case .fn: 63
        }
    }

    public var modifier: Modifiers {
        switch self {
        case .option, .rightOption: .option
        case .command, .rightCommand: .command
        case .control: .control
        case .shift: .shift
        case .fn: .function
        }
    }
}
