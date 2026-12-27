import Foundation

/// A key that only a vendor module can report.
public struct VendorKey: Hashable, Sendable {
    public let id: String
    public let label: String
    /// The key's number in the device's own report. Nil for a turn, which arrives as scrolling.
    public let code: UInt8?
    /// What the key did before the device was switched into its special mode.
    public let nativeMedia: MediaCommand?
    /// The key's name in earlier versions, so older configs keep working.
    public let formerID: KeyID?

    init(_ id: String, _ label: String, _ code: UInt8?, native: MediaCommand? = nil, formerID: KeyID? = nil) {
        self.id = id; self.label = label; self.code = code; nativeMedia = native; self.formerID = formerID
    }
}

/// How the user wants a device's keys lit.
public struct Lighting: Hashable, Sendable {
    public struct RGB: Hashable, Sendable {
        public var red: UInt8, green: UInt8, blue: UInt8
        public init(red: UInt8, green: UInt8, blue: UInt8) { self.red = red; self.green = green; self.blue = blue }

        /// Reads `#RRGGBB`.
        public init?(_ text: String) {
            let digits = text.hasPrefix("#") ? text.dropFirst() : text[...]
            guard digits.count == 6, digits.allSatisfy(\.isHexDigit), let value = UInt32(digits, radix: 16) else { return nil }
            self.init(red: UInt8(value >> 16), green: UInt8(value >> 8 & 0xFF), blue: UInt8(value & 0xFF))
        }

        public var text: String { String(format: "#%02X%02X%02X", red, green, blue) }
    }

    public var on: Bool
    /// One steady colour, or nil to keep whatever colour or effect the device has.
    public var color: RGB?
    /// Percent.
    public var brightness: Int

    public init(on: Bool = true, color: RGB? = nil, brightness: Int = 100) {
        self.on = on; self.color = color; self.brightness = brightness
    }

    /// This lighting after the brightness was changed on the device itself. Dimming to nothing turns it off,
    /// and keeps the last brightness for when it is turned on again.
    public func following(level: UInt8) -> Lighting {
        guard level > 0 else { return Lighting(on: false, color: color, brightness: brightness) }
        return Lighting(on: true, color: color, brightness: max(1, (Int(level) * 100 + 127) / 255))
    }

    /// What to show and to start changes from: the user's choice, corrected by what the device really has.
    /// Nil if neither is known. The colour stays nil unless the user chose one.
    public static func shown(chosen: Lighting?, now: CurrentLighting?) -> Lighting? {
        guard let now else { return chosen }
        return (chosen ?? Lighting()).following(level: now.level)
    }

    /// The brightness a device is given, from 0 to 255.
    public var level: UInt8 { on ? UInt8((min(max(brightness, 0), 100) * 255 + 50) / 100) : 0 }
}

/// What a device's lights are doing, as read from the device.
public struct CurrentLighting: Hashable, Sendable {
    /// From 0 to 255.
    public var level: UInt8
    /// Nil if it is showing an effect rather than one steady colour.
    public var color: Lighting.RGB?

    public init(level: UInt8, color: Lighting.RGB? = nil) { self.level = level; self.color = color }

    /// What this becomes once the device has done what the user asked.
    public func applying(_ lighting: Lighting) -> CurrentLighting {
        CurrentLighting(level: lighting.level, color: lighting.on ? lighting.color ?? color : color)
    }
}

public enum VendorCatalog {
    public static let keys: [String: [VendorKey]] = [RazerProtocol.moduleID: RazerProtocol.keys]

    public static func key(module: String, id: String) -> VendorKey? {
        keys[module]?.first { $0.id.lowercased() == id.lowercased() }
    }
}

/// The parts of Razer's protocol that need no hardware, so they can be tested.
/// Packets are 90-byte feature reports, as documented by the OpenRazer project.
public enum RazerProtocol {
    public static let moduleID = "razer"
    public static let vendorID = 0x1532
    public static let packetSize = 90

    /// Only models tested with this protocol. Never send Razer packets to anything else.
    public struct Model: Sendable {
        public let name: String
        public let productIDs: [Int]
        public let transactionID: UInt8
        /// Connections on which the interface that scrolls belongs to the roller alone. A dongle may also carry
        /// a mouse, which must never be taken over.
        public let rollerProductIDs: Set<Int>
    }

    public static let models = [
        Model(name: "BlackWidow V4 Low-Profile HyperSpeed", productIDs: [0x02CC, 0x02C9], transactionID: 0x1F, rollerProductIDs: [0x02CC]),
    ]

    public static func model(vendorID: Int?, productID: Int?) -> Model? {
        guard vendorID == Self.vendorID, let productID else { return nil }
        return models.first { $0.productIDs.contains(productID) }
    }

    public static let keys = [
        VendorKey("m1", "M1", 0x20), VendorKey("m2", "M2", 0x21), VendorKey("m3", "M3", 0x22), VendorKey("m4", "M4", 0x23),
        VendorKey("ai", "AI", 0xF7),
        VendorKey("previous", "Previous Track", 0x54, native: .previous),
        VendorKey("playPause", "Play/Pause", 0x55, native: .playPause),
        VendorKey("next", "Next Track", 0x53, native: .next),
        rollerUp, rollerDown,
        VendorKey("rollerPress", "Roller Press", 0x52, native: .mute),
    ]

    /// Media controls the special keys and roller send in normal mode: next, previous, play/pause, mute, volume up and down.
    public static let normalModeUsages: Set<UInt32> = [0xB5, 0xB6, 0xCD, 0xE2, 0xE9, 0xEA]

    static let rollerUp = VendorKey("rollerUp", "Roller Up", nil, native: .volumeUp, formerID: .step(page: KeyID.desktopPage, usage: KeyID.wheel, value: 1))
    static let rollerDown = VendorKey("rollerDown", "Roller Down", nil, native: .volumeDown, formerID: .step(page: KeyID.desktopPage, usage: KeyID.wheel, value: -1))

    /// In special mode the roller reports turns as a mouse wheel.
    public static func rollerKey(wheel: Int) -> KeyID? {
        wheel == 0 ? nil : .vendor(module: moduleID, key: (wheel > 0 ? rollerUp : rollerDown).id)
    }

    public static func deviceModePacket(driver: Bool, transactionID: UInt8) -> [UInt8] {
        packet(commandClass: 0x00, command: 0x04, arguments: [driver ? 0x03 : 0x00, 0x00], transactionID: transactionID)
    }

    static func packet(commandClass: UInt8, command: UInt8, arguments: [UInt8], transactionID: UInt8) -> [UInt8] {
        var packet = [UInt8](repeating: 0, count: packetSize)
        packet[1] = transactionID
        packet[5] = UInt8(arguments.count)
        packet[6] = commandClass
        packet[7] = command
        packet.replaceSubrange(8..<8 + arguments.count, with: arguments)
        packet[88] = packet[2..<88].reduce(0, ^)
        return packet
    }

    // MARK: Lighting

    private static let backlight: UInt8 = 0x05
    private static let live: UInt8 = 0x00, saved: UInt8 = 0x01

    /// Commands that save this lighting in the keyboard, which also shows it at once.
    /// Off is zero brightness, so the colour stays as it was. Without a colour, only the brightness is touched.
    public static func lightingPackets(_ lighting: Lighting, transactionID: UInt8) -> [[UInt8]] {
        let brightness = packet(commandClass: 0x0F, command: 0x04, arguments: [saved, backlight, lighting.level], transactionID: transactionID)
        guard lighting.on, let color = lighting.color else { return [brightness] }
        return [packet(commandClass: 0x0F, command: 0x02, arguments: [saved, backlight] + steady(color), transactionID: transactionID), brightness]
    }

    /// Questions for the keyboard, with how each answer starts if it already has this lighting.
    public static func lightingChecks(_ lighting: Lighting, transactionID: UInt8) -> [(query: [UInt8], expected: [UInt8])] {
        [live, saved].flatMap { store in
            let brightness = (query: brightnessQuery(store, transactionID), expected: [store, backlight, lighting.level])
            guard lighting.on, let color = lighting.color else { return [brightness] }
            return [brightness, (query: effectQuery(store, transactionID), expected: [store, backlight] + steady(color))]
        }
    }

    /// Questions about what the lights are doing now, answered by `currentLighting`. They change nothing.
    public static func lightingQueries(transactionID: UInt8) -> (brightness: [UInt8], effect: [UInt8]) {
        (brightnessQuery(live, transactionID), effectQuery(live, transactionID))
    }

    /// Reads both answers. Nil if the brightness isn't in them, since a guess would be worse.
    public static func currentLighting(brightness: ArraySlice<UInt8>?, effect: ArraySlice<UInt8>?) -> CurrentLighting? {
        guard let brightness = brightness.map(Array.init), brightness.count >= 3, brightness.starts(with: [live, backlight]) else { return nil }
        var color: Lighting.RGB?
        if let effect = effect.map(Array.init), effect.count >= 9, effect.starts(with: [live, backlight] + steady(.init(red: 0, green: 0, blue: 0)).prefix(4)) {
            color = .init(red: effect[6], green: effect[7], blue: effect[8])
        }
        return CurrentLighting(level: brightness[2], color: color)
    }

    private static func brightnessQuery(_ store: UInt8, _ transactionID: UInt8) -> [UInt8] {
        packet(commandClass: 0x0F, command: 0x84, arguments: [store, backlight, 0], transactionID: transactionID)
    }

    private static func effectQuery(_ store: UInt8, _ transactionID: UInt8) -> [UInt8] {
        packet(commandClass: 0x0F, command: 0x82, arguments: [store, backlight] + [UInt8](repeating: 0, count: 10), transactionID: transactionID)
    }

    /// The effect that shows one steady colour.
    private static func steady(_ color: Lighting.RGB) -> [UInt8] { [0x01, 0x00, 0x00, 0x01, color.red, color.green, color.blue] }

    /// The new brightness, if this input report says it was changed on the keyboard.
    public static func reportedBrightness(_ report: [UInt8]) -> UInt8? {
        report.count >= 3 && report[0] == 0x05 && report[1] == 0x08 ? report[2] : nil
    }

    /// What the device answered, or nil if this isn't a successful answer to that command.
    public static func answer(to packet: [UInt8], in response: [UInt8]) -> ArraySlice<UInt8>? {
        guard response.count == packetSize, succeeded(response), response[6] == packet[6], response[7] == packet[7] else { return nil }
        return response[8..<88]
    }

    public static func succeeded(_ response: [UInt8]) -> Bool { response.first == 0x02 }

    /// Turns input reports into presses and releases. Several interfaces repeat the same press.
    public struct Decoder: Sendable {
        private var held: VendorKey?
        public init() {}

        public enum Event: Equatable, Sendable { case down(VendorKey), up(VendorKey) }

        public mutating func decode(_ report: [UInt8]) -> [Event] {
            guard report.count >= 2, report[0] == 0x04 else { return [] }
            let key = keys.first { $0.code == report[1] }
            guard key != held else { return [] }
            var events: [Event] = []
            if let held { events.append(.up(held)) }
            if let key { events.append(.down(key)) }
            held = key
            return events
        }
    }
}
