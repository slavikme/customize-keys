import Foundation

/// Tells a press, a double press and a hold apart. Time is passed in, so tests need no waiting.
public struct GestureEngine<Key: Hashable, Payload> {
    public struct Timing: Sendable {
        public var doublePress: TimeInterval = 0.28
        public var hold: TimeInterval = 0.5
        public init() {}
    }

    private enum State {
        case down(since: TimeInterval, options: [Gesture: Payload])
        case waitingForSecond(until: TimeInterval, options: [Gesture: Payload])
        /// Already acted on; ignore everything until the key is released.
        case spent
    }

    private var states: [Key: State] = [:]
    private let timing: Timing

    public init(timing: Timing = Timing()) { self.timing = timing }

    /// `options` holds what each gesture would do. A key with only a press acts at once, without delay.
    public mutating func press(_ key: Key, options: [Gesture: Payload], at time: TimeInterval) -> [Payload] {
        switch states[key] {
        case .down, .spent: return []  // Key repeat, or the same press from a second interface.
        case .waitingForSecond(let deadline, let pending):
            states[key] = .spent
            if time <= deadline { return [pending[.doublePress]].compactMap { $0 } }
            // The timer was late: finish the first press, then treat this as a new one.
            states[key] = nil
            return [pending[.press]].compactMap { $0 } + press(key, options: options, at: time)
        case nil:
            if options[.doublePress] == nil, options[.hold] == nil {
                states[key] = .spent
                return [options[.press]].compactMap { $0 }
            }
            states[key] = .down(since: time, options: options)
            return []
        }
    }

    public mutating func release(_ key: Key, at time: TimeInterval) -> [Payload] {
        guard case .down(let since, let options)? = states[key] else {
            if case .spent? = states[key] { states[key] = nil }
            return []
        }
        if let hold = options[.hold], time - since >= timing.hold {
            states[key] = nil
            return [hold]
        }
        if options[.doublePress] != nil {
            states[key] = .waitingForSecond(until: time + timing.doublePress, options: options)
            return []
        }
        states[key] = nil
        return [options[.press]].compactMap { $0 }
    }

    /// Acts on anything whose time has come.
    public mutating func advance(to time: TimeInterval) -> [Payload] {
        var fired: [Payload] = []
        for (key, state) in states {
            switch state {
            case .down(let since, let options):
                if let hold = options[.hold], time >= since + timing.hold { fired.append(hold); states[key] = .spent }
            case .waitingForSecond(let deadline, let options):
                if time >= deadline { states[key] = nil; if let press = options[.press] { fired.append(press) } }
            case .spent: break
            }
        }
        return fired
    }

    /// When `advance` next has something to do.
    public var nextDeadline: TimeInterval? {
        states.values.compactMap {
            switch $0 {
            case .down(let since, let options): options[.hold] == nil ? nil : since + timing.hold
            case .waitingForSecond(let deadline, _): deadline
            case .spent: nil
            }
        }.min()
    }

    /// Forgets keys that will never be released, such as after a device is unplugged.
    public mutating func forget(where matches: (Key) -> Bool) { states = states.filter { !matches($0.key) } }
}

extension Configuration {
    /// What each gesture on this key should do in the current app. An app-specific mapping beats a general one.
    public func options(device: String, key: KeyID, frontApp: String?) -> [Gesture: Mapping] {
        var result: [Gesture: Mapping] = [:]
        for mapping in mappings where mapping.enabled && mapping.device == device && mapping.key == key {
            let isSpecific = !mapping.onlyInApps.isEmpty
            if isSpecific, frontApp.map(mapping.onlyInApps.contains) != true { continue }
            if let current = result[mapping.gesture], !current.onlyInApps.isEmpty || !isSpecific { continue }
            result[mapping.gesture] = mapping
        }
        if result.isEmpty, case .vendor(let module, let name) = key, let former = VendorCatalog.key(module: module, id: name)?.formerID {
            return options(device: device, key: former, frontApp: frontApp)
        }
        return result
    }

    /// Keys on this device whose normal effect should be stopped in the current app.
    public func blockedKeys(device: String, frontApp: String?) -> Set<KeyID> {
        Set(mappings.filter {
            $0.enabled && $0.device == device && $0.blockOriginal && ($0.onlyInApps.isEmpty || frontApp.map($0.onlyInApps.contains) == true)
        }.map(\.key))
    }
}
