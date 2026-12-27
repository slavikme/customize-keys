import Foundation

public enum Gesture: String, CaseIterable, Sendable {
    case press, doublePress, hold

    public var label: String {
        switch self {
        case .press: "Press"
        case .doublePress: "Double press"
        case .hold: "Hold"
        }
    }
}

public struct Mapping: Hashable, Sendable, Identifiable {
    public var id: String
    public var device: String
    public var key: KeyID
    public var name: String
    public var gesture: Gesture = .press
    public var action: KeyAction
    /// The user's own words. Nil means the description is generated from the action.
    public var summary: String?
    /// Stops the key's normal effect, where macOS allows that.
    public var blockOriginal: Bool
    /// Bundle identifiers. Empty means everywhere.
    public var onlyInApps: [String] = []
    public var enabled = true

    public init(id: String, device: String, key: KeyID, name: String, gesture: Gesture = .press, action: KeyAction,
                summary: String? = nil, blockOriginal: Bool = false, onlyInApps: [String] = [], enabled: Bool = true) {
        self.id = id; self.device = device; self.key = key; self.name = name; self.gesture = gesture
        self.action = action; self.summary = summary; self.blockOriginal = blockOriginal
        self.onlyInApps = onlyInApps; self.enabled = enabled
    }
}

public struct Configuration: Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var summary: String?
    public var mappings: [Mapping]

    public init(id: String, name: String, summary: String? = nil, mappings: [Mapping] = []) {
        self.id = id; self.name = name; self.summary = summary; self.mappings = mappings
    }
}

/// How a saved device is recognised. Every field given must match.
public struct DeviceMatch: Hashable, Sendable {
    public var vendorID: Int?
    /// Several, because one keyboard can have different IDs by cable and by dongle.
    public var productIDs: [Int]
    public var product: String?
    public var serial: String?

    public init(vendorID: Int? = nil, productIDs: [Int] = [], product: String? = nil, serial: String? = nil) {
        self.vendorID = vendorID; self.productIDs = productIDs; self.product = product; self.serial = serial
    }

    public var isEmpty: Bool { vendorID == nil && productIDs.isEmpty && product == nil && serial == nil }

    public func matches(_ hardware: HardwareID) -> Bool {
        !isEmpty
            && (vendorID == nil || vendorID == hardware.vendorID)
            && (productIDs.isEmpty || hardware.productID.map(productIDs.contains) == true)
            && (product == nil || product == hardware.product)
            && (serial == nil || serial == hardware.serial)
    }
}

/// What a connected device says about itself.
public struct HardwareID: Hashable, Sendable {
    public var vendorID: Int?
    public var productID: Int?
    public var product: String?
    public var serial: String?

    public init(vendorID: Int? = nil, productID: Int? = nil, product: String? = nil, serial: String? = nil) {
        self.vendorID = vendorID; self.productID = productID; self.product = product; self.serial = serial
    }

    /// The match to save when the user first customizes this device. `hasTwin` adds the serial
    /// number, which is only needed to tell two identical devices apart.
    public func match(hasTwin: Bool = false) -> DeviceMatch {
        let serial = hasTwin ? serial : nil
        if let model = RazerProtocol.model(vendorID: vendorID, productID: productID) {
            return DeviceMatch(vendorID: vendorID, productIDs: model.productIDs, serial: serial)
        }
        if let vendorID, vendorID != 0, let productID, productID != 0 {
            return DeviceMatch(vendorID: vendorID, productIDs: [productID], serial: serial)
        }
        return DeviceMatch(product: product, serial: serial)
    }
}

public struct SavedDevice: Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var match: DeviceMatch
    /// Nil leaves the device's own lighting alone.
    public var lighting: Lighting?
    /// Which printed version the user has. Nil means the first one its device file lists.
    public var layout: String?

    public init(id: String, name: String, match: DeviceMatch, lighting: Lighting? = nil, layout: String? = nil) {
        self.id = id; self.name = name; self.match = match; self.lighting = lighting; self.layout = layout
    }
}

public struct AppSettings: Hashable, Sendable {
    public var paused = false
    public var onboardingCompleted = false
    public var notifications = true
    public init() {}
}

public struct Config: Hashable, Sendable {
    public static let currentVersion = 1
    public var settings = AppSettings()
    public var activeConfiguration: String
    public var devices: [SavedDevice]
    public var configurations: [Configuration]

    public init(activeConfiguration: String = "everyday", devices: [SavedDevice] = [],
                configurations: [Configuration] = [Configuration(id: "everyday", name: "Everyday")]) {
        self.activeConfiguration = activeConfiguration; self.devices = devices; self.configurations = configurations
    }

    public var active: Configuration? { configurations.first { $0.id == activeConfiguration } }

    public func device(for hardware: HardwareID) -> SavedDevice? {
        // A serial-specific entry wins over a general one for the same model.
        devices.first { $0.match.serial != nil && $0.match.matches(hardware) } ?? devices.first { $0.match.matches(hardware) }
    }
}
