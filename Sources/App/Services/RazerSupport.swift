import Foundation
import IOKit.hid
import KeysCore

/// Switches one supported Razer keyboard between normal mode and the mode in which its special keys report.
/// The only code in the app that sends anything to a device.
final class RazerSupport {
    private(set) var state = VendorState.off
    private let model: RazerProtocol.Model
    private let link: Link
    private var decoder = RazerProtocol.Decoder()
    private var wanted = false
    private var lastReassert = Date.distantPast
    private let onChange: () -> Void

    /// Each command takes about 60 ms, so they run in order away from the main thread.
    private nonisolated final class Link: @unchecked Sendable {
        let device: IOHIDDevice
        let queue = DispatchQueue(label: "razer")
        init(_ device: IOHIDDevice) { self.device = device }

        func send(_ packet: [UInt8]) -> Bool {
            guard IOHIDDeviceSetReport(device, kIOHIDReportTypeFeature, 0, packet, packet.count) == kIOReturnSuccess else { return false }
            usleep(60_000)
            var response = [UInt8](repeating: 0, count: RazerProtocol.packetSize)
            var length = response.count
            return IOHIDDeviceGetReport(device, kIOHIDReportTypeFeature, 0, &response, &length) == kIOReturnSuccess
                && RazerProtocol.succeeded(response)
        }
    }

    init(model: RazerProtocol.Model, device: IOHIDDevice, onChange: @escaping () -> Void) {
        self.model = model; link = Link(device); self.onChange = onChange
    }

    func decode(_ report: [UInt8]) -> [RazerProtocol.Decoder.Event] { state == .active ? decoder.decode(report) : [] }

    func setActive(_ active: Bool) {
        guard active != wanted else { return }
        wanted = active
        if active { activate(attempt: 1, delay: 0.5) } else {
            state = .off
            let link = link, packet = RazerProtocol.deviceModePacket(driver: false, transactionID: model.transactionID)
            link.queue.async { _ = link.send(packet) }
        }
    }

    /// The keyboard needs a moment after connecting, and sometimes misses the first command.
    private func activate(attempt: Int, delay: TimeInterval) {
        state = .starting
        let link = link, packet = RazerProtocol.deviceModePacket(driver: true, transactionID: model.transactionID)
        link.queue.asyncAfter(deadline: .now() + delay) {
            let worked = link.send(packet)
            Task { @MainActor in
                guard self.wanted else { return }
                if !worked, attempt < 4 { return self.activate(attempt: attempt + 1, delay: Double(attempt)) }
                self.state = worked ? .active : .failed
                self.onChange()
            }
        }
    }

    func reassert() {
        guard wanted, state != .starting, Date.now.timeIntervalSince(lastReassert) > 2 else { return }
        lastReassert = .now
        activate(attempt: 1, delay: 0.1)
    }

    func disconnected() { wanted = false; state = .off }

    func deactivateAndWait() {
        guard wanted else { return }
        wanted = false
        state = .off
        let link = link, packet = RazerProtocol.deviceModePacket(driver: false, transactionID: model.transactionID)
        link.queue.sync { _ = link.send(packet) }
    }
}
