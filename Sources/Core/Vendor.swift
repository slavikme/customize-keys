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
    /// It has a light to color, but its job belongs to the device, so it can't be customized.
    public let isLightOnly: Bool

    init(_ id: String, _ label: String, _ code: UInt8?, native: MediaCommand? = nil, formerID: KeyID? = nil, isLightOnly: Bool = false) {
        self.id = id; self.label = label; self.code = code; nativeMedia = native; self.formerID = formerID; self.isLightOnly = isLightOnly
    }
}

/// How the user wants a device's keys lit.
public struct Lighting: Hashable, Sendable {
    public struct RGB: Hashable, Sendable {
        public var red: UInt8, green: UInt8, blue: UInt8
        public init(red: UInt8, green: UInt8, blue: UInt8) { self.red = red; self.green = green; self.blue = blue }
        public static let white = RGB(red: 255, green: 255, blue: 255)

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
    /// Keys with a colour of their own. All others have `color`.
    public var keys: [KeyID: RGB]

    public init(on: Bool = true, color: RGB? = nil, brightness: Int = 100, keys: [KeyID: RGB] = [:]) {
        self.on = on; self.color = color; self.brightness = brightness; self.keys = keys
    }

    /// Without the keys whose lights aren't known, which can't be coloured.
    public func limited(to lights: KeyLights?) -> Lighting {
        var result = self
        result.keys = keys.filter { lights?.positions[$0.key] != nil }
        return result
    }

    /// How a key's light looks on screen: its color, dimmed with the brightness, but always brighter than an unlit one.
    /// Nil if that isn't known: the lights are off, or the device shows an effect of its own.
    public func screenColor(of key: KeyID?, now: CurrentLighting?) -> RGB? {
        guard on, let color = key.flatMap({ keys[$0] }) ?? steadyColor(now: now) else { return nil }
        let scale = 0.65 + 0.35 * Double(min(max(brightness, 0), 100)) / 100
        func dim(_ channel: UInt8) -> UInt8 { UInt8((Double(channel) * scale).rounded()) }
        return RGB(red: dim(color.red), green: dim(color.green), blue: dim(color.blue))
    }

    /// The color for all keys, as far as it is known. What the device reports wins over what was chosen.
    public func steadyColor(now: CurrentLighting?) -> RGB? {
        guard let now, !now.showsKeyColors else { return color }
        return now.color
    }

    /// This lighting with a color for these keys. The others keep `base` if they had no known color.
    /// A nil color returns the keys to the color for all keys.
    public func painting(_ keys: Set<KeyID>, _ color: RGB?, base: RGB) -> Lighting {
        var result = self
        if color != nil { result.color = result.color ?? base }
        for key in keys { result.keys[key] = color }
        return result
    }

    /// This lighting after the brightness was changed on the device itself. Dimming to nothing turns it off,
    /// and keeps the last brightness for when it is turned on again.
    public func following(level: UInt8) -> Lighting {
        var result = self
        result.on = level > 0
        if level > 0 { result.brightness = max(1, (Int(level) * 100 + 127) / 255) }
        return result
    }

    /// Whether the user changed the brightness on the device and nothing else is different. A device that reset
    /// itself loses its colours too.
    public func differsOnlyInBrightness(from now: CurrentLighting) -> Bool {
        guard level != now.level else { return false }
        if !keys.isEmpty { return now.showsKeyColors || !on }
        return color == nil || color == now.color
    }

    /// What to show and to start changes from: the user's choice, corrected by what the device really has.
    /// Nil if neither is known. The colour stays nil unless the user chose one.
    public static func shown(chosen: Lighting?, now: CurrentLighting?) -> Lighting? {
        guard let now else { return chosen }
        return (chosen ?? Lighting()).following(level: now.level)
    }

    /// The brightness, from 0 to 255, after a step of a tenth up (1) or down (-1).
    public static func level(_ level: UInt8, changedBy step: Int) -> UInt8 {
        UInt8(min(max(((Int(level) * 10 + 127) / 255 + step) * 255 / 10, 0), 255))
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
    /// Whether it shows colours sent for each key. The device can't tell which.
    public var showsKeyColors: Bool

    public init(level: UInt8, color: Lighting.RGB? = nil, showsKeyColors: Bool = false) {
        self.level = level; self.color = color; self.showsKeyColors = showsKeyColors
    }

    /// What this becomes once the device has done what the user asked.
    public func applying(_ lighting: Lighting) -> CurrentLighting {
        guard lighting.on, let new = lighting.color else { return CurrentLighting(level: lighting.level, color: color, showsKeyColors: showsKeyColors) }
        return lighting.keys.isEmpty ? CurrentLighting(level: lighting.level, color: new) : CurrentLighting(level: lighting.level, showsKeyColors: true)
    }
}

public enum VendorCatalog {
    public static let keys: [String: [VendorKey]] = [RazerProtocol.moduleID: RazerProtocol.keys + RazerProtocol.lightOnlyKeys]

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

        /// Why a key can't be used on this connection, or nil if it can.
        public func unavailable(_ key: KeyID, productID: Int) -> String? {
            guard case .vendor(RazerProtocol.moduleID, let id) = key, [rollerUp.id, rollerDown.id].contains(id), !rollerProductIDs.contains(productID) else { return nil }
            return "Turning the roller needs the cable"
        }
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
        VendorKey("ai", "AI", 0xF7), VendorKey("copilot", "Copilot", 0xF6),
        VendorKey("previous", "Previous Track", 0x54, native: .previous),
        VendorKey("playPause", "Play/Pause", 0x55, native: .playPause),
        VendorKey("next", "Next Track", 0x53, native: .next),
        rollerUp, rollerDown,
        VendorKey("rollerPress", "Roller Press", 0x52, native: .mute),
    ]

    public static let lightOnlyKeys = [("fn", "Fn"), ("wireless", "Wireless"), ("bluetooth", "Bluetooth"), ("battery", "Battery")].map { VendorKey($0, $1, nil, isLightOnly: true) }

    /// Media controls the special keys and roller send in normal mode: next, previous, play/pause, mute, volume up and down.
    public static let normalModeUsages: Set<UInt32> = [0xB5, 0xB6, 0xCD, 0xE2, 0xE9, 0xEA]

    // Version 1.0 named turns by the wheel's sign, which is the opposite of the way the roller turns.
    static let rollerUp = VendorKey("rollerUp", "Roller Up", nil, native: .volumeUp, formerID: .step(page: KeyID.desktopPage, usage: KeyID.wheel, value: -1))
    static let rollerDown = VendorKey("rollerDown", "Roller Down", nil, native: .volumeDown, formerID: .step(page: KeyID.desktopPage, usage: KeyID.wheel, value: 1))

    /// In special mode the roller reports turns as a mouse wheel. Turning it up sends a negative number.
    public static func rollerKey(wheel: Int) -> KeyID? {
        wheel == 0 ? nil : .vendor(module: moduleID, key: (wheel < 0 ? rollerUp : rollerDown).id)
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

    /// One change to the lighting: the command, and questions that show whether it is needed.
    public struct LightingStep: Sendable {
        public let packet: [UInt8]
        /// How each answer starts if the keyboard already has this.
        public let checks: [(query: [UInt8], expected: [UInt8])]
    }

    /// What it takes to save this lighting in the keyboard, which also shows it at once.
    /// Off is zero brightness, so the colour stays as it was. Without a colour, only the brightness is touched.
    public static func lightingSteps(_ lighting: Lighting, transactionID: UInt8) -> [LightingStep] {
        let brightness = LightingStep(
            packet: packet(commandClass: 0x0F, command: 0x04, arguments: [saved, backlight, lighting.level], transactionID: transactionID),
            checks: [live, saved].map { (brightnessQuery($0, transactionID), [$0, backlight, lighting.level]) })
        guard lighting.on, let color = lighting.color else { return [brightness] }
        // Colours for single keys are shown on top of the saved colour, so what is live is meant to differ.
        let stores = lighting.keys.isEmpty ? [live, saved] : [saved]
        let effect = LightingStep(
            packet: packet(commandClass: 0x0F, command: 0x02, arguments: [saved, backlight] + steady(color), transactionID: transactionID),
            checks: stores.map { (effectQuery($0, transactionID), [$0, backlight] + steady(color)) })
        return [effect, brightness]
    }

    /// The keys whose printed function, with Fn, is the brightness. In special mode the keyboard leaves that to the app.
    public static let brightnessKeys: [KeyID: Int] = [.usage(page: KeyID.keyboardPage, usage: 0x44): -1, .usage(page: KeyID.keyboardPage, usage: 0x45): 1]

    public static func brightnessChange(for key: KeyID) -> Int? { brightnessKeys[key] }

    /// Changes only what shows now, not what the keyboard has saved.
    public static func brightnessPacket(level: UInt8, transactionID: UInt8) -> [UInt8] {
        packet(commandClass: 0x0F, command: 0x04, arguments: [live, backlight, level], transactionID: transactionID)
    }

    /// Commands that show a colour on every key, or none if no key has its own.
    /// The format comes from OpenRazer's documentation of similar models.
    public static func keyColorPackets(_ lighting: Lighting, lights: KeyLights?, transactionID: UInt8) -> [[UInt8]] {
        guard let lights, lighting.on, !lighting.limited(to: lights).keys.isEmpty else { return [] }
        return framePackets(lights.frame(lighting), transactionID: transactionID) + [showFramePacket(transactionID: transactionID)]
    }

    /// Sends colours without showing them yet. A command holds up to 22, so a longer row takes two.
    static func framePackets(_ rows: [[Lighting.RGB]], transactionID: UInt8) -> [[UInt8]] {
        let most = 22
        return rows.enumerated().flatMap { row, colors -> [[UInt8]] in
            stride(from: 0, to: colors.count, by: most).map { start -> [UInt8] in
                let part = colors[start..<min(start + most, colors.count)]
                // Always the same length, which OpenRazer found to work on most models.
                var arguments = [UInt8](repeating: 0, count: 5 + most * 3)
                arguments[2] = UInt8(row)
                arguments[3] = UInt8(start)
                arguments[4] = UInt8(part.endIndex - 1)
                for (index, color) in part.enumerated() { arguments.replaceSubrange(5 + index * 3..<8 + index * 3, with: [color.red, color.green, color.blue]) }
                return packet(commandClass: 0x0F, command: 0x03, arguments: arguments, transactionID: transactionID)
            }
        }
    }

    static func showFramePacket(transactionID: UInt8) -> [UInt8] {
        packet(commandClass: 0x0F, command: 0x02, arguments: [live, 0, keyColorsEffect] + [UInt8](repeating: 0, count: 9), transactionID: transactionID)
    }

    private static let keyColorsEffect: UInt8 = 0x08

    /// Questions about what the lights are doing now, answered by `currentLighting`. They change nothing.
    public static func lightingQueries(transactionID: UInt8) -> (brightness: [UInt8], effect: [UInt8]) {
        (brightnessQuery(live, transactionID), effectQuery(live, transactionID))
    }

    /// Reads both answers. Nil if the brightness isn't in them, since a guess would be worse.
    public static func currentLighting(brightness: ArraySlice<UInt8>?, effect: ArraySlice<UInt8>?) -> CurrentLighting? {
        guard let brightness = brightness.map(Array.init), brightness.count >= 3, brightness.starts(with: [live, backlight]) else { return nil }
        var color: Lighting.RGB?
        let effect = effect.map(Array.init)
        if let effect, effect.count >= 9, effect.starts(with: [live, backlight] + steady(.init(red: 0, green: 0, blue: 0)).prefix(4)) {
            color = .init(red: effect[6], green: effect[7], blue: effect[8])
        }
        return CurrentLighting(level: brightness[2], color: color, showsKeyColors: effect.map { $0.count >= 3 && $0[2] == keyColorsEffect } ?? false)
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
        private var isFnHeld = false
        private static let fn: UInt8 = 0x01
        public init() {}

        public enum Event: Equatable, Sendable { case down(VendorKey), up(VendorKey), fn(Bool) }

        public mutating func decode(_ report: [UInt8]) -> [Event] {
            guard report.count >= 2, report[0] == 0x04 else { return [] }
            let codes = report.dropFirst()
            var events: [Event] = []
            if codes.contains(Self.fn) != isFnHeld { isFnHeld.toggle(); events.append(.fn(isFnHeld)) }
            let key = codes.lazy.compactMap { code in keys.first { $0.code == code } }.first
            guard key != held else { return events }
            if let held { events.append(.up(held)) }
            if let key { events.append(.down(key)) }
            held = key
            return events
        }
    }
}
