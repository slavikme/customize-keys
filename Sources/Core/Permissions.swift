import Foundation

public enum Permission: String, CaseIterable, Sendable {
    /// Reading keys from devices.
    case inputMonitoring
    /// Sending keys and clicks, and blocking mouse buttons.
    case control
}

public enum PermissionState: String, Sendable {
    case granted, missing
    /// macOS 27.3 lets the user allow control of only some apps, which isn't enough to send keys.
    case partial
    /// Granted in System Settings, but macOS only tells a fresh launch of the app.
    case needsRelaunch
}

public struct PermissionReading: Equatable, Sendable {
    public var inputMonitoring: PermissionState
    public var control: PermissionState
    public init(inputMonitoring: PermissionState = .missing, control: PermissionState = .missing) {
        self.inputMonitoring = inputMonitoring; self.control = control
    }

    public subscript(permission: Permission) -> PermissionState {
        get { permission == .inputMonitoring ? inputMonitoring : control }
        set { if permission == .inputMonitoring { inputMonitoring = newValue } else { control = newValue } }
    }

    /// Combines this process's view with a freshly started helper's, since macOS can keep telling
    /// a running app about an old answer.
    public func merged(withFresh fresh: PermissionReading) -> PermissionReading {
        var result = self
        for permission in Permission.allCases {
            switch (self[permission], fresh[permission]) {
            case (.granted, .granted): break
            case (.granted, let other): result[permission] = other
            case (_, .granted): result[permission] = .needsRelaunch
            case (_, let other): result[permission] = other
            }
        }
        return result
    }
}

public enum PermissionChange: Equatable, Sendable { case granted(Permission), revoked(Permission) }

/// Remembers the last reading and reports only what changed.
public struct PermissionTracker: Sendable {
    public private(set) var reading: PermissionReading?
    public init() {}

    public mutating func update(_ new: PermissionReading) -> [PermissionChange] {
        defer { reading = new }
        guard let old = reading else { return [] }
        return Permission.allCases.compactMap {
            switch (old[$0], new[$0]) {
            case (let a, let b) where a == b: nil
            case (_, .granted): .granted($0)
            case (.granted, _): .revoked($0)
            default: nil
            }
        }
    }

    /// Whether the user's configuration needs this permission at all.
    public static func isNeeded(_ permission: Permission, by config: Config) -> Bool {
        switch permission {
        case .inputMonitoring: true
        case .control:
            config.configurations.contains { $0.mappings.contains { $0.action.needsControlPermission || ($0.blockOriginal && $0.key.blockableMouseButton != nil) } }
        }
    }
}
