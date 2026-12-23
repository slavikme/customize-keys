import Foundation

public struct ActionFailure: Error, Equatable, LocalizedError {
    public var message: String
    /// The permission that would fix this, if that's the reason.
    public var missing: Permission?
    public init(_ message: String, missing: Permission? = nil) { self.message = message; self.missing = missing }
    public var errorDescription: String? { message }
}

/// Everything an action can do to the Mac. Tests use a fake, so nothing really happens.
@MainActor
public protocol ActionEffects: AnyObject {
    func openApp(_ app: String, hideIfActive: Bool) async throws
    func openFile(_ path: String) async throws
    func openURL(_ url: String) async throws
    func press(_ combo: KeyCombo) async throws
    func tap(_ modifier: ModifierKey, times: Int) async throws
    func type(_ text: String) async throws
    func click(_ button: MouseButton, count: Int) async throws
    func media(_ command: MediaCommand) async throws
    func system(_ command: SystemCommand) async throws
    func runCommand(_ command: String) async throws
    func runShortcut(_ name: String) async throws
    func runAppleScript(_ script: String) async throws
    func switchConfiguration(_ target: String) async throws
    func showMessage(_ text: String) async throws
    func wait(_ seconds: Double) async throws
}

@MainActor
public struct ActionRunner {
    let effects: ActionEffects
    let capabilities: Set<Capability>
    let session: () -> SessionState
    let canControl: () -> Bool

    public init(effects: ActionEffects, capabilities: Set<Capability> = Capability.available, session: @escaping () -> SessionState = { .active }, canControl: @escaping () -> Bool) {
        self.effects = effects; self.capabilities = capabilities; self.session = session; self.canControl = canControl
    }

    /// Runs an action. A sequence stops at the first step that fails, or when the Mac is locked.
    public func run(_ action: KeyAction) async throws {
        guard session().allows(action) else { throw CancellationError() }
        guard action.requiredCapabilities.isSubset(of: capabilities) else {
            throw ActionFailure("This action isn't available in this version of the app")
        }
        // Checked before starting, because macOS drops the events without reporting an error.
        if action.needsControlPermission, !canControl() {
            throw ActionFailure("macOS hasn't allowed the app to press keys for you", missing: .control)
        }
        switch action {
        case .openApp(let app, let hide): try await effects.openApp(app, hideIfActive: hide)
        case .openFile(let path): try await effects.openFile(path)
        case .openURL(let url): try await effects.openURL(url)
        case .pressKeys(let combo): try await effects.press(combo)
        case .tapModifier(let key, let times): try await effects.tap(key, times: times)
        case .typeText(let text): try await effects.type(text)
        case .click(let button, let count): try await effects.click(button, count: count)
        case .media(let command): try await effects.media(command)
        case .system(let command): try await effects.system(command)
        case .runCommand(let command): try await effects.runCommand(command)
        case .runShortcut(let name): try await effects.runShortcut(name)
        case .runAppleScript(let script): try await effects.runAppleScript(script)
        case .switchConfiguration(let target): try await effects.switchConfiguration(target)
        case .showMessage(let text): try await effects.showMessage(text)
        case .wait(let seconds): try await effects.wait(seconds)
        case .sequence(let steps): for step in steps { try await run(step) }
        case .nothing: break
        }
    }
}
