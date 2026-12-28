import KeysCore
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Configurations

struct ConfigurationsPage: View {
    @Bindable var model: AppModel
    @State private var isImporting = false
    @State private var exporting: Configuration?
    @State private var deleting: Configuration?
    @State private var renaming: Configuration?
    @State private var isCreating = false
    @State private var name = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                PageHeader(title: "Configurations", subtitle: "Keep a set of keys for each way you use your Mac, and switch between them at any time.") {
                    HStack {
                        Button { isImporting = true } label: { Label("Import…", systemImage: "square.and.arrow.down") }
                        Button { name = ""; isCreating = true } label: { Label("New", systemImage: "plus") }.buttonStyle(.borderedProminent)
                    }
                    .controlSize(.large)
                }
                VStack(spacing: 10) { ForEach(model.config.configurations) { row($0) } }
                Label("Tip: set a key to “Switch configuration” to change sets without opening this window.", systemImage: "lightbulb")
                    .font(.callout).foregroundStyle(.secondary)
                if !model.store.backups.isEmpty { backups }
            }
            .padding(24)
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.json]) { if case .success(let url) = $0 { model.beginImport(from: url) } }
        .fileExporter(isPresented: Binding(get: { exporting != nil }, set: { if !$0 { exporting = nil } }),
                      document: exporting.flatMap { model.config.export($0.id) }.map(TextFile.init), contentType: .json, defaultFilename: exporting?.name ?? "Configuration") { result in
            if case .failure(let error) = result { model.failure = Failure(title: "The configuration wasn't exported", message: error.localizedDescription) }
        }
        .alert("New configuration", isPresented: $isCreating) {
            TextField("Name", text: $name)
            Button("Create") { let name = clean(name); if !name.isEmpty { model.edit { $0.addConfiguration(named: name) } } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("It starts empty. To start from existing keys, duplicate a configuration instead.") }
        .alert("Rename configuration", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }), presenting: renaming) { configuration in
            TextField("Name", text: $name)
            Button("Rename") {
                let name = clean(name)
                guard !name.isEmpty else { return }
                model.edit { config in
                    if let index = config.configurations.firstIndex(where: { $0.id == configuration.id }) { config.configurations[index].name = name }
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete “\(deleting?.name ?? "")”?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { configuration in
            Button("Delete", role: .destructive) { model.edit { $0.deleteConfiguration(configuration.id) } }
        } message: { Text("Its \($0.mappings.count) customized keys go with it. You can bring it back from Earlier versions.") }
    }

    private func clean(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func row(_ configuration: Configuration) -> some View {
        let isActive = configuration.id == model.config.activeConfiguration, count = configuration.mappings.count
        return HStack(spacing: 14) {
            Image(systemName: isActive ? "checkmark.circle.fill" : "circle").font(.title2).foregroundStyle(isActive ? AnyShapeStyle(Theme.warm) : AnyShapeStyle(.tertiary))
            VStack(alignment: .leading, spacing: 2) {
                Text(configuration.name).font(.headline)
                Text(configuration.summary ?? (count == 0 ? "No customized keys yet" : "\(count) customized \(count == 1 ? "key" : "keys")")).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            if isActive { Text("In use").font(.callout.weight(.medium)).foregroundStyle(Theme.coral) } else { Button("Use") { model.activate(configuration.id) } }
            Menu {
                Button("Rename…", systemImage: "pencil") { name = configuration.name; renaming = configuration }
                Button("Duplicate", systemImage: "plus.square.on.square") { model.edit { $0.cloneConfiguration(configuration.id) } }
                Button("Export…", systemImage: "square.and.arrow.up") { exporting = configuration }
                Divider()
                Button("Delete…", systemImage: "trash", role: .destructive) { deleting = configuration }.disabled(model.config.configurations.count == 1)
            } label: { MoreIcon() }
                .menuStyle(.button).menuIndicator(.hidden).fixedSize()
        }
        .card()
        .contextMenu { Button("Use") { model.activate(configuration.id) } }
    }

    private var backups: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Earlier versions").font(.headline)
            HStack {
                Text("Saved automatically before changes, including edits made by an AI or in another app.").font(.callout).foregroundStyle(.secondary)
                Spacer()
                Menu("Go back to…") {
                    ForEach(model.store.backups) { backup in
                        Button(backup.date.formatted(date: .abbreviated, time: .standard)) { model.restore(backup) }
                    }
                }
                .fixedSize()
            }
        }
        .card()
    }
}

struct TextFile: FileDocument {
    static let readableContentTypes = [UTType.json]
    let text: String
    init(_ text: String) { self.text = text }
    init(configuration: ReadConfiguration) throws { text = String(decoding: configuration.file.regularFileContents ?? Data(), as: UTF8.self) }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: Data(text.utf8)) }
}

/// Shows everything an import could do before any of it is added.
struct ImportReview: View {
    let model: AppModel
    let pending: AppModel.PendingImport

    var body: some View {
        let items = pending.candidate.review(saved: model.config.devices, connected: model.devices.compactMap { item in item.connected.map { (item.name, $0.hardware) } }).sorted { $0.risk > $1.risk }
        let runsCode = items.contains { $0.risk == .high }
        VStack(alignment: .leading, spacing: 16) {
            PageHeader(title: "Check before importing", subtitle: "“\(ReviewItem.revealed(pending.source))” sets up these keys. Nothing runs until you press one.")
            if runsCode {
                Banner(symbol: "exclamationmark.shield.fill", color: .orange, title: "This import can run commands on your Mac",
                       message: "Read the highlighted ones. If you don't recognize something, or don't trust where the file came from, cancel.")
            }
            ForEach(pending.candidate.warnings, id: \.self) { Label(ReviewItem.revealed($0), systemImage: "info.circle").font(.callout).foregroundStyle(.secondary) }
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(Array(items.enumerated()), id: \.offset) { _, item in row(item) }
                    if items.isEmpty { Text("This configuration has no keys.").foregroundStyle(.secondary).padding(30) }
                }
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { model.pendingImport = nil }.keyboardShortcut(.cancelAction)
                // Not the default button, so a stray Return can't approve commands.
                Button(runsCode ? "I trust these, import" : "Import") { model.finishImport(pending) }.buttonStyle(.borderedProminent)
            }
            .controlSize(.large)
        }
        .padding(22).frame(width: 600, height: 560).background(Theme.page)
    }

    private func row(_ item: ReviewItem) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: item.action.kind.symbol).frame(width: 24).foregroundStyle(item.risk == .high ? .orange : .secondary)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(ReviewItem.revealed(item.mapping.name)).fontWeight(.semibold)
                    Text(item.action.kind.title).foregroundStyle(.secondary)
                    Spacer()
                    if pending.candidate.configurations.count > 1 { Text(ReviewItem.revealed(item.configuration)).font(.caption).foregroundStyle(.secondary) }
                }
                Text("Key: \(item.trigger)").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if item.isEverydayKey { Label("This key already has a usual job, so you could set this off without meaning to.", systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange) }
                Text(item.detail).font(item.risk == .low ? .callout : .system(.callout, design: .monospaced)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(11)
        .background(item.risk == .high ? Color.orange.opacity(0.09) : Theme.card, in: .rect(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(item.risk == .high ? Color.orange.opacity(0.3) : Theme.line))
    }
}

// MARK: - Settings

struct SettingsPage: View {
    @Bindable var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                PageHeader(title: "Settings", subtitle: "\(AppInfo.name) \(AppInfo.version)")
                section("General") {
                    LoginToggle(model: model)
                    Divider()
                    toggle("Use my customized keys", "Turn off to give every key its usual job back for a while.", isOn: setting(\.paused, inverted: true))
                    Divider()
                    toggle("Tell me when something needs attention", "Failed actions, lost permissions and mistakes in the config file.", isOn: setting(\.notifications))
                }
                section("Permissions") {
                    ForEach(Permission.allCases, id: \.self) { permission in
                        PermissionRow(model: model, permission: permission)
                        if permission != Permission.allCases.last { Divider() }
                    }
                }
                section("Config file") {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(model.isPreview ? "~/.config/customize-keys/config.json" : (model.store.file.path as NSString).abbreviatingWithTildeInPath).font(.system(.body, design: .monospaced)).textSelection(.enabled)
                            Text("Your keys and settings are in this file. Changes apply when it's saved, so you or an AI can edit it directly.").font(.callout).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Open") { NSWorkspace.shared.open(model.store.file) }
                        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([model.store.file]) }
                    }
                    ForEach(model.warnings, id: \.self) { Label($0, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.orange) }
                    Divider()
                    row("Welcome guide", "Walk through the first steps again.") { Button("Show") { model.showsOnboarding = true } }
                }
            }
            .padding(24)
        }
    }

    private func setting(_ path: WritableKeyPath<AppSettings, Bool>, inverted: Bool = false) -> Binding<Bool> {
        Binding(get: { model.config.settings[keyPath: path] != inverted }, set: { on in model.edit { $0.settings[keyPath: path] = on != inverted } })
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            VStack(alignment: .leading, spacing: 12, content: content).frame(maxWidth: .infinity, alignment: .leading).card()
        }
    }

    private func toggle(_ title: String, _ hint: String, isOn: Binding<Bool>) -> some View {
        row(title, hint) { Toggle(title, isOn: isOn).labelsHidden().toggleStyle(.switch) }
    }

    private func row(_ title: String, _ hint: String, @ViewBuilder control: () -> some View) -> some View { SettingRow(title: title, hint: hint, control: control) }
}

struct SettingRow<Control: View>: View {
    let title: String
    let hint: String
    @ViewBuilder var control: Control

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(hint).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 16)
            control
        }
    }
}

struct LoginToggle: View {
    let model: AppModel

    var body: some View {
        SettingRow(title: "Start at login", hint: model.loginStatus == .requiresApproval
            ? "macOS is waiting for you to allow this in Login Items." : "\(AppInfo.name) waits in the menu bar, ready when you are.") {
            if model.loginStatus == .requiresApproval { Button("Open Login Items") { LoginItems.open() } }
            Toggle("Start at login", isOn: Binding(get: { [.enabled, .requiresApproval].contains(model.loginStatus) }, set: { model.setStartsAtLogin($0) }))
                .labelsHidden().toggleStyle(.switch)
        }
    }
}

struct PermissionRow: View {
    let model: AppModel
    let permission: Permission

    var body: some View {
        let state = model.permissions[permission]
        SettingRow(title: PermissionService.settingsName(permission),
                   hint: permission == .inputMonitoring ? "Lets the app notice which key you press. Required." : "Lets keys press other keys, type and click, lets extra mouse buttons be replaced, and shows macOS's volume bar when a key changes the volume.") {
            switch state {
            case .granted: Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            case .needsRelaunch: Button("Relaunch to finish") { model.relaunch() }.buttonStyle(.borderedProminent)
            case .partial, .missing: Button(state == .partial ? "Allow all apps…" : "Allow…") { model.request(permission) }.buttonStyle(.borderedProminent)
            }
        }
    }
}

// MARK: - Help

struct HelpPage: View {
    let model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                PageHeader(title: "Help", subtitle: "Short answers to what comes up most.")
                topic("plus.square", "Customize a key", "On Keys, choose Add a key and press the key you want on any device. Pick an action, then save. It works straight away.")
                topic("hand.tap", "Three actions on one key", "A key can act on a press, a double press and a hold. Add the same key again and choose a different one. A key with a double press waits a moment before a single press acts, to see if another is coming.")
                topic("square.on.square.dashed", "Why does my key do two things?", "Ordinary keys keep their usual job unless you choose to stop it when you add them. The left and right mouse buttons, wheels and controllers can't be stopped, so they always do both.")
                topic("sparkles", "Let an AI set up your keys", "Point it at the folder below. It holds a guide for the AI, your config, and a status file that tells it whether its change worked.") {
                    Button("Copy a prompt for your AI") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString("Read \(model.store.folder.path)/AI-GUIDE.md, then change my \(AppInfo.name) keys so that: ", forType: .string)
                    }
                    Button("Show folder") { NSWorkspace.shared.activateFileViewerSelecting([model.store.file]) }
                }
                topic("keyboard.badge.ellipsis", "Razer special keys", "On a BlackWidow V4 Low-Profile HyperSpeed, the app unlocks M1 to M4, AI, Copilot and the roller by cable or dongle. Turning the roller needs the cable. You can also set the lighting, with a color for each key. Fn with F11 or F12 changes the brightness, but the other Fn functions work only while the app is paused. The keyboard goes back to normal when you pause or quit. Razer's own software should not run at the same time.")
                topic("hand.raised", "Your privacy", "To find your customized keys, macOS lets the app see every key. The drawing of your keyboard shows the ones you are holding down. Key presses are never saved, logged or sent anywhere, and the app doesn't use the network.") {
                    Link("Read the privacy policy", destination: AppInfo.privacyPolicy)
                }
                topic("lock.open", "A key stopped working", "Check Settings, Permissions. After you replace the app with a new version, macOS may ask you to allow it again. While a password field is active, macOS can also hide keys from apps.")
            }
            .padding(24)
        }
    }

    private func topic(_ symbol: String, _ title: String, _ text: String, @ViewBuilder actions: () -> some View = { EmptyView() }) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol).font(.title3).foregroundStyle(Theme.violet).frame(width: 28)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.headline)
                Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack(content: actions)
            }
            Spacer(minLength: 0)
        }
        .card()
    }
}
