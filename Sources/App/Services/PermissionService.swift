import AppKit
import ApplicationServices
import IOKit.hid
import KeysCore

/// Reads and requests the two permissions, and knows what each macOS version calls them.
enum PermissionService {
    static let probeArgument = "--probe-permissions"

    private static let system = ProcessInfo.processInfo.operatingSystemVersion
    private static var splitsControl: Bool { (system.majorVersion, system.minorVersion) >= (27, 3) }

    /// The name of the page in System Settings.
    static func settingsName(_ permission: Permission) -> String {
        switch permission {
        case .inputMonitoring: "Input Monitoring"
        case .control: splitsControl ? "System & App Protection Override" : system.majorVersion >= 27 ? "Device Control and Data Access" : "Accessibility"
        }
    }

    static func settingsStep(_ permission: Permission) -> String {
        permission == .control && splitsControl
            ? "Turn on “Control Your Entire Mac and All Apps” for \(AppInfo.name)."
            : "Turn on the switch next to \(AppInfo.name)."
    }

    /// What this process believes. macOS may answer from before the last change.
    static func read() -> PermissionReading {
        let listen = IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
        // This is the check that decides whether sent keys arrive. Accessibility trust alone can be for a few chosen apps.
        let post = CGPreflightPostEventAccess()
        let control: PermissionState = post ? .granted : !AXIsProcessTrusted() ? .missing : isTrustedForAllApps ? .needsRelaunch : .partial
        return PermissionReading(inputMonitoring: listen ? .granted : .missing, control: control)
    }

    private static var isTrustedForAllApps: Bool {
        guard #available(macOS 27.3, *) else { return true }
        return AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionTargetBundleIdentifier: kAXTrustedCheckTargetAllApplications] as CFDictionary)
    }

    /// Asks a new copy of the app, which always gets a current answer. macOS treats it as this same app.
    static func readFresh() async -> PermissionReading? {
        guard let executable = Bundle.main.executableURL else { return nil }
        let process = Process(), output = Pipe()
        process.executableURL = executable
        process.arguments = [probeArgument]
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        return await withCheckedContinuation { continuation in
            process.terminationHandler = { _ in
                let words = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).split(separator: " ").map(String.init)
                guard words.count == 2, let listen = PermissionState(rawValue: words[0]), let control = PermissionState(rawValue: words[1])
                else { return continuation.resume(returning: nil) }
                continuation.resume(returning: PermissionReading(inputMonitoring: listen, control: control))
            }
            do { try process.run() } catch { process.terminationHandler = nil; continuation.resume(returning: nil) }
        }
    }

    /// The other end of `readFresh`.
    static func printProbe() {
        let reading = read()
        print(reading.inputMonitoring.rawValue, reading.control.rawValue, terminator: "")
    }

    /// Shows macOS's own prompt, which also adds the app to the list in System Settings.
    static func request(_ permission: Permission) {
        switch permission {
        case .inputMonitoring: _ = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
        case .control:
            if #available(macOS 27.3, *) {
                // Without a target, the prompt could lead to a grant for only some apps.
                _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true, kAXTrustedCheckOptionTargetBundleIdentifier: kAXTrustedCheckTargetAllApplications] as CFDictionary)
            } else {
                _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
            }
            _ = CGRequestPostEventAccess()
        }
    }

    static func openSettings(_ permission: Permission) {
        // On 27.3 the old Accessibility anchor opens System & App Protection Override, which is the page needed.
        let anchor = permission == .inputMonitoring ? "Privacy_ListenEvent" : "Privacy_Accessibility"
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?\(anchor)")!)
    }
}
