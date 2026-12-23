import Foundation

/// A key that only a vendor module can report.
public struct VendorKey: Hashable, Sendable {
    public let id: String
    public let label: String
    public let code: UInt8
    /// What the key did before the device was switched into its special mode.
    public let nativeMedia: MediaCommand?

    init(_ id: String, _ label: String, _ code: UInt8, native: MediaCommand? = nil) {
        self.id = id; self.label = label; self.code = code; nativeMedia = native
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
    }

    public static let models = [
        Model(name: "BlackWidow V4 Low-Profile HyperSpeed", productIDs: [0x02CC, 0x02C9], transactionID: 0x1F),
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
    ]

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
