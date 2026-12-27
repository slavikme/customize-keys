import Foundation

/// One HID interface. A single keyboard often has several.
public struct InterfaceInfo: Hashable, Sendable {
    public var id: UInt64
    public var hardware: HardwareID
    public var location: Int?
    public var transport: String?
    public var usages: [Usage]
    public var maxFeatureReport: Int

    public struct Usage: Hashable, Sendable {
        public var page: Int, usage: Int
        public init(_ page: Int, _ usage: Int) { self.page = page; self.usage = usage }
    }

    public init(id: UInt64, hardware: HardwareID, location: Int? = nil, transport: String? = nil, usages: [Usage] = [], maxFeatureReport: Int = 0) {
        self.id = id; self.hardware = hardware; self.location = location; self.transport = transport
        self.usages = usages; self.maxFeatureReport = maxFeatureReport
    }

    /// Interfaces with the same group belong to the same physical device.
    public var group: String {
        [hardware.vendorID, hardware.productID, location].map { $0.map(String.init) ?? "-" }.joined(separator: ":")
            + (location == nil ? ":\(hardware.serial ?? "")\(hardware.product ?? "")" : "")
    }

    /// Something a person presses. Macs also expose dozens of temperature and motion sensors as HID devices.
    public var isInput: Bool { usages.contains { Self.kind($0) != nil } }

    public var isVendorDefined: Bool { !usages.isEmpty && usages.allSatisfy { $0.page >= 0xFF00 } }

    /// Has nothing but a mouse on it, so taking it over can't stop anyone typing.
    public var isMouseOnly: Bool { usages.contains(.init(1, 2)) && usages.allSatisfy { [.init(1, 2), .init(1, 1)].contains($0) } }

    static func kind(_ usage: Usage) -> DeviceKind? {
        switch (usage.page, usage.usage) {
        case (1, 6): .keyboard
        case (1, 7): .keypad
        case (1, 2), (1, 1): .mouse
        case (0x0D, 5): .trackpad
        case (0x0D, _): .tablet
        case (1, 4), (1, 5), (1, 8), (2, _): .gameController
        case (0x0C, _): .remote
        case (0x0B, _): .headset
        case (1, 0x80), (9, _): .other
        default: nil
        }
    }
}

public enum DeviceKind: String, Sendable, CaseIterable {
    // Most telling first: a keyboard that also has media keys is a keyboard.
    case keyboard, trackpad, keypad, gameController, tablet, headset, mouse, remote, other

    public static func of(_ interfaces: some Sequence<InterfaceInfo>) -> DeviceKind {
        let interfaces = Array(interfaces)
        let kinds = Set(interfaces.flatMap(\.usages).compactMap(InterfaceInfo.kind))
        // Gaming mice also expose a keyboard interface for macros. Their name is the best hint.
        let name = interfaces.compactMap(\.hardware.product).first?.lowercased() ?? ""
        if kinds.contains(.mouse), name.contains("mouse") { return .mouse }
        if interfaces.contains(where: { $0.transport == "Audio" }) { return .headset }
        return allCases.first(where: kinds.contains) ?? .other
    }

    public var symbol: String {
        switch self {
        case .keyboard: "keyboard"
        case .trackpad: "rectangle.and.hand.point.up.left"
        case .keypad: "circle.grid.3x3"
        case .gameController: "gamecontroller"
        case .tablet: "pencil.and.scribble"
        case .headset: "headphones"
        case .mouse: "computermouse"
        case .remote: "av.remote"
        case .other: "dial.medium"
        }
    }

    public var label: String {
        switch self {
        case .keyboard: "Keyboard"
        case .trackpad: "Trackpad"
        case .keypad: "Keypad"
        case .gameController: "Game controller"
        case .tablet: "Drawing tablet"
        case .headset: "Headset"
        case .mouse: "Mouse"
        case .remote: "Media control"
        case .other: "Input device"
        }
    }
}

/// Works out which `UserKeyMapping` entries to write, without disturbing any the user made with other tools.
public struct KeyBlocking: Equatable, Sendable {
    public struct Entry: Hashable, Sendable {
        public var source: UInt64, destination: UInt64
        public init(source: UInt64, destination: UInt64) { self.source = source; self.destination = destination }
    }

    /// The keyboard page's "no event" usage.
    public static let nowhere: UInt64 = 0x7_0000_0000

    public static func code(_ key: KeyID) -> UInt64? {
        guard key.canBlockWithMapping, case .usage(let page, let usage) = key else { return nil }
        return UInt64(page) << 32 | UInt64(usage)
    }

    /// `ours` holds each source we blocked and what it was mapped to before, if anything.
    public static func apply(current: [Entry], ours: [UInt64: UInt64?], wanted: Set<UInt64>) -> (entries: [Entry], ours: [UInt64: UInt64?]) {
        var originals: [Entry] = []
        for entry in current {
            if entry.destination == nowhere, let previous = ours[entry.source] {
                if let previous { originals.append(Entry(source: entry.source, destination: previous)) }
            } else {
                originals.append(entry)
            }
        }
        var remembered: [UInt64: UInt64?] = [:]
        for source in wanted { remembered.updateValue(originals.first { $0.source == source }?.destination, forKey: source) }
        let kept = originals.filter { !wanted.contains($0.source) }
        return (kept + wanted.sorted().map { Entry(source: $0, destination: nowhere) }, remembered)
    }

    /// Apple keyboards turn F-keys into brightness, volume and so on before mappings apply, so
    /// blocking F1 must also block what F1 becomes. The property is a flat list of from, to pairs.
    public static func functionKeyAliases(_ property: String?) -> [UInt64: UInt64] {
        let codes = (property ?? "").split(separator: ",").compactMap { text -> UInt64? in
            let digits = text.trimmingCharacters(in: .whitespaces).lowercased()
            guard let packed = UInt64(digits.hasPrefix("0x") ? String(digits.dropFirst(2)) : digits, radix: 16) else { return nil }
            return (packed >> 16) << 32 | (packed & 0xFFFF)
        }
        var result: [UInt64: UInt64] = [:]
        for index in stride(from: 0, to: codes.count - 1, by: 2) { result[codes[index]] = codes[index + 1] }
        return result
    }
}
