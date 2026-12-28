import Foundation

/// Identifies one physical control in a form a person can read and write.
///
/// `keyboard.f5`, `media.playPause`, `button.4`, `wheel.up`, `hat.0`, `razer.m1`,
/// `usage:0x0C/0x00CD` (any HID control) or `report:04:2000` (a raw vendor report).
public enum KeyID: Hashable, Sendable {
    /// A standard HID control: a key, button or switch.
    case usage(page: UInt32, usage: UInt32)
    /// One direction of a wheel, or one position of a hat switch.
    case step(page: UInt32, usage: UInt32, value: Int)
    /// A key named by a vendor module.
    case vendor(module: String, key: String)
    /// A raw report from a vendor-defined interface.
    case report(id: UInt32, payload: [UInt8])

    public static let keyboardPage: UInt32 = 0x07
    public static let consumerPage: UInt32 = 0x0C
    public static let buttonPage: UInt32 = 0x09
    static let desktopPage: UInt32 = 0x01
    static let wheel: UInt32 = 0x38, hat: UInt32 = 0x39, pan: UInt32 = 0x0238

    /// Whether macOS can be told to ignore this key on one device without any permission.
    public var canBlockWithMapping: Bool {
        if case .usage(let page, _) = self { page == Self.keyboardPage || page == Self.consumerPage } else { false }
    }

    /// The CGEvent button number, for extra mouse buttons. Left and right are never blocked,
    /// since that could leave the user unable to click.
    public var blockableMouseButton: Int? {
        if case .usage(Self.buttonPage, let usage) = self, usage >= 3 { Int(usage) - 1 } else { nil }
    }

    /// Whether pressing this control already does something in macOS.
    public var hasNativeEffect: Bool {
        switch self {
        case .usage(let page, let usage):
            page == Self.keyboardPage || page == Self.consumerPage || (page == Self.buttonPage && usage <= 32)
        case .step(let page, let usage, _): usage != Self.hat && (page == Self.desktopPage || page == Self.consumerPage)
        case .vendor, .report: false
        }
    }

    /// Wheels and knobs send single ticks with no release, so they can't be held.
    public var isMomentary: Bool {
        switch self {
        case .step(_, let usage, _): usage != Self.hat
        case .vendor(let module, let key): VendorCatalog.key(module: module, id: key).map { $0.code == nil && !$0.isLightOnly } ?? false
        default: false
        }
    }

    /// It can only have a color, such as Fn on some keyboards.
    public var isLightOnly: Bool {
        if case .vendor(let module, let key) = self { VendorCatalog.key(module: module, id: key)?.isLightOnly ?? false } else { false }
    }
}

// MARK: - Text form

extension KeyID: CustomStringConvertible {
    public var description: String {
        switch self {
        case .usage(Self.keyboardPage, let usage):
            if let name = Self.keyboardNames[usage] { return "keyboard.\(name.id)" }
        case .usage(Self.consumerPage, let usage):
            if let name = Self.mediaNames[usage] { return "media.\(name.id)" }
        case .usage(Self.buttonPage, let usage): return "button.\(usage)"
        case .step(Self.desktopPage, Self.wheel, let value): return value > 0 ? "wheel.up" : "wheel.down"
        case .step(Self.consumerPage, Self.pan, let value): return value > 0 ? "wheel.right" : "wheel.left"
        case .step(Self.desktopPage, Self.hat, let value): return "hat.\(value)"
        case .vendor(let module, let key): return "\(module).\(key)"
        case .report(let id, let payload):
            return "report:" + Self.hex(id, 2) + ":" + payload.map { Self.hex(UInt32($0), 2) }.joined()
        default: break
        }
        switch self {
        case .usage(let page, let usage): return "usage:0x\(Self.hex(page, 2))/0x\(Self.hex(usage, 4))"
        case .step(let page, let usage, let value): return "usage:0x\(Self.hex(page, 2))/0x\(Self.hex(usage, 4))=\(value)"
        default: return ""
        }
    }

    public init?(_ text: String) {
        let lower = text.lowercased()
        if lower.hasPrefix("usage:") {
            var body = lower.dropFirst(6)
            var value: Int?
            if let equals = body.firstIndex(of: "=") {
                guard let parsed = Int(body[body.index(after: equals)...]) else { return nil }
                value = parsed
                body = body[..<equals]
            }
            let parts = body.split(separator: "/", omittingEmptySubsequences: false)
            guard parts.count == 2, let page = Self.number(parts[0]), let usage = Self.number(parts[1]),
                  page <= 0xFFFF, usage <= 0xFFFF else { return nil }
            self = value.map { .step(page: page, usage: usage, value: $0) } ?? .usage(page: page, usage: usage)
            return
        }
        if lower.hasPrefix("report:") {
            let parts = lower.dropFirst(7).split(separator: ":", omittingEmptySubsequences: false)
            guard parts.count == 2, let id = UInt32(parts[0], radix: 16), id <= 0xFF,
                  !parts[1].isEmpty, parts[1].count % 2 == 0 else { return nil }
            var bytes: [UInt8] = []
            var rest = parts[1]
            while !rest.isEmpty {
                guard let byte = UInt8(rest.prefix(2), radix: 16) else { return nil }
                bytes.append(byte)
                rest = rest.dropFirst(2)
            }
            self = .report(id: id, payload: bytes)
            return
        }
        guard let dot = lower.firstIndex(of: ".") else { return nil }
        let group = String(lower[..<dot]), name = String(lower[lower.index(after: dot)...])
        switch group {
        case "keyboard":
            guard let usage = Self.keyboardLookup[name] else { return nil }
            self = .usage(page: Self.keyboardPage, usage: usage)
        case "media":
            guard let usage = Self.mediaLookup[name] else { return nil }
            self = .usage(page: Self.consumerPage, usage: usage)
        case "button":
            guard let usage = UInt32(name), (1...0xFFFF).contains(usage) else { return nil }
            self = .usage(page: Self.buttonPage, usage: usage)
        case "wheel":
            switch name {
            case "up": self = .step(page: Self.desktopPage, usage: Self.wheel, value: 1)
            case "down": self = .step(page: Self.desktopPage, usage: Self.wheel, value: -1)
            case "right": self = .step(page: Self.consumerPage, usage: Self.pan, value: 1)
            case "left": self = .step(page: Self.consumerPage, usage: Self.pan, value: -1)
            default: return nil
            }
        case "hat":
            guard let value = Int(name), (0...8).contains(value) else { return nil }
            self = .step(page: Self.desktopPage, usage: Self.hat, value: value)
        default:
            guard let key = VendorCatalog.key(module: group, id: name) else { return nil }
            self = .vendor(module: group, key: key.id)
        }
    }

    private static func hex(_ value: UInt32, _ width: Int) -> String {
        let text = String(value, radix: 16, uppercase: true)
        return String(repeating: "0", count: max(0, width - text.count)) + text
    }

    private static func number(_ text: Substring) -> UInt32? {
        text.hasPrefix("0x") ? UInt32(text.dropFirst(2), radix: 16) : UInt32(text)
    }

    /// A name to suggest when the user captures this key.
    public var displayName: String {
        switch self {
        case .usage(Self.keyboardPage, let usage): Self.keyboardNames[usage]?.label ?? "Key \(usage)"
        case .usage(Self.consumerPage, let usage): Self.mediaNames[usage]?.label ?? "Media control \(usage)"
        case .usage(Self.buttonPage, 1): "Left button"
        case .usage(Self.buttonPage, 2): "Right button"
        case .usage(Self.buttonPage, 3): "Middle button"
        case .usage(Self.buttonPage, let usage): "Button \(usage)"
        case .step(Self.desktopPage, Self.wheel, let value): value > 0 ? "Scroll up" : "Scroll down"
        case .step(Self.consumerPage, Self.pan, let value): value > 0 ? "Scroll right" : "Scroll left"
        case .step(Self.desktopPage, Self.hat, let value):
            ["D-pad up", "D-pad up-right", "D-pad right", "D-pad down-right", "D-pad down",
             "D-pad down-left", "D-pad left", "D-pad up-left"][safe: value] ?? "D-pad \(value)"
        case .vendor(let module, let key): VendorCatalog.key(module: module, id: key)?.label ?? key.uppercased()
        case .report: "Special key"
        case .usage(_, let usage): "Control \(usage)"
        case .step(_, let usage, let value): "Control \(usage) (\(value))"
        }
    }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

// MARK: - Names

extension KeyID {
    typealias Name = (id: String, label: String)

    static let keyboardNames: [UInt32: Name] = {
        var names: [UInt32: Name] = [:]
        for (offset, letter) in "abcdefghijklmnopqrstuvwxyz".enumerated() {
            names[UInt32(0x04 + offset)] = (String(letter), letter.uppercased())
        }
        for (offset, digit) in "1234567890".enumerated() { names[UInt32(0x1E + offset)] = (String(digit), String(digit)) }
        for number in 1...12 { names[UInt32(0x39 + number)] = ("f\(number)", "F\(number)") }
        for number in 13...24 { names[UInt32(0x68 + number - 13)] = ("f\(number)", "F\(number)") }
        for number in 1...9 { names[UInt32(0x58 + number)] = ("keypad\(number)", "Keypad \(number)") }
        let others: [(UInt32, String, String)] = [
            (0x28, "return", "Return"), (0x29, "escape", "Escape"), (0x2A, "delete", "Delete"), (0x2B, "tab", "Tab"),
            (0x2C, "space", "Space"), (0x2D, "minus", "Minus"), (0x2E, "equals", "Equals"),
            (0x2F, "leftBracket", "["), (0x30, "rightBracket", "]"), (0x31, "backslash", "Backslash"),
            (0x32, "nonUSHash", "Non-US #"), (0x33, "semicolon", "Semicolon"), (0x34, "quote", "Quote"),
            (0x35, "grave", "Backtick"), (0x36, "comma", "Comma"), (0x37, "period", "Period"), (0x38, "slash", "Slash"),
            (0x39, "capsLock", "Caps Lock"), (0x46, "printScreen", "Print Screen"), (0x47, "scrollLock", "Scroll Lock"),
            (0x48, "pause", "Pause"), (0x49, "insert", "Insert"), (0x4A, "home", "Home"), (0x4B, "pageUp", "Page Up"),
            (0x4C, "forwardDelete", "Forward Delete"), (0x4D, "end", "End"), (0x4E, "pageDown", "Page Down"),
            (0x4F, "right", "Right Arrow"), (0x50, "left", "Left Arrow"), (0x51, "down", "Down Arrow"), (0x52, "up", "Up Arrow"),
            (0x53, "numLock", "Num Lock"), (0x54, "keypadSlash", "Keypad /"), (0x55, "keypadStar", "Keypad *"),
            (0x56, "keypadMinus", "Keypad -"), (0x57, "keypadPlus", "Keypad +"), (0x58, "keypadEnter", "Keypad Enter"),
            (0x62, "keypad0", "Keypad 0"), (0x63, "keypadPeriod", "Keypad ."), (0x64, "nonUSBackslash", "ISO key"),
            (0x65, "menu", "Menu"), (0x67, "keypadEquals", "Keypad ="), (0x75, "help", "Help"),
            (0x7F, "mute", "Mute"), (0x80, "volumeUp", "Volume Up"), (0x81, "volumeDown", "Volume Down"),
            (0xE0, "leftControl", "Left Control"), (0xE1, "leftShift", "Left Shift"), (0xE2, "leftOption", "Left Option"),
            (0xE3, "leftCommand", "Left Command"), (0xE4, "rightControl", "Right Control"), (0xE5, "rightShift", "Right Shift"),
            (0xE6, "rightOption", "Right Option"), (0xE7, "rightCommand", "Right Command"),
        ]
        for (usage, id, label) in others { names[usage] = (id, label) }
        return names
    }()

    static let mediaNames: [UInt32: Name] = [
        0x30: ("power", "Power"), 0x32: ("sleep", "Sleep"), 0x40: ("menu", "Menu"),
        0x6F: ("brightnessUp", "Brightness Up"), 0x70: ("brightnessDown", "Brightness Down"),
        0xB0: ("play", "Play"), 0xB1: ("pause", "Pause"), 0xB2: ("record", "Record"),
        0xB3: ("fastForward", "Fast Forward"), 0xB4: ("rewind", "Rewind"), 0xB5: ("next", "Next Track"),
        0xB6: ("previous", "Previous Track"), 0xB7: ("stop", "Stop"), 0xB8: ("eject", "Eject"),
        0xCD: ("playPause", "Play/Pause"), 0xCF: ("dictation", "Dictation"), 0xE2: ("mute", "Mute"),
        0xE9: ("volumeUp", "Volume Up"), 0xEA: ("volumeDown", "Volume Down"),
        0x183: ("mediaPlayer", "Media Player"), 0x18A: ("mail", "Mail"), 0x192: ("calculator", "Calculator"),
        0x194: ("computer", "My Computer"), 0x221: ("search", "Search"), 0x223: ("home", "Home Page"),
        0x224: ("back", "Back"), 0x225: ("forward", "Forward"), 0x226: ("stopLoading", "Stop Loading"),
        0x227: ("refresh", "Refresh"), 0x22A: ("bookmarks", "Bookmarks"),
    ]

    static let keyboardLookup = Dictionary(uniqueKeysWithValues: keyboardNames.map { ($1.id.lowercased(), $0) })
    static let mediaLookup = Dictionary(uniqueKeysWithValues: mediaNames.map { ($1.id.lowercased(), $0) })
}

extension KeyID {
    public var isTyping: Bool { if case .usage(Self.keyboardPage, let usage) = self { (0x04...0x38).contains(usage) && usage != 0x29 } else { false } }
    public var isModifier: Bool { if case .usage(Self.keyboardPage, let usage) = self { (0xE0...0xE7).contains(usage) } else { false } }
}
