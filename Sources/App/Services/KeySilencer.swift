import AppKit
import Carbon.HIToolbox
import KeysCore

/// Keeps every key press from macOS and other apps while the user picks keys by pressing them.
/// An event tap instead of `KeyBlocker`, so these keys can't stay dead: macOS removes it if the app quits, and turns it off if the app hangs.
/// Needs permission to control the Mac.
final class KeySilencer {
    private static let mediaKeys = CGEventType(rawValue: UInt32(NX_SYSDEFINED))!
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var keys = SilencedKeys()
    /// Called when Escape goes down, again while it repeats, and when it comes up. Works for every keyboard, even one the app can't read.
    var escape: (_ isDown: Bool) -> Void = { _ in }

    private static func keysDown() -> SilencedKeys { SilencedKeys(downBefore: Set((0..<128).filter { CGEventSource.keyState(.hidSystemState, key: CGKeyCode($0)) })) }

    var isOn: Bool { tap != nil }

    func start() {
        guard tap == nil, Capability.available.contains(.eventPosting) else { return }
        keys = Self.keysDown()
        let mask = [CGEventType.keyDown, .keyUp, .flagsChanged, Self.mediaKeys].reduce(CGEventMask(0)) { $0 | 1 << $1.rawValue }
        // Before macOS's own shortcuts, such as F11 for the desktop.
        tap = CGEvent.tapCreate(tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask, callback: { _, type, event, context in
            // On the main run loop, so this stops too if the app hangs.
            nonisolated(unsafe) let event = event, context = context
            let isSwallowed = MainActor.assumeIsolated { Unmanaged<KeySilencer>.fromOpaque(context!).takeUnretainedValue().swallows(type, event) }
            return isSwallowed ? nil : Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque())
        guard let tap else { return }
        source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    func stop() {
        guard let tap else { return }
        CGEvent.tapEnable(tap: tap, enable: false)
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        CFMachPortInvalidate(tap)
        self.tap = nil; source = nil
    }

    private func swallows(_ type: CGEventType, _ event: CGEvent) -> Bool {
        let code = Int(event.getIntegerValueField(.keyboardEventKeycode))
        if code == kVK_Escape, type == .keyDown || type == .keyUp { escape(type == .keyDown) }
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            // Keys pressed meanwhile reached macOS, so their release has to as well.
            keys = Self.keysDown()
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        case .keyDown: return keys.swallows(code, .down)
        case .keyUp: return keys.swallows(code, .up)
        case .flagsChanged: return keys.swallows(code, .modifier)
        // Media keys. Other events of this type aren't about keys.
        case Self.mediaKeys: return NSEvent(cgEvent: event)?.subtype == .screenChanged
        default: return false
        }
    }
}
