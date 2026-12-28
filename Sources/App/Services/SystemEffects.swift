import AppKit
import AudioToolbox
import CoreAudio
import KeysCore

/// Carries out actions for real.
final class SystemEffects: ActionEffects {
    var onSwitchConfiguration: (String) throws -> Void = { _ in }
    var onMessage: (String, String) -> Void = { _, _ in }

    // MARK: Opening

    static func sessionState() -> SessionState {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return .away }
        if session["CGSSessionScreenIsLocked"] as? Bool == true { return .locked }
        return session[kCGSessionOnConsoleKey as String] as? Bool == false ? .away : .active
    }

    static func appURL(_ app: String) -> URL? {
        if app.contains("/") {
            let path = (app as NSString).expandingTildeInPath
            return FileManager.default.fileExists(atPath: path) ? URL(filePath: path) : nil
        }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: app)
    }

    func openApp(_ app: String, hideIfActive: Bool) async throws {
        guard let url = Self.appURL(app) else { throw ActionFailure("The app “\(KeyAction.plainAppName(app))” isn't installed") }
        if hideIfActive, let front = NSWorkspace.shared.frontmostApplication, front.bundleURL?.standardizedFileURL == url.standardizedFileURL {
            front.hide()
            return
        }
        _ = try await NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }

    func openFile(_ path: String) async throws {
        let full = (path as NSString).expandingTildeInPath
        guard FileManager.default.fileExists(atPath: full) else { throw ActionFailure("“\((path as NSString).lastPathComponent)” can't be found") }
        guard NSWorkspace.shared.open(URL(filePath: full)) else { throw ActionFailure("No app could open “\((path as NSString).lastPathComponent)”") }
    }

    func openURL(_ url: String) async throws {
        guard let address = URL(string: url), NSWorkspace.shared.open(address) else { throw ActionFailure("No app could open this address") }
    }

    // MARK: Keys and clicks

    private static func flags(_ modifiers: Modifiers) -> CGEventFlags {
        var flags = CGEventFlags()
        if modifiers.contains(.command) { flags.insert(.maskCommand) }
        if modifiers.contains(.shift) { flags.insert(.maskShift) }
        if modifiers.contains(.option) { flags.insert(.maskAlternate) }
        if modifiers.contains(.control) { flags.insert(.maskControl) }
        if modifiers.contains(.function) { flags.insert(.maskSecondaryFn) }
        return flags
    }

    /// The Mac can lock halfway through a text or shortcut, and the rest must not reach the lock screen.
    /// Releases always go through, so nothing is left held down.
    private func post(_ event: CGEvent?, isRelease: Bool = false, allowsLocked: Bool = false) throws {
        guard isRelease || allowsLocked || Self.sessionState() == .active else { throw CancellationError() }
        guard let event else { throw ActionFailure("macOS couldn't create the key press") }
        event.setIntegerValueField(.eventSourceUserData, value: MouseButtonBlocker.ownEvent)
        event.post(tap: .cghidEventTap)
    }

    private func strike(_ code: UInt16, flags: CGEventFlags) async throws {
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: CGEventSource(stateID: .hidSystemState), virtualKey: code, keyDown: down)
            event?.flags = flags
            try post(event, isRelease: !down)
            try await wait(0.01)
        }
    }

    func press(_ combo: KeyCombo) async throws { try await strike(combo.keyCode, flags: Self.flags(combo.modifiers)) }

    func tap(_ modifier: ModifierKey, times: Int) async throws {
        // Real modifier keys also say which side they are on, and some apps check.
        let side: [ModifierKey: UInt64] = [.control: 0x1, .shift: 0x2, .command: 0x8, .rightCommand: 0x10, .option: 0x20, .rightOption: 0x40]
        let held = CGEventFlags(rawValue: Self.flags(modifier.modifier).rawValue | (side[modifier] ?? 0))
        for _ in 0..<times {
            for down in [true, false] {
                let event = CGEvent(keyboardEventSource: CGEventSource(stateID: .hidSystemState), virtualKey: modifier.keyCode, keyDown: down)
                // A modifier on its own is a change of flags, not a key press.
                event?.type = .flagsChanged
                event?.flags = down ? held : []
                try post(event, isRelease: !down)
                try await wait(0.03)
            }
            try await wait(0.06)
        }
    }

    func type(_ text: String) async throws {
        for character in text {
            switch character {
            case "\n", "\r\n": try await strike(36, flags: [])
            case "\t": try await strike(48, flags: [])
            default:
                let units = Array(String(character).utf16)
                for down in [true, false] {
                    let event = CGEvent(keyboardEventSource: CGEventSource(stateID: .hidSystemState), virtualKey: 0, keyDown: down)
                    event?.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
                    event?.flags = []
                    try post(event, isRelease: !down)
                }
                try await wait(0.004)
            }
        }
    }

    func click(_ button: MouseButton, count: Int) async throws {
        let (down, up): (CGEventType, CGEventType) = switch button {
        case .left: (.leftMouseDown, .leftMouseUp)
        case .right: (.rightMouseDown, .rightMouseUp)
        default: (.otherMouseDown, .otherMouseUp)
        }
        guard let number = CGMouseButton(rawValue: UInt32(button.number)) else { throw ActionFailure("macOS doesn't have this mouse button") }
        let position = CGEvent(source: nil)?.location ?? .zero
        for click in 1...count {
            for type in [down, up] {
                let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: position, mouseButton: number)
                event?.setIntegerValueField(.mouseEventClickState, value: Int64(click))
                try post(event, isRelease: type == up)
                try await wait(0.02)
            }
        }
    }

    // MARK: Media

    /// The private framework Control Center uses. Playback needs no permission this way.
    private static let sendMediaCommand: (@convention(c) (Int32, CFDictionary?) -> Bool)? = {
        guard Capability.available.contains(.privateMedia) else { return nil }
        return symbol("MRMediaRemoteSendCommand", in: "/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote")
            .map { unsafeBitCast($0, to: (@convention(c) (Int32, CFDictionary?) -> Bool).self) }
    }()

    private static func symbol(_ name: String, in library: String) -> UnsafeMutableRawPointer? {
        dlopen(library, RTLD_LAZY).flatMap { dlsym($0, name) }
    }

    func media(_ command: MediaCommand) async throws {
        // macOS shows its volume bar only for a key press. Without the permission for that, the volume changes without it.
        let pressesKeys = CGPreflightPostEventAccess()
        switch command {
        case .playPause where Self.sendMediaCommand?(2, nil) == true: return
        case .next where Self.sendMediaCommand?(4, nil) == true: return
        case .previous where Self.sendMediaCommand?(5, nil) == true: return
        case .volumeUp where !pressesKeys && Volume.change(by: 1 / 16): return
        case .volumeDown where !pressesKeys && Volume.change(by: -1 / 16): return
        case .mute where !pressesKeys && Volume.toggleMute(): return
        default: break
        }
        guard pressesKeys else {
            throw ActionFailure("“\(command.label)” needs permission to press keys on this Mac", missing: .control)
        }
        // The codes in <IOKit/hidsystem/ev_keymap.h>.
        let code = switch command {
        case .volumeUp: 0
        case .volumeDown: 1
        case .brightnessUp: 2
        case .brightnessDown: 3
        case .mute: 7
        case .playPause: 16
        case .next: 17
        case .previous: 18
        }
        for state in [0xA, 0xB] {
            let event = NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: .init(rawValue: UInt(state << 8)), timestamp: 0,
                                           windowNumber: 0, context: nil, subtype: 8, data1: code << 16 | state << 8, data2: -1)
            try post(event?.cgEvent, allowsLocked: true)
        }
    }

    // MARK: System

    func system(_ command: SystemCommand) async throws {
        switch command {
        case .lockScreen:
            guard let lock = Self.symbol("SACLockScreenImmediate", in: "/System/Library/PrivateFrameworks/login.framework/login")
            else { throw ActionFailure("This version of macOS doesn't let apps lock the screen") }
            _ = unsafeBitCast(lock, to: (@convention(c) () -> Int32).self)()
        case .sleepDisplay: try await run("/usr/bin/pmset", ["displaysleepnow"])
        case .sleepMac: try await run("/usr/bin/pmset", ["sleepnow"])
        case .screenSaver: try await openApp("/System/Library/CoreServices/ScreenSaverEngine.app", hideIfActive: false)
        case .missionControl: try await openApp("/System/Applications/Mission Control.app", hideIfActive: false)
        case .showDesktop: try await run("/System/Applications/Mission Control.app/Contents/MacOS/Mission Control", ["1"])
        case .screenshot: try await openApp("com.apple.screenshot.launcher", hideIfActive: false)
        case .toggleDarkMode:
            try await runAppleScript("tell application \"System Events\" to tell appearance preferences to set dark mode to not dark mode")
        }
    }

    /// Output is discarded: it could be private, and the app keeps no record of it.
    private func run(_ executable: String, _ arguments: [String], failure: String = "The command") async throws {
        let process = Process()
        process.executableURL = URL(filePath: executable)
        process.arguments = arguments
        process.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let status: Int32 = try await withCheckedThrowingContinuation { continuation in
            process.terminationHandler = { continuation.resume(returning: $0.terminationStatus) }
            do { try process.run() } catch { process.terminationHandler = nil; continuation.resume(throwing: error) }
        }
        guard status == 0 else { throw ActionFailure("\(failure) ended with error \(status)") }
    }

    func runCommand(_ command: String) async throws { try await run("/bin/zsh", ["-lc", command]) }
    func runShortcut(_ name: String) async throws { try await run("/usr/bin/shortcuts", ["run", name], failure: "The shortcut “\(name)”") }
    func runAppleScript(_ script: String) async throws { try await run("/usr/bin/osascript", ["-e", script], failure: "The AppleScript") }

    func switchConfiguration(_ target: String) async throws { try onSwitchConfiguration(target) }
    func showMessage(_ text: String) async throws { onMessage(text, "text.bubble") }
    func wait(_ seconds: Double) async throws { try await Task.sleep(for: .seconds(seconds)) }
}

/// The default output's volume, through public Core Audio calls that need no permission.
private enum Volume {
    private static func address(_ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope) -> AudioObjectPropertyAddress {
        .init(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static var output: AudioObjectID? {
        var address = address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        var device = AudioObjectID(0), size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr, device != 0 else { return nil }
        return device
    }

    private static func update<T: BitwiseCopyable>(_ selector: AudioObjectPropertySelector, _ initial: T, _ change: (T) -> T) -> Bool {
        guard let output else { return false }
        var address = address(selector, kAudioDevicePropertyScopeOutput)
        var value = initial, size = UInt32(MemoryLayout<T>.size), settable = DarwinBoolean(false)
        guard AudioObjectHasProperty(output, &address), AudioObjectIsPropertySettable(output, &address, &settable) == noErr, settable.boolValue,
              AudioObjectGetPropertyData(output, &address, 0, nil, &size, &value) == noErr else { return false }
        value = change(value)
        return AudioObjectSetPropertyData(output, &address, 0, nil, size, &value) == noErr
    }

    static func change(by step: Float32) -> Bool {
        update(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, Float32(0)) { min(1, max(0, $0 + step)) }
    }

    static func toggleMute() -> Bool { update(kAudioDevicePropertyMute, UInt32(0)) { $0 == 0 ? 1 : 0 } }
}
