import AppKit
import IOKit.hidsystem
import KeysCore

/// Stops chosen keys on chosen devices from reaching macOS, using the per-device `UserKeyMapping` property
/// (Apple Technical Note TN2450). Needs no permission. macOS forgets it when the device is unplugged or the Mac restarts.
final class KeyBlocker {
    private static let property = "UserKeyMapping" as CFString
    private static let source = "HIDKeyboardModifierMappingSrc", destination = "HIDKeyboardModifierMappingDst"

    private struct Place: Hashable { var vendor: Int, product: Int, location: Int }
    /// What was blocked and what it replaced. Kept on disk so a crash can't leave keys dead.
    private var ours: [Place: [UInt64: UInt64?]] = [:]
    private let file: URL
    private let client = IOHIDEventSystemClientCreateSimpleClient(kCFAllocatorDefault)

    init(folder: URL) {
        file = folder.appending(path: "blocked-keys.json")
        load()
    }

    /// Makes exactly these keys blocked on each device, and restores all others blocked earlier.
    func apply(_ wanted: [(device: ConnectedDevice, keys: Set<KeyID>)]) {
        guard Capability.available.contains(.keyBlocking) else { return }
        var requests: [Place: Set<UInt64>] = [:]
        for (device, keys) in wanted {
            requests[Self.place(device.hardware.vendorID, device.hardware.productID, device.location), default: []].formUnion(keys.compactMap(KeyBlocking.code))
        }
        guard !requests.values.allSatisfy(\.isEmpty) || !ours.isEmpty else { return }
        var updated: [Place: [UInt64: UInt64?]] = [:]
        let services = IOHIDEventSystemClientCopyServices(client) as? [IOHIDServiceClient] ?? []
        for service in services where IOHIDServiceClientConformsTo(service, 1, 6) != 0 || IOHIDServiceClientConformsTo(service, 0x0C, 1) != 0 {
            func number(_ key: String) -> Int? { IOHIDServiceClientCopyProperty(service, key as CFString) as? Int }
            let place = Self.place(number(kIOHIDVendorIDKey), number(kIOHIDProductIDKey), number(kIOHIDLocationIDKey))
            var codes = requests[place] ?? []
            guard !codes.isEmpty || ours[place] != nil else { continue }
            let aliases = KeyBlocking.functionKeyAliases(IOHIDServiceClientCopyProperty(service, "FnFunctionUsageMap" as CFString) as? String)
            codes.formUnion(codes.compactMap { aliases[$0] })

            let current = (IOHIDServiceClientCopyProperty(service, Self.property) as? [[String: UInt64]] ?? []).compactMap { entry -> KeyBlocking.Entry? in
                guard let from = entry[Self.source], let to = entry[Self.destination] else { return nil }
                return .init(source: from, destination: to)
            }
            let result = KeyBlocking.apply(current: current, ours: ours[place] ?? [:], wanted: codes)
            if result.entries != current {
                let value = result.entries.map { [Self.source: $0.source, Self.destination: $0.destination] }
                _ = IOHIDServiceClientSetProperty(service, Self.property, value as CFArray)
            }
            // A keyboard can have several services in one place. Remember originals from any of them.
            updated[place, default: [:]].merge(result.ours) { $0 ?? $1 }
        }
        updated = updated.filter { !$0.value.isEmpty }
        if updated != ours { ours = updated; save() }
    }

    private static func place(_ vendor: Int?, _ product: Int?, _ location: Int?) -> Place {
        Place(vendor: vendor ?? 0, product: product ?? 0, location: location ?? 0)
    }

    private func save() {
        guard !ours.isEmpty else { try? FileManager.default.removeItem(at: file); return }
        let items: [JSONValue] = ours.flatMap { place, keys in
            keys.map { key, previous in
                .fields([("vendor", .number(Double(place.vendor))), ("product", .number(Double(place.product))), ("location", .number(Double(place.location))),
                         ("key", .number(Double(key))), ("previous", previous.map { .number(Double($0)) })])
            }
        }
        try? ConfigStore.secureWrite(JSONValue.array(items).serialized(), to: file)
    }

    private func load() {
        guard let text = try? String(contentsOf: file, encoding: .utf8), case .array(let items)? = try? JSONValue.parse(text) else { return }
        for item in items {
            func number(_ key: String) -> Double? { if case .number(let value)? = item[key], value >= 0, value < 1e15 { value } else { nil } }
            guard let vendor = number("vendor"), let product = number("product"), let location = number("location"), let key = number("key") else { continue }
            ours[Place(vendor: Int(vendor), product: Int(product), location: Int(location)), default: [:]].updateValue(number("previous").map { UInt64($0) }, forKey: UInt64(key))
        }
    }
}

/// Swallows extra mouse buttons with an event tap, which needs permission to control the Mac.
/// Mouse events don't say which mouse they came from, so each is paired with the HID press that caused it.
nonisolated final class MouseButtonBlocker: @unchecked Sendable {
    /// Marks clicks this app makes itself.
    static let ownEvent: Int64 = 0x434B_4559

    private let condition = NSCondition()
    private var buttons: Set<Int> = []
    private var presses: [Int: Date] = [:]
    private var swallowed: Set<Int> = []
    private var tap: CFMachPort?

    var isRunning: Bool { condition.withLock { tap != nil } }

    /// Call for every press of a button that should be blocked.
    func pressed(_ button: Int) { condition.withLock { presses[button] = .now; condition.broadcast() } }

    func setButtons(_ new: Set<Int>) {
        condition.withLock { buttons = new }
        guard !new.isEmpty, !isRunning else { return }
        let events: [CGEventType] = [.otherMouseDown, .otherMouseUp, .otherMouseDragged]
        let mask = events.reduce(CGEventMask(0)) { $0 | 1 << $1.rawValue }
        let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask, callback: { _, type, event, context in
            Unmanaged<MouseButtonBlocker>.fromOpaque(context!).takeUnretainedValue().handle(type, event) ? nil : Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque())
        guard let port else { return }  // Not permitted yet. Tried again when that changes.
        condition.withLock { tap = port }
        nonisolated(unsafe) let source = port
        Thread.detachNewThread {
            CFRunLoopAddSource(CFRunLoopGetCurrent(), CFMachPortCreateRunLoopSource(nil, source, 0), .commonModes)
            CGEvent.tapEnable(tap: source, enable: true)
            CFRunLoopRun()
        }
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        condition.withLock {
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
                return false
            }
            let button = Int(event.getIntegerValueField(.mouseEventButtonNumber))
            guard event.getIntegerValueField(.eventSourceUserData) != Self.ownEvent else { return false }
            switch type {
            case .otherMouseDown:
                guard buttons.contains(button) else { return false }
                // The HID press usually arrives first. Give it a moment if it hasn't.
                let deadline = Date.now.addingTimeInterval(0.02)
                while !isRecent(button), condition.wait(until: deadline) {}
                guard isRecent(button) else { return false }
                presses[button] = nil
                swallowed.insert(button)
                return true
            case .otherMouseUp: return swallowed.remove(button) != nil
            default: return swallowed.contains(button)
            }
        }
    }

    private func isRecent(_ button: Int) -> Bool { presses[button].map { Date.now.timeIntervalSince($0) < 0.15 } ?? false }
}
