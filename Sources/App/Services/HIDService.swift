import Foundation
import IOKit
import IOKit.hid
import KeysCore

/// A physical device, made of one or more HID interfaces.
struct ConnectedDevice: Identifiable, Equatable {
    let id: String
    let hardware: HardwareID
    let kind: DeviceKind
    let transport: String?
    let location: Int?
    var vendorState: VendorState?
    var lightingFailed = false
    /// The roller's turns couldn't be kept from macOS, so it scrolls as well.
    var rollerScrolls = false

    var detectedName: String { hardware.product ?? kind.label }

    /// Turning the roller reaches the app only through some connections, such as the cable.
    var turnsRoller: Bool {
        guard let product = hardware.productID, let model = RazerProtocol.model(vendorID: hardware.vendorID, productID: product) else { return false }
        return model.rollerProductIDs.contains(product)
    }
}

/// Whether a vendor module has unlocked a device's special keys.
enum VendorState: Equatable {
    case starting, active, off, failed
}

enum KeyPhase { case down, up, tick }

/// Finds input devices and turns what they send into `KeyID`s. Nothing is stored here.
final class HIDService {
    private final class Interface {
        let info: InterfaceInfo
        /// Replaced when reopened, because one object can't change how it was opened.
        var device: IOHIDDevice
        unowned let service: HIDService
        var isOpen = false
        /// Only this app receives its input.
        var isExclusive = false
        var wasRefusedExclusive = false
        var hats: [UInt32: Int] = [:]
        var analogDown: Set<UInt32> = []
        var idleReports: [UInt32: KeyID] = [:]
        let buffer: UnsafeMutablePointer<UInt8>
        let bufferSize: Int

        init(info: InterfaceInfo, device: IOHIDDevice, service: HIDService) {
            self.info = info; self.device = device; self.service = service
            bufferSize = max(64, (IOHIDDeviceGetProperty(device, kIOHIDMaxInputReportSizeKey as CFString) as? Int ?? 0) + 1)
            buffer = .allocate(capacity: bufferSize)
        }
        isolated deinit { buffer.deallocate() }
    }

    private(set) var devices: [ConnectedDevice] = []
    var onDevicesChanged: () -> Void = {}
    /// The user changed the brightness on the device itself.
    var onBrightness: (_ device: String, UInt8) -> Void = { _, _ in }
    /// What a device's lights are really doing, whenever that becomes known.
    var onLighting: (_ device: String, LightingStatus) -> Void = { _, _ in }
    var onKey: (ConnectedDevice, KeyID, KeyPhase) -> Void = { _, _, _ in }

    private let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
    private var interfaces: [UInt64: Interface] = [:]
    private var vendors: [String: RazerSupport] = [:]
    private var refreshPending = false
    /// Last time each raw vendor report was seen, to tell a key press from background chatter.
    private var reportTimes: [KeyID: Date] = [:]

    /// The lighting the user chose for a device, or nil to leave it alone.
    var lighting: (HardwareID) -> Lighting? = { _ in nil }

    /// Where a device's lights are, if that is known.
    var keyLights: (HardwareID) -> KeyLights? = { _ in nil }

    func updateLighting() { for device in devices { vendors[device.id]?.setLighting(lighting(device.hardware), lights: keyLights(device.hardware)) } }

    /// Fn was pressed or released on a device whose Fn functions the app has to do.
    var onFn: () -> Void = {}

    /// While the user picks keys by pressing them, Fn with F11 or F12 doesn't change the brightness.
    var isListening = false

    func isFnHeld(on device: String) -> Bool { vendors[device]?.isFnHeld ?? false }

    func refreshLighting() { for vendor in vendors.values { vendor.refreshLighting() } }

    /// Vendor modes are on only while the app is acting on keys.
    var vendorsEnabled = true { didSet { if vendorsEnabled != oldValue { refresh() } } }

    func start() {
        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerSetDeviceMatching(manager, nil)
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { context, _, _, device in
            nonisolated(unsafe) let context = context, device = device
            MainActor.assumeIsolated { Unmanaged<HIDService>.fromOpaque(context!).takeUnretainedValue().attached(device) }
        }, context)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { context, _, _, device in
            nonisolated(unsafe) let context = context, device = device
            MainActor.assumeIsolated { Unmanaged<HIDService>.fromOpaque(context!).takeUnretainedValue().detached(device) }
        }, context)
        // Not opening the manager keeps this to listing devices, which needs no permission.
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
    }

    /// Puts vendor devices back to normal. Waits, because the app is about to exit.
    func stop() {
        for vendor in vendors.values { vendor.deactivateAndWait() }
    }

    // MARK: Devices

    private static func registryID(_ device: IOHIDDevice) -> UInt64 {
        var id: UInt64 = 0
        IORegistryEntryGetRegistryEntryID(IOHIDDeviceGetService(device), &id)
        return id
    }

    private func attached(_ device: IOHIDDevice) {
        func property(_ key: String) -> Any? { IOHIDDeviceGetProperty(device, key as CFString) }
        let pairs = property(kIOHIDDeviceUsagePairsKey) as? [[String: Any]] ?? []
        let usages = pairs.compactMap { pair -> InterfaceInfo.Usage? in
            guard let page = pair[kIOHIDDeviceUsagePageKey] as? Int, let usage = pair[kIOHIDDeviceUsageKey] as? Int else { return nil }
            return .init(page, usage)
        }
        let hardware = HardwareID(vendorID: property(kIOHIDVendorIDKey) as? Int, productID: property(kIOHIDProductIDKey) as? Int,
                                  product: (property(kIOHIDProductKey) as? String)?.trimmingCharacters(in: .whitespaces),
                                  serial: property(kIOHIDSerialNumberKey) as? String)
        let info = InterfaceInfo(id: Self.registryID(device), hardware: hardware, location: property(kIOHIDLocationIDKey) as? Int,
                                 transport: property(kIOHIDTransportKey) as? String, usages: usages,
                                 maxFeatureReport: property(kIOHIDMaxFeatureReportSizeKey) as? Int ?? 0)
        interfaces[info.id] = Interface(info: info, device: device, service: self)
        refreshSoon()
    }

    private func detached(_ device: IOHIDDevice) {
        guard let interface = interfaces.removeValue(forKey: Self.registryID(device)) else { return }
        close(interface)
        refreshSoon()
    }

    /// Devices announce their interfaces one at a time, so wait for the rest.
    private func refreshSoon() {
        guard !refreshPending else { return }
        refreshPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            self?.refreshPending = false
            self?.refresh()
        }
    }

    /// Rebuilds the device list and opens anything that isn't open yet.
    func refresh() {
        let groups = Dictionary(grouping: interfaces.values) { $0.info.group }.filter { $0.value.contains { $0.info.isInput } }
        for (id, vendor) in vendors where groups[id] == nil { vendor.disconnected(); vendors[id] = nil }

        devices = groups.map { id, members in
            let infos = members.map(\.info)
            let main = infos.first { $0.isInput } ?? infos[0]
            var state: VendorState?
            if let model = RazerProtocol.model(vendorID: main.hardware.vendorID, productID: main.hardware.productID),
               Capability.available.contains(.vendorDevices) {
                state = updateVendor(id, model: model, members: members)
            }
            let roller = members.first { Self.isRoller($0.info) }
            if let roller { claim(roller, state: state) }
            for member in members where !member.isOpen { open(member, supported: state != nil) }
            return ConnectedDevice(id: id, hardware: main.hardware, kind: .of(infos), transport: main.transport, location: main.location, vendorState: state,
                                   lightingFailed: vendors[id]?.lightingFailed ?? false, rollerScrolls: roller?.wasRefusedExclusive ?? false)
        }.sorted { ($0.detectedName, $0.id) < ($1.detectedName, $1.id) }
        onDevicesChanged()
    }

    private func updateVendor(_ id: String, model: RazerProtocol.Model, members: [Interface]) -> VendorState {
        guard let control = members.first(where: { $0.info.maxFeatureReport == RazerProtocol.packetSize }) else { return .failed }
        let vendor = vendors[id] ?? RazerSupport(model: model, device: control.device, onChange: { [weak self] in self?.refresh() },
                                                 onLighting: { [weak self] in self?.onLighting(id, $0) }, onBrightness: { [weak self] in self?.onBrightness(id, $0) })
        vendors[id] = vendor
        guard IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted else { return .off }
        if !control.isOpen { open(control, supported: true) }
        vendor.setActive(vendorsEnabled)
        vendor.setLighting(lighting(members[0].info.hardware), lights: keyLights(members[0].info.hardware))
        return vendor.state
    }

    /// The mode is lost when the keyboard sleeps or reconnects behind its dongle.
    func reassertVendors() { for vendor in vendors.values { vendor.reassert() } }

    // MARK: Opening

    /// Whether this is the interface on which a supported keyboard's roller turns, and nothing else a person uses.
    private static func isRoller(_ info: InterfaceInfo) -> Bool {
        guard Capability.available.contains(.vendorDevices), let model = RazerProtocol.model(vendorID: info.hardware.vendorID, productID: info.hardware.productID),
              let product = info.hardware.productID else { return false }
        return model.rollerProductIDs.contains(product) && info.isMouseOnly
    }

    /// In special mode the roller scrolls instead of changing the volume. Taking its interface for this app alone
    /// stops that, and macOS gives it back by itself if the app quits or crashes.
    private func claim(_ roller: Interface, state: VendorState?) {
        let wants = state == .active || (state == .starting && roller.isExclusive)
        if !wants { roller.wasRefusedExclusive = false }
        guard wants != roller.isExclusive, !roller.wasRefusedExclusive else { return }
        close(roller)
        guard let device = IOHIDDeviceCreate(kCFAllocatorDefault, IOHIDDeviceGetService(roller.device)) else { return }
        roller.device = device
        open(roller, supported: true, exclusive: wants)
        roller.wasRefusedExclusive = wants && !roller.isExclusive
    }

    private func open(_ interface: Interface, supported: Bool, exclusive: Bool = false) {
        let info = interface.info
        // Vendor interfaces are worth reading for special keys, except Apple's, which stream touch data.
        let isApple = info.hardware.vendorID == nil || [0, 0x5AC, 0x4C].contains(info.hardware.vendorID!)
        guard info.isInput || supported || (info.isVendorDefined && !isApple) else { return }
        guard IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted,
              IOHIDDeviceOpen(interface.device, IOOptionBits(exclusive ? kIOHIDOptionsTypeSeizeDevice : kIOHIDOptionsTypeNone)) == kIOReturnSuccess else { return }
        interface.isOpen = true
        interface.isExclusive = exclusive
        let context = Unmanaged.passUnretained(interface).toOpaque()

        let elements = IOHIDDeviceCopyMatchingElements(interface.device, nil, IOOptionBits(kIOHIDOptionsTypeNone)) as? [IOHIDElement] ?? []
        if elements.contains(where: Self.isAxis) {
            // Pointer movement arrives up to 8000 times a second. Ask macOS not to send it at all.
            let wanted = elements.filter(Self.isPressable).map { [kIOHIDElementCookieKey: Int(IOHIDElementGetCookie($0))] }
            IOHIDDeviceSetInputValueMatchingMultiple(interface.device, wanted as CFArray)
        }
        IOHIDDeviceRegisterInputValueCallback(interface.device, { context, _, _, value in
            nonisolated(unsafe) let context = context, value = value
            MainActor.assumeIsolated {
                let interface = Unmanaged<Interface>.fromOpaque(context!).takeUnretainedValue()
                interface.service.received(value, from: interface)
            }
        }, context)
        if supported || info.isVendorDefined {
            IOHIDDeviceRegisterInputReportCallback(interface.device, interface.buffer, interface.bufferSize, { context, _, _, _, id, bytes, length in
                nonisolated(unsafe) let context = context
                let report = Array(UnsafeBufferPointer(start: bytes, count: length))
                MainActor.assumeIsolated {
                    let interface = Unmanaged<Interface>.fromOpaque(context!).takeUnretainedValue()
                    interface.service.received(report, id: id, from: interface)
                }
            }, context)
        }
        IOHIDDeviceScheduleWithRunLoop(interface.device, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
    }

    private func close(_ interface: Interface) {
        guard interface.isOpen else { return }
        IOHIDDeviceUnscheduleFromRunLoop(interface.device, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        IOHIDDeviceClose(interface.device, IOOptionBits(kIOHIDOptionsTypeNone))
        interface.isOpen = false
        interface.isExclusive = false
    }

    // MARK: Reading

    private static func isAxis(_ element: IOHIDElement) -> Bool {
        IOHIDElementGetUsagePage(element) == 1 && (0x30...0x35).contains(IOHIDElementGetUsage(element))
    }

    private static let triggers: Set<UInt32> = [0xC4, 0xC5]  // Accelerator and brake: a controller's analog triggers.

    private static func isPressable(_ element: IOHIDElement) -> Bool {
        let page = IOHIDElementGetUsagePage(element), usage = IOHIDElementGetUsage(element)
        switch (page, usage) {
        case (_, 0), (_, 0xFFFF...): return false
        case (KeyID.keyboardPage, _): return (4...0xE7).contains(usage)
        case (1, 0x38), (1, 0x39), (0x0C, 0x238), (KeyID.buttonPage, _), (KeyID.consumerPage, _): return true
        case (2, _) where triggers.contains(usage): return true
        case (0x08, _): return false  // Indicator lights.
        case (0x0D, _): return [0x44, 0x45, 0x46, 0x5A].contains(usage)  // Pen buttons, not touches.
        default:
            let type = IOHIDElementGetType(element)
            guard type == kIOHIDElementTypeInput_Button || type == kIOHIDElementTypeInput_ScanCodes || type == kIOHIDElementTypeInput_Misc else { return false }
            return IOHIDElementGetLogicalMax(element) - IOHIDElementGetLogicalMin(element) == 1
        }
    }

    private func received(_ value: IOHIDValue, from interface: Interface) {
        let element = IOHIDValueGetElement(value)
        guard Self.isPressable(element), let device = devices.first(where: { $0.id == interface.info.group }) else { return }
        let page = IOHIDElementGetUsagePage(element), usage = IOHIDElementGetUsage(element)
        let number = IOHIDValueGetIntegerValue(value)

        switch (page, usage) {
        case (1, 0x38), (0x0C, 0x238):
            guard number != 0 else { return }
            if usage == 0x38, device.vendorState == .active, Self.isRoller(interface.info), let key = RazerProtocol.rollerKey(wheel: number) { return onKey(device, key, .tick) }
            onKey(device, .step(page: page, usage: usage, value: number > 0 ? 1 : -1), .tick)
        case (1, 0x39):
            let low = IOHIDElementGetLogicalMin(element), positions = IOHIDElementGetLogicalMax(element) - low + 1
            let offset = number - low
            // Four-position hats count 0 to 3; report them on the same clock face as eight-position ones.
            let position = (0..<positions).contains(offset) ? (positions == 4 ? offset * 2 : offset) : nil
            guard position != interface.hats[usage] else { return }
            if let old = interface.hats[usage] { onKey(device, .step(page: page, usage: usage, value: old), .up) }
            interface.hats[usage] = position
            if let position { onKey(device, .step(page: page, usage: usage, value: position), .down) }
        case (2, _):
            let low = IOHIDElementGetLogicalMin(element), high = IOHIDElementGetLogicalMax(element)
            let isDown = number - low > (high - low) / 2
            guard isDown != interface.analogDown.contains(usage) else { return }
            if isDown { interface.analogDown.insert(usage) } else { interface.analogDown.remove(usage) }
            onKey(device, .usage(page: page, usage: usage), isDown ? .down : .up)
        default:
            // A supported device's own pages are read by its vendor module.
            if device.vendorState != nil, page >= 0xFF00 { return }
            // Seeing a media key arrive the normal way means the device has fallen back to normal mode.
            if device.vendorState == .active, page == KeyID.consumerPage, RazerProtocol.normalModeUsages.contains(usage), number != 0 { vendors[device.id]?.reassert() }
            let key = KeyID.usage(page: page, usage: usage)
            if !isListening, isFnHeld(on: device.id), let step = RazerProtocol.brightnessChange(for: key) {
                if number != 0 { vendors[device.id]?.changeBrightness(by: step) }
                return
            }
            if IOHIDElementIsRelative(element) {
                if number != 0 { onKey(device, key, .tick) }
            } else {
                onKey(device, key, number != 0 ? .down : .up)
            }
        }
    }

    private func received(_ report: [UInt8], id: UInt32, from interface: Interface) {
        guard let device = devices.first(where: { $0.id == interface.info.group }) else { return }
        if let vendor = vendors[device.id] {
            vendor.readBrightness(report)
            for event in vendor.decode(report) {
                switch event {
                case .down(let key): onKey(device, .vendor(module: RazerProtocol.moduleID, key: key.id), .down)
                case .up(let key): onKey(device, .vendor(module: RazerProtocol.moduleID, key: key.id), .up)
                case .fn(let isDown):
                    onFn()
                    onKey(device, .vendor(module: RazerProtocol.moduleID, key: "fn"), isDown ? .down : .up)
                }
            }
            return
        }
        // Unknown protocol: treat a report that isn't all zero as a key, released by the next one.
        // IOKit includes the report number in the data when there is one.
        let payload = Array((id != 0 && report.first == UInt8(truncatingIfNeeded: id) ? report.dropFirst() : report[...]).prefix(16))
        let previous = interface.idleReports.removeValue(forKey: id)
        if let previous { onKey(device, previous, .up) }
        guard payload.contains(where: { $0 != 0 }) else { return }
        let key = KeyID.report(id: id, payload: payload)
        let isChatter = reportTimes[key].map { Date.now.timeIntervalSince($0) < 0.08 } ?? false
        reportTimes[key] = .now
        if reportTimes.count > 200 { reportTimes.removeAll() }
        guard !isChatter else { return }
        interface.idleReports[id] = key
        onKey(device, key, .down)
    }
}
