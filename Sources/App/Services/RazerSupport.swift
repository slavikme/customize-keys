import Foundation
import IOKit.hid
import KeysCore

enum LightingStatus: Equatable {
    case reading, known(CurrentLighting), unreadable
}

/// Switches one supported Razer keyboard between normal mode and the mode in which its special keys report,
/// and sets its lighting.
/// The only code in the app that sends anything to a device.
final class RazerSupport {
    private(set) var state = VendorState.off
    private let model: RazerProtocol.Model
    private let link: Link
    private var decoder = RazerProtocol.Decoder()
    private(set) var isFnHeld = false
    private var wanted = false
    private var lastReassert = Date.distantPast
    private var lighting: Lighting?
    private var keyLights: KeyLights?
    private var lightingJob: DispatchWorkItem?
    private(set) var lightingFailed = false
    /// What the keyboard's lights are really doing.
    private(set) var lightingStatus = LightingStatus.reading { didSet { if lightingStatus != oldValue { onLighting(lightingStatus) } } }
    private var hasStartedLighting = false, isSyncing = false, lightingGeneration = 0
    /// Until then, a brightness report may be the echo of this app's own change.
    private var ignoresBrightnessUntil = Date.distantPast
    private let onChange: () -> Void
    private let onLighting: (LightingStatus) -> Void
    /// The user changed the brightness on the keyboard itself.
    private let onBrightness: (UInt8) -> Void

    /// Each command takes about 60 ms, so they run in order away from the main thread.
    private nonisolated final class Link: @unchecked Sendable {
        let device: IOHIDDevice
        let queue = DispatchQueue(label: "razer")
        init(_ device: IOHIDDevice) { self.device = device }

        /// `DispatchWorkItem` takes any closure, even one tied to the main thread, which then crashes on `queue`.
        /// `@Sendable` here makes sure the work isn't tied to it.
        func schedule(after delay: TimeInterval, _ work: @escaping @Sendable () -> Void) -> DispatchWorkItem {
            let job = DispatchWorkItem(block: work)
            queue.asyncAfter(deadline: .now() + delay, execute: job)
            return job
        }

        func send(_ packet: [UInt8]) -> Bool { exchange(packet).map(RazerProtocol.succeeded) ?? false }

        private func exchange(_ packet: [UInt8]) -> [UInt8]? {
            guard IOHIDDeviceSetReport(device, kIOHIDReportTypeFeature, 0, packet, packet.count) == kIOReturnSuccess else { return nil }
            usleep(60_000)
            var response = [UInt8](repeating: 0, count: RazerProtocol.packetSize)
            var length = response.count
            return IOHIDDeviceGetReport(device, kIOHIDReportTypeFeature, 0, &response, &length) == kIOReturnSuccess ? response : nil
        }

        private func ask(_ packet: [UInt8]) -> ArraySlice<UInt8>? { exchange(packet).flatMap { RazerProtocol.answer(to: packet, in: $0) } }

        func readLighting(transactionID: UInt8) -> CurrentLighting? {
            let queries = RazerProtocol.lightingQueries(transactionID: transactionID)
            guard let brightness = ask(queries.brightness) else { return nil }
            return RazerProtocol.currentLighting(brightness: brightness, effect: ask(queries.effect))
        }

        /// Whether single keys were last given colours. Used only on `queue`.
        private var showsKeyColors = false

        /// Writes only what differs, because this goes into the keyboard's own memory, which wears.
        /// Colours for single keys don't, so they are always sent.
        func apply(_ lighting: Lighting, lights: KeyLights?, model: RazerProtocol.Model) -> Bool {
            for step in RazerProtocol.lightingSteps(lighting, transactionID: model.transactionID) {
                let isAlreadySet = step.checks.allSatisfy { ask($0.query)?.starts(with: $0.expected) == true }
                if !isAlreadySet || (showsKeyColors && lighting.keys.isEmpty), ask(step.packet) == nil { return false }
            }
            let packets = RazerProtocol.keyColorPackets(lighting, lights: lights, transactionID: model.transactionID)
            guard packets.allSatisfy({ ask($0) != nil }) else { return false }
            if lighting.on { showsKeyColors = !packets.isEmpty }
            return true
        }
    }

    init(model: RazerProtocol.Model, device: IOHIDDevice, onChange: @escaping () -> Void, onLighting: @escaping (LightingStatus) -> Void, onBrightness: @escaping (UInt8) -> Void) {
        self.model = model; link = Link(device); self.onChange = onChange; self.onLighting = onLighting; self.onBrightness = onBrightness
    }

    func decode(_ report: [UInt8]) -> [RazerProtocol.Decoder.Event] {
        guard state == .active else { return [] }
        let events = decoder.decode(report)
        for case .fn(let isDown) in events { isFnHeld = isDown }
        return events
    }

    private func forgetHeldKeys() {
        decoder = RazerProtocol.Decoder()
        isFnHeld = false
    }

    func setActive(_ active: Bool) {
        guard active != wanted else { return }
        wanted = active
        forgetHeldKeys()
        if active { activate(attempt: 1, delay: 0.5) } else {
            state = .off
            let link = link, packet = RazerProtocol.deviceModePacket(driver: false, transactionID: model.transactionID)
            link.queue.async { _ = link.send(packet) }
        }
    }

    /// The keyboard needs a moment after connecting, and sometimes misses the first command.
    private func activate(attempt: Int, delay: TimeInterval) {
        state = .starting
        forgetHeldKeys()
        let link = link, packet = RazerProtocol.deviceModePacket(driver: true, transactionID: model.transactionID)
        link.queue.asyncAfter(deadline: .now() + delay) {
            let worked = link.send(packet)
            Task { @MainActor in
                guard self.wanted else { return }
                if !worked, attempt < 4 { return self.activate(attempt: attempt + 1, delay: Double(attempt)) }
                self.state = worked ? .active : .failed
                self.syncLighting(delay: 0)
                self.onChange()
            }
        }
    }

    func reassert() {
        guard state != .starting, Date.now.timeIntervalSince(lastReassert) > 2 else { return }
        lastReassert = .now
        if wanted { activate(attempt: 1, delay: 0.1) } else { syncLighting(delay: 0.1) }
    }

    // MARK: Lighting

    /// Nil only reads the lighting and leaves it as it is.
    func setLighting(_ new: Lighting?, lights: KeyLights?) {
        let new = new?.limited(to: lights), hasMoved = lights != keyLights && new?.keys.isEmpty == false
        keyLights = lights
        guard new != lighting || hasMoved || !hasStartedLighting else { return }
        lighting = new
        if let new, case .known(let now) = lightingStatus { lightingStatus = .known(now.applying(new)) }
        // Turning the special keys on comes first, and does this when it finishes.
        if state != .starting { syncLighting(delay: hasStartedLighting ? 0 : 0.5) }
    }

    /// Looks again, in case the keyboard's own controls changed something without saying so.
    func refreshLighting() {
        guard state != .starting, !isSyncing else { return }
        syncLighting(delay: 0, onlyReads: true)
    }

    /// Applies the user's choice, if there is one, then reads what the keyboard really has.
    private func syncLighting(attempt: Int = 1, delay: TimeInterval, onlyReads: Bool = false) {
        lightingJob?.cancel()
        lightingGeneration += 1
        let generation = lightingGeneration
        hasStartedLighting = true
        isSyncing = true
        let link = link, model = model, lights = keyLights, chosen = lighting, wanted = onlyReads ? nil : lighting
        // A change that this replaces may still echo for a moment.
        ignoresBrightnessUntil = wanted != nil ? .distantFuture : min(ignoresBrightnessUntil, .now + 1)
        lightingJob = link.schedule(after: delay) {
            let worked = wanted.map { link.apply($0, lights: lights, model: model) } ?? true
            let now = link.readLighting(transactionID: model.transactionID)
            Task { @MainActor in
                guard generation == self.lightingGeneration else { return }
                if !worked || now == nil, attempt < 4 { return self.syncLighting(attempt: attempt + 1, delay: Double(attempt), onlyReads: onlyReads) }
                self.isSyncing = false
                if wanted != nil { self.ignoresBrightnessUntil = .now + 1 }
                self.lightingStatus = now.map(LightingStatus.known) ?? .unreadable
                if onlyReads, let now, let chosen, chosen.differsOnlyInBrightness(from: now) { self.onBrightness(now.level) }
                if !onlyReads, self.lightingFailed == worked { self.lightingFailed = !worked; self.onChange() }
            }
        }
    }

    /// Does what the keyboard's own brightness keys do in normal mode.
    func changeBrightness(by step: Int) {
        guard case .known(let now) = lightingStatus, !isSyncing else { return }
        let level = Lighting.level(now.level, changedBy: step), link = link
        guard level != now.level else { return }
        ignoresBrightnessUntil = .now + 1
        lightingStatus = .known(CurrentLighting(level: level, color: now.color, showsKeyColors: now.showsKeyColors))
        let packet = RazerProtocol.brightnessPacket(level: level, transactionID: model.transactionID)
        link.queue.async { _ = link.send(packet) }
        onBrightness(level)
    }

    /// Follows the keyboard's own brightness controls.
    func readBrightness(_ report: [UInt8]) {
        guard let level = RazerProtocol.reportedBrightness(report), Date.now > ignoresBrightnessUntil else { return }
        if case .known(let now) = lightingStatus { lightingStatus = .known(CurrentLighting(level: level, color: now.color, showsKeyColors: now.showsKeyColors)) } else { refreshLighting() }
        onBrightness(level)
    }

    func disconnected() { wanted = false; state = .off; forgetHeldKeys(); lighting = nil; lightingJob?.cancel(); lightingGeneration += 1 }

    func deactivateAndWait() {
        guard wanted else { return }
        wanted = false
        state = .off
        let link = link, packet = RazerProtocol.deviceModePacket(driver: false, transactionID: model.transactionID)
        link.queue.sync { _ = link.send(packet) }
    }
}
