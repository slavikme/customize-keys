import KeysCore
import SwiftUI

enum Theme {
    static let coral = Color(red: 1.0, green: 0.45, blue: 0.36)
    static let amber = Color(red: 1.0, green: 0.70, blue: 0.28)
    static let violet = adaptive(NSColor(red: 0.49, green: 0.36, blue: 0.96, alpha: 1), dark: NSColor(red: 0.56, green: 0.45, blue: 1, alpha: 1))
    static let warm = LinearGradient(colors: [amber, coral], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let page = Color(nsColor: .windowBackgroundColor)
    /// A light tint, because the system's own card and window colors can be identical.
    static let card = Color.primary.opacity(0.03)
    static let cap = adaptive(.white, dark: NSColor(white: 0.24, alpha: 1))
    static let line = Color.primary.opacity(0.09)

    static func adaptive(_ light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light })
    }
}

/// The app's signature shape: a physical key, seen from slightly above.
struct Keycap: View {
    var text: String?
    var symbol: String?
    var size: CGFloat = 44
    var isLit = false

    var body: some View {
        let radius = size * 0.24
        ZStack {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(isLit ? AnyShapeStyle(Theme.coral.mix(with: .black, by: 0.25)) : AnyShapeStyle(Color(nsColor: .tertiaryLabelColor).opacity(0.8)))
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(isLit ? AnyShapeStyle(Theme.warm) : AnyShapeStyle(Theme.cap))
                .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(isLit ? Color.white.opacity(0.35) : Theme.line))
                .padding(.bottom, size * 0.09)
            Group {
                if let symbol { Image(systemName: symbol).font(.system(size: size * 0.38, weight: .semibold)) }
                else if let text {
                    Text(text).font(.system(size: size * (text.count > 3 ? 0.21 : 0.32), weight: .semibold, design: .rounded))
                        .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.6).padding(.horizontal, size * 0.1)
                }
            }
            .foregroundStyle(isLit ? .white : .primary)
            .padding(.bottom, size * 0.09)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

extension View {
    func card(padding: CGFloat = 14) -> some View {
        self.padding(padding)
            .background(Theme.card, in: .rect(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.line))
    }
}

/// The label of a button that opens more choices, as tall as a text button's.
struct MoreIcon: View {
    var body: some View { Image(systemName: "ellipsis").frame(width: 16, height: 16).accessibilityLabel("More") }
}

struct PageHeader<Trailing: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(.title, design: .rounded, weight: .bold))
                Text(subtitle).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 20)
            trailing
        }
    }
}

extension PageHeader where Trailing == EmptyView {
    init(title: String, subtitle: String) { self.init(title: title, subtitle: subtitle) { EmptyView() } }
}

/// Something the user should know or fix, with the fix beside it.
struct Banner: View {
    var symbol: String
    var color: Color
    var title: String
    var message: String
    var actions: [(String, () -> Void)] = []

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).font(.title3).foregroundStyle(color).frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).fontWeight(.semibold)
                Text(message).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            }
            Spacer(minLength: 12)
            HStack { ForEach(actions, id: \.0) { Button($0.0, action: $0.1) } }.fixedSize()
        }
        .padding(12)
        .background(color.opacity(0.10), in: .rect(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(color.opacity(0.25)))
    }
}

/// Every current problem, most important first. Shared by the window and the menu bar.
struct Issues: View {
    let model: AppModel

    var body: some View {
        if let problem = model.problem {
            Banner(symbol: "exclamationmark.triangle.fill", color: .red, title: "Your config file has a mistake",
                   message: "\(problem.localizedDescription). Your last working setup is still running.",
                   actions: [("Open file", { NSWorkspace.shared.open(model.store.file) }), ("Use last working", { model.restore() })])
        }
        if !model.showsOnboarding {
            ForEach(model.missingPermissions, id: \.self) { permission in
                PermissionBanner(model: model, permission: permission)
            }
        }
        if let failure = model.failure, failure.missing == nil {
            Banner(symbol: "exclamationmark.circle.fill", color: .orange, title: failure.title, message: failure.message,
                   actions: [("Dismiss", { model.failure = nil })])
        }
        if model.config.settings.paused {
            Banner(symbol: "pause.circle.fill", color: .secondary, title: "Paused", message: "Your keys do their usual jobs.",
                   actions: [("Resume", { model.edit { $0.settings.paused = false } })])
        }
    }
}

struct PermissionBanner: View {
    let model: AppModel
    let permission: Permission

    var body: some View {
        let state = model.permissions[permission]
        Banner(symbol: "lock.trianglebadge.exclamationmark.fill", color: .orange,
               title: permission == .inputMonitoring ? "\(AppInfo.name) can't see your keys" : "\(AppInfo.name) can't press keys for you",
               message: message(state),
               actions: [state == .needsRelaunch ? ("Relaunch", { model.relaunch() }) : ("Fix", { model.request(permission) })])
    }

    private func message(_ state: PermissionState) -> String {
        switch state {
        case .needsRelaunch: "You've allowed it. macOS needs \(AppInfo.name) to relaunch before it takes effect."
        case .partial: "Only some apps are allowed. \(PermissionService.settingsStep(permission))"
        default: "Allow it in \(PermissionService.settingsName(permission))."
        }
    }
}

/// Saves on Return or when the field loses focus, not on every letter.
struct CommitField: View {
    let placeholder: String
    let value: String
    /// Only as wide as its text, so something can sit right after it.
    var hugsText = false
    var started: () -> Void = {}
    let commit: (String) -> Void
    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        if hugsText {
            Text(text.isEmpty ? placeholder : text).lineLimit(1).opacity(0).accessibilityHidden(true).padding(.trailing, 8).overlay(alignment: .leading) { field }
        } else { field }
    }

    private var field: some View {
        TextField(placeholder, text: $text)
            .focused($isFocused)
            .onAppear { text = value }
            .onChange(of: value) { text = value }
            .onChange(of: isFocused) { if isFocused { started() } else { finish() } }
            .onSubmit { finish(); isFocused = false }
    }

    private func finish() {
        commit(text)
        if text.trimmingCharacters(in: .whitespaces).isEmpty { text = value }
    }
}

extension KeyAction.Kind {
    var title: String {
        switch self {
        case .openApp: "Open an app"
        case .openFile: "Open a file"
        case .openURL: "Go to a website"
        case .pressKeys: "Key combination"
        case .tapModifier: "Tap a modifier key"
        case .typeText: "Type some text"
        case .click: "Click the mouse"
        case .media: "Control media"
        case .system: "Control the Mac"
        case .runCommand: "Run a command"
        case .runShortcut: "Run a shortcut"
        case .runAppleScript: "Run an AppleScript"
        case .switchConfiguration: "Switch configuration"
        case .showMessage: "Show a message"
        case .sequence: "Do several things"
        case .wait: "Wait"
        case .nothing: "Do nothing"
        }
    }

    var hint: String {
        switch self {
        case .openApp: "Or bring it forward"
        case .openFile: "Or a folder"
        case .openURL: "Any address or link"
        case .pressKeys: "Like ⇧⌘4 or ⌥Space"
        case .tapModifier: "Like double-tapping ⌥"
        case .typeText: "Snippets, emoji"
        case .click: "Where the pointer is"
        case .media: "Play, skip, volume"
        case .system: "Lock, sleep and more"
        case .runCommand: "Like in Terminal"
        case .runShortcut: "From the Shortcuts app"
        case .runAppleScript: "Automate other apps"
        case .switchConfiguration: "Change every key"
        case .showMessage: "A brief note on screen"
        case .sequence: "One after another"
        case .wait: "A pause between steps"
        case .nothing: "Turn the key off"
        }
    }

    var symbol: String {
        switch self {
        case .openApp: "app.badge"
        case .openFile: "folder"
        case .openURL: "globe"
        case .pressKeys: "command"
        case .tapModifier: "option"
        case .typeText: "text.cursor"
        case .click: "cursorarrow.click"
        case .media: "playpause"
        case .system: "macbook"
        case .runCommand: "terminal"
        case .runShortcut: "square.2.layers.3d"
        case .runAppleScript: "applescript"
        case .switchConfiguration: "square.stack.3d.up"
        case .showMessage: "text.bubble"
        case .sequence: "list.number"
        case .wait: "hourglass"
        case .nothing: "nosign"
        }
    }

    /// Kinds this version of the app can offer.
    static var offered: [KeyAction.Kind] {
        let restricted: [KeyAction.Kind: Capability] = [.runCommand: .shellCommands, .runShortcut: .shellCommands, .runAppleScript: .scripting,
                                                        .pressKeys: .eventPosting, .tapModifier: .eventPosting, .typeText: .eventPosting, .click: .eventPosting]
        return allCases.filter { kind in restricted[kind].map(Capability.available.contains) ?? true }
    }
}
