import Foundation

public enum MediaCommand: String, CaseIterable, Sendable {
    case playPause, next, previous, volumeUp, volumeDown, mute, brightnessUp, brightnessDown

    public var label: String {
        switch self {
        case .playPause: "Play or pause"
        case .next: "Next track"
        case .previous: "Previous track"
        case .volumeUp: "Volume up"
        case .volumeDown: "Volume down"
        case .mute: "Mute or unmute"
        case .brightnessUp: "Brightness up"
        case .brightnessDown: "Brightness down"
        }
    }
}

public enum SystemCommand: String, CaseIterable, Sendable {
    case lockScreen, sleepDisplay, sleepMac, screenSaver, missionControl, showDesktop, screenshot, toggleDarkMode

    public var label: String {
        switch self {
        case .lockScreen: "Lock the screen"
        case .sleepDisplay: "Turn off the display"
        case .sleepMac: "Put the Mac to sleep"
        case .screenSaver: "Start the screen saver"
        case .missionControl: "Open Mission Control"
        case .showDesktop: "Show the desktop"
        case .screenshot: "Open the Screenshot tool"
        case .toggleDarkMode: "Switch light or dark mode"
        }
    }
}

/// One of the 32 mouse buttons macOS knows.
public struct MouseButton: RawRepresentable, CaseIterable, Hashable, Sendable {
    /// The number in macOS's events, which start at 0. A mouse's own button 4 is number 3.
    public let number: Int

    private static let names = ["left", "right", "middle", "back", "forward"]
    public static let allCases = (0..<32).map(MouseButton.init(number:))
    public static let left = MouseButton(number: 0), right = MouseButton(number: 1), middle = MouseButton(number: 2)
    public static let back = MouseButton(number: 3), forward = MouseButton(number: 4)

    private init(number: Int) { self.number = number }

    public init?(rawValue: String) {
        guard let match = Self.allCases.first(where: { $0.rawValue == rawValue }) else { return nil }
        self = match
    }

    /// As written in the config: a name, or `button6` and up.
    public var rawValue: String { number < Self.names.count ? Self.names[number] : "button\(number + 1)" }

    public var label: String {
        switch self {
        case .back, .forward: "\(rawValue.capitalized) (button \(number + 1))"
        default: number < Self.names.count ? rawValue.capitalized : "Button \(number + 1)"
        }
    }

    fileprivate var phrase: String { number < Self.names.count ? "the \(rawValue) button" : "button \(number + 1)" }
}

/// Everything a key can do.
public indirect enum KeyAction: Hashable, Sendable {
    /// `app` is a bundle identifier or a path to an application.
    case openApp(app: String, hideIfActive: Bool)
    case openFile(path: String)
    case openURL(String)
    case pressKeys(KeyCombo)
    case tapModifier(ModifierKey, times: Int)
    case typeText(String)
    case click(MouseButton, count: Int)
    case media(MediaCommand)
    case system(SystemCommand)
    case runCommand(String)
    case runShortcut(String)
    case runAppleScript(String)
    /// `target` is a configuration id, or `next` to cycle.
    case switchConfiguration(String)
    case showMessage(String)
    case wait(seconds: Double)
    case sequence([KeyAction])
    /// Does nothing, so a blocked key becomes a dead key.
    case nothing

    public enum Kind: String, CaseIterable, Sendable {
        case openApp, openFile, openURL, pressKeys, tapModifier, typeText, click, media, system
        case runCommand, runShortcut, runAppleScript, switchConfiguration, showMessage, sequence, wait, nothing
    }

    public var kind: Kind {
        switch self {
        case .openApp: .openApp
        case .openFile: .openFile
        case .openURL: .openURL
        case .pressKeys: .pressKeys
        case .tapModifier: .tapModifier
        case .typeText: .typeText
        case .click: .click
        case .media: .media
        case .system: .system
        case .runCommand: .runCommand
        case .runShortcut: .runShortcut
        case .runAppleScript: .runAppleScript
        case .switchConfiguration: .switchConfiguration
        case .showMessage: .showMessage
        case .sequence: .sequence
        case .wait: .wait
        case .nothing: .nothing
        }
    }

    /// This action, or for a sequence every action inside it.
    public var flattened: [KeyAction] {
        if case .sequence(let steps) = self { steps.flatMap(\.flattened) } else { [self] }
    }

    /// Whether macOS must let the app control the Mac for this action to work.
    public var needsControlPermission: Bool {
        flattened.contains {
            switch $0 {
            case .pressKeys, .tapModifier, .typeText, .click, .media(.brightnessUp), .media(.brightnessDown): true
            default: false
            }
        }
    }
}

// MARK: - Restricted features

/// Features a sandboxed App Store build could not offer.
public enum Capability: CaseIterable, Sendable {
    case shellCommands, scripting, privateMedia, systemControl, vendorDevices, keyBlocking, eventPosting

    #if APPSTORE
    public static let available: Set<Capability> = []
    #else
    public static let available = Set(allCases)
    #endif
}

extension KeyAction {
    public var requiredCapabilities: Set<Capability> {
        flattened.reduce(into: []) { result, action in
            switch action {
            case .runCommand, .runShortcut: result.insert(.shellCommands)
            case .runAppleScript, .system(.toggleDarkMode): result.insert(.scripting)
            case .media(.playPause), .media(.next), .media(.previous): result.insert(.privateMedia)
            case .system(.lockScreen), .system(.sleepDisplay), .system(.sleepMac), .system(.missionControl), .system(.showDesktop):
                result.insert(.systemControl)
            default: if action.needsControlPermission { result.insert(.eventPosting) }
            }
        }
    }
}

// MARK: - Description

extension KeyAction {
    /// The sentence shown when the user hasn't written their own. `appName` turns an app reference into its name.
    public func summary(appName: (String) -> String = KeyAction.plainAppName, configurationName: (String) -> String = { $0 }) -> String {
        switch self {
        case .openApp(let app, let hide): "Open \(appName(app))" + (hide ? ", or hide it" : "")
        case .openFile(let path): "Open \((path as NSString).lastPathComponent)"
        case .openURL(let url): "Go to \(URL(string: url)?.host() ?? url)"
        case .pressKeys(let combo): "Press \(combo.symbols)"
        case .tapModifier(let key, let times): "\(times == 1 ? "Tap" : times == 2 ? "Double-tap" : "Tap \(times) times:") \(key.label)"
        case .typeText(let text): "Type “\(Self.short(text))”"
        case .click(let button, let count): "\(count == 2 ? "Double-click" : "Click") \(button.phrase)"
        case .media(let command): command.label
        case .system(let command): command.label
        case .runCommand(let command): "Run \(Self.short(command))"
        case .runShortcut(let name): "Run the shortcut “\(name)”"
        case .runAppleScript: "Run an AppleScript"
        case .switchConfiguration("next"): "Switch to the next configuration"
        case .switchConfiguration(let id): "Switch to \(configurationName(id))"
        case .showMessage(let text): "Show “\(Self.short(text))”"
        case .wait(let seconds): "Wait \(seconds.formatted()) s"
        case .sequence(let steps):
            steps.isEmpty ? "Do nothing" : steps.map { $0.summary(appName: appName, configurationName: configurationName) }.joined(separator: ", then ")
        case .nothing: "Do nothing"
        }
    }

    public static func plainAppName(_ app: String) -> String {
        app.contains("/") ? ((app as NSString).lastPathComponent as NSString).deletingPathExtension : app
    }

    static func short(_ text: String) -> String {
        let line = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        return line.count > 40 ? line.prefix(39) + "…" : line
    }
}
