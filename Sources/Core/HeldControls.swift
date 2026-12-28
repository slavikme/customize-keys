/// Which keys are down right now, so a drawing can show them. Kept in memory only, and never written anywhere.
public struct HeldControls: Equatable, Sendable {
    private var devices: [String: Set<KeyID>] = [:]
    public init() {}

    public mutating func down(_ key: KeyID, on device: String) { devices[device, default: []].insert(key) }

    public mutating func up(_ key: KeyID, on device: String) {
        devices[device]?.remove(key)
        if devices[device]?.isEmpty == true { devices[device] = nil }
    }

    public mutating func forget(device: String) { devices[device] = nil }
    public mutating func forgetAll() { devices = [:] }
    /// Forgets the devices for which this is true.
    public mutating func forget(where isGone: (String) -> Bool) { devices = devices.filter { !isGone($0.key) } }

    public func keys(on device: String) -> Set<KeyID> { devices[device] ?? [] }
}
