import Foundation
import IOKit.hid
import KeysCore

/// Switches one supported Razer keyboard between normal mode and the mode in which its special keys report,
/// and sets its lighting.
/// The only code in the app that sends anything to a device.
final class RazerSupport {
    private(set) var state = VendorState.off
    private let model: RazerProtocol.Model
    private let link: Link
    private var decoder = RazerProtocol.Decoder()
    private var wanted = false
    private var lastReassert = Date.distantPast
    private var lighting: Lighting?
    private var lightingJob: DispatchWorkItem?
    private(set) var lightingFailed = false
    /// Until then, a brightness report may be the echo of this app's own change.
    private var ignoresBrightnessUntil = Date.distantPast
    private let onChange: () -> Void

    /// Each command takes about 60 ms, so they run in order away from the main thread.
    private nonisolated final class Link: @unchecked Sendable {
        let device: IOHIDDevice
        let queue = DispatchQueue(label: "razer")
        init(_ device: IOHIDDevice) { self.device = device }

        func send(_ packet: [UInt8]) -> Bool { exchange(packet).map(RazerProtocol.succeeded) ?? false }

        private func exchange(_ packet: [UInt8]) -> [UInt8]? {
            guard IOHIDDeviceSetReport(device, kIOHIDReportTypeFeature, 0, packet, packet.count) == kIOReturnSuccess else { return nil }
            usleep(60_000)
            var response = [UInt8](repeating: 0, count: RazerProtocol.packetSize)
            var length = response.count
            return IOHIDDeviceGetReport(device, kIOHIDReportTypeFeature, 0, &response, &length) == kIOReturnSuccess ? response : nil
        }

        private func ask(_ packet: [UInt8]) -> ArraySlice<UInt8>? { exchange(packet).flatMap { RazerProtocol.answer(to: packet, in: $0) } }

        /// Writes only if something differs, because this goes into the keyboard's own memory, which wears.
        func apply(_ lighting: Lighting, transactionID: UInt8) -> Bool {
            let isAlreadySet = RazerProtocol.lightingChecks(lighting, transactionID: transactionID).allSatisfy { check in
                ask(check.query)?.starts(with: check.expected) == true
            }
            return isAlreadySet || RazerProtocol.lightingPackets(lighting, transactionID: transactionID).allSatisfy { ask($0) != nil }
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
                self.applyLighting(delay: 0)
                self.onChange()
            }
        }
    }

    func reassert() {
        guard state != .starting, Date.now.timeIntervalSince(lastReassert) > 2 else { return }
        lastReassert = .now
        if wanted { activate(attempt: 1, delay: 0.1) } else { applyLighting(delay: 0.1) }
    }

    /// Nil leaves the lighting as it is.
    func setLighting(_ new: Lighting?) {
        guard new != lighting else { return }
        let isFirst = lighting == nil
        lighting = new
        // Turning the special keys on comes first, and applies the lighting when it finishes.
        if state != .starting || new == nil { applyLighting(delay: isFirst ? 0.5 : 0) }
    }

    private func applyLighting(attempt: Int = 1, delay: TimeInterval) {
        lightingJob?.cancel()
        guard let lighting else { return lightingFinished(true) }
        ignoresBrightnessUntil = .distantFuture
        let link = link, transactionID = model.transactionID
        let job = DispatchWorkItem {
            let worked = link.apply(lighting, transactionID: transactionID)
            Task { @MainActor in
                guard lighting == self.lighting else { return }
                if !worked, attempt < 4 { return self.applyLighting(attempt: attempt + 1, delay: Double(attempt)) }
                self.lightingFinished(worked)
            }
        }
        lightingJob = job
        link.queue.asyncAfter(deadline: .now() + delay, execute: job)
    }

    /// The brightness the user just chose on the keyboard, if this report says so.
    func chosenBrightness(_ report: [UInt8]) -> UInt8? {
        lighting != nil && Date.now > ignoresBrightnessUntil ? RazerProtocol.reportedBrightness(report) : nil
    }

    private func lightingFinished(_ worked: Bool) {
        ignoresBrightnessUntil = .now + 1
        guard lightingFailed == worked else { return }
        lightingFailed = !worked
        onChange()
    }

    func disconnected() { wanted = false; state = .off; lighting = nil; lightingJob?.cancel() }

    func deactivateAndWait() {
        guard wanted else { return }
        wanted = false
        state = .off
        let link = link, packet = RazerProtocol.deviceModePacket(driver: false, transactionID: model.transactionID)
        link.queue.sync { _ = link.send(packet) }
    }
}
