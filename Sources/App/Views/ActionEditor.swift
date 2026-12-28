import AppKit
import KeysCore
import SwiftUI

/// An action being filled in. Keeps every field, so changing kind and back loses nothing.
struct ActionDraft: Identifiable, Equatable {
    let id = UUID()
    var kind: KeyAction.Kind?
    var app = "", hideIfActive = false, path = "", url = "", keys = "", text = "", command = "", shortcut = "", script = "", target = "next"
    var modifier = ModifierKey.option, times = 2, button = MouseButton.left, count = 1
    var media = MediaCommand.playPause, system = SystemCommand.lockScreen, seconds = 0.5
    var steps: [ActionDraft] = []

    init(kind: KeyAction.Kind? = nil) { self.kind = kind }

    init(_ action: KeyAction) {
        kind = action.kind
        switch action {
        case .openApp(let app, let hide): self.app = app; hideIfActive = hide
        case .openFile(let path): self.path = path
        case .openURL(let url): self.url = url
        case .pressKeys(let combo): keys = combo.description
        case .tapModifier(let key, let times): modifier = key; self.times = times
        case .typeText(let text), .showMessage(let text): self.text = text
        case .click(let button, let count): self.button = button; self.count = count
        case .media(let command): media = command
        case .system(let command): system = command
        case .runCommand(let command): self.command = command
        case .runShortcut(let name): shortcut = name
        case .runAppleScript(let script): self.script = script
        case .switchConfiguration(let target): self.target = target
        case .wait(let seconds): self.seconds = seconds
        case .sequence(let steps): self.steps = steps.map(ActionDraft.init)
        case .nothing: break
        }
    }

    /// The finished action, or nil while something is missing.
    var built: KeyAction? {
        func filled(_ text: String, _ make: (String) -> KeyAction) -> KeyAction? {
            text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : make(text)
        }
        switch kind {
        case nil: return nil
        case .openApp: return filled(app) { .openApp(app: $0, hideIfActive: hideIfActive) }
        case .openFile: return filled(path) { .openFile(path: $0) }
        case .openURL:
            var address = url.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !address.isEmpty else { return nil }
            if !address.contains(":") { address = "https://" + address }
            return URL(string: address)?.scheme == nil ? nil : .openURL(address)
        case .pressKeys: return KeyCombo(keys).map(KeyAction.pressKeys)
        case .tapModifier: return .tapModifier(modifier, times: times)
        case .typeText: return filled(text, KeyAction.typeText)
        case .click: return .click(button, count: count)
        case .media: return .media(media)
        case .system: return .system(system)
        case .runCommand: return filled(command, KeyAction.runCommand)
        case .runShortcut: return filled(shortcut, KeyAction.runShortcut)
        case .runAppleScript: return filled(script, KeyAction.runAppleScript)
        case .switchConfiguration: return .switchConfiguration(target)
        case .showMessage: return filled(text, KeyAction.showMessage)
        case .wait: return .wait(seconds: seconds)
        case .sequence:
            let built = steps.compactMap(\.built)
            return built.count == steps.count && !built.isEmpty ? .sequence(built) : nil
        case .nothing: return .nothing
        }
    }

    /// What is still needed, or nil when the action is finished.
    var missing: String? {
        guard built == nil else { return nil }
        switch kind {
        case nil: return "Choose what it should do."
        case .openApp: return "Choose the app to open."
        case .openFile: return "Choose the file or folder to open."
        case .openURL: return url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Write the address to open." : "That address doesn't work. Try one like example.com."
        case .pressKeys: return "Record or write the shortcut to press."
        case .typeText: return "Write the text to type."
        case .runCommand: return "Write the command to run."
        case .runShortcut: return "Choose the shortcut to run."
        case .runAppleScript: return "Write the script to run."
        case .showMessage: return "Write the message to show."
        case .sequence:
            guard let index = steps.firstIndex(where: { $0.missing != nil }) else { return "Add at least one step." }
            return "Step \(index + 1): \(steps[index].missing!)"
        case .tapModifier, .click, .media, .system, .switchConfiguration, .wait, .nothing: return "Something is missing."
        }
    }
}

struct ActionGrid: View {
    let choose: (KeyAction.Kind) -> Void

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 8)], spacing: 8) {
            // Waiting only makes sense between the steps of a sequence.
            ForEach(KeyAction.Kind.offered.filter { $0 != .wait }, id: \.self) { kind in
                Button { choose(kind) } label: {
                    HStack(spacing: 8) {
                        Image(systemName: kind.symbol).font(.title3).foregroundStyle(Theme.violet).frame(width: 24, height: 30)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(kind.title).font(.callout.weight(.medium)).lineLimit(1).minimumScaleFactor(0.9)
                            Text(kind.hint).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(9)
                    .background(Color.primary.opacity(0.045), in: .rect(cornerRadius: 9))
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// The fields for whichever kind of action is chosen.
struct ActionFields: View {
    let model: AppModel
    @Binding var draft: ActionDraft
    var isStep = false
    @State private var isPickingApp = false
    @State private var shortcuts: [String]?

    var body: some View {
        switch draft.kind {
        case .openApp:
            HStack {
                if !draft.app.isEmpty { AppIcon(app: draft.app, size: 24); Text(AppModel.appName(draft.app)) }
                Group {
                    if draft.app.isEmpty { Button("Choose an app…") { isPickingApp = true }.buttonStyle(.borderedProminent) } else { Button("Change…") { isPickingApp = true } }
                }
                    .popover(isPresented: $isPickingApp) {
                        AppPicker { url in
                            draft.app = Bundle(url: url)?.bundleIdentifier ?? url.path
                            isPickingApp = false
                        }
                    }
                Spacer()
                Toggle("Hide it if it's already in front", isOn: $draft.hideIfActive)
            }
        case .openFile:
            HStack {
                TextField("Path", text: $draft.path, prompt: Text("~/Documents/Plan.pdf")).textFieldStyle(.roundedBorder)
                Button("Choose…") {
                    let panel = NSOpenPanel()
                    panel.canChooseDirectories = true
                    if panel.runModal() == .OK, let url = panel.url { draft.path = (url.path as NSString).abbreviatingWithTildeInPath }
                }
            }
        case .openURL: TextField("Address", text: $draft.url, prompt: Text("example.com")).textFieldStyle(.roundedBorder)
        case .pressKeys: ShortcutField(text: $draft.keys)
        case .tapModifier:
            HStack {
                Picker("Key", selection: $draft.modifier) { ForEach(ModifierKey.allCases, id: \.self) { Text($0.label).tag($0) } }
                Picker("Times", selection: $draft.times) { Text("Once").tag(1); Text("Twice").tag(2); Text("Three times").tag(3) }.labelsHidden()
            }
            .fixedSize()
        case .typeText:
            TextField("Text", text: $draft.text, prompt: Text("Text to type for you"), axis: .vertical).lineLimit(2...6).textFieldStyle(.roundedBorder)
            if !isStep { hint("The text is stored in your config file as you typed it, so don't use this for passwords.") }
        case .click:
            HStack {
                Picker("Button", selection: $draft.button) {
                    // The buttons most mice have are on their own at the top. The line is outside the lists, or it would count as a choice.
                    ForEach(MouseButton.allCases.prefix(5), id: \.self) { Text($0.label).tag($0) }
                    Divider()
                    ForEach(MouseButton.allCases.dropFirst(5), id: \.self) { Text($0.label).tag($0) }
                }
                Picker("Count", selection: $draft.count) { Text("Click").tag(1); Text("Double-click").tag(2) }.labelsHidden()
            }
            .fixedSize()
            if !isStep, draft.button.number > 2 { hint("What this button does depends on the app you're in. Some apps ignore it.") }
        case .media: Picker("Do", selection: $draft.media) { ForEach(MediaCommand.allCases, id: \.self) { Text($0.label).tag($0) } }.fixedSize()
        case .system: Picker("Do", selection: $draft.system) { ForEach(SystemCommand.allCases, id: \.self) { Text($0.label).tag($0) } }.fixedSize()
        case .runCommand:
            TextField("Command", text: $draft.command, prompt: Text("open ~/Downloads"), axis: .vertical).lineLimit(2...6)
                .textFieldStyle(.roundedBorder).font(.system(.body, design: .monospaced))
            if !isStep { hint("Runs in the background with zsh, the same as in Terminal. Its output isn't shown.") }
        case .runShortcut:
            HStack {
                TextField("Shortcut", text: $draft.shortcut, prompt: Text("Shortcut name")).textFieldStyle(.roundedBorder)
                Menu("Choose") { ForEach(shortcuts ?? [], id: \.self) { name in Button(name) { draft.shortcut = name } } }.fixedSize().disabled(shortcuts?.isEmpty ?? true)
            }
            .task { if shortcuts == nil, !model.isPreview { shortcuts = await ShortcutsApp.names() } }
        case .runAppleScript:
            TextField("Script", text: $draft.script, prompt: Text("tell application \"Finder\" to empty trash"), axis: .vertical).lineLimit(3...8)
                .textFieldStyle(.roundedBorder).font(.system(.body, design: .monospaced))
            if !isStep { hint("The first time, macOS asks if \(AppInfo.name) may control the other app.") }
        case .switchConfiguration:
            Picker("Switch to", selection: $draft.target) {
                Text("The next one").tag("next")
                ForEach(model.config.configurations) { Text($0.name).tag($0.id) }
            }
            .fixedSize()
        case .showMessage: TextField("Message", text: $draft.text, prompt: Text("Stretch your legs")).textFieldStyle(.roundedBorder)
        case .wait: Stepper("\(draft.seconds.formatted()) seconds", value: $draft.seconds, in: 0.1...60, step: draft.seconds < 1 ? 0.1 : 0.5).fixedSize()
        case .sequence: SequenceFields(model: model, steps: $draft.steps)
        case .nothing: hint("Useful for keys you keep pressing by accident. Leave “Stop the key's usual job” on.")
        case nil: EmptyView()
        }
    }

    private func hint(_ text: String) -> some View { Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
}

private struct SequenceFields: View {
    let model: AppModel
    @Binding var steps: [ActionDraft]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach($steps) { $step in
                let index = steps.firstIndex { $0.id == step.id } ?? 0
                HStack(alignment: .top, spacing: 10) {
                    Text("\(index + 1)").font(.caption.bold()).foregroundStyle(.white).frame(width: 20, height: 20).background(Theme.violet, in: .circle)
                    VStack(alignment: .leading, spacing: 6) {
                        Label(step.kind?.title ?? "", systemImage: step.kind?.symbol ?? "questionmark").fontWeight(.medium)
                        // A sequence can't be added inside a sequence, so this doesn't nest further.
                        AnyView(ActionFields(model: model, draft: $step, isStep: true))
                    }
                    Spacer(minLength: 0)
                    Button { steps.swapAt(index, index - 1) } label: { Image(systemName: "chevron.up").frame(height: 16) }.disabled(index == 0).help("Move up").accessibilityLabel("Move up")
                    Button { steps.swapAt(index, index + 1) } label: { Image(systemName: "chevron.down").frame(height: 16) }.disabled(index == steps.count - 1).help("Move down").accessibilityLabel("Move down")
                    Button { steps.remove(at: index) } label: { Image(systemName: "trash").frame(height: 16) }.help("Remove step").accessibilityLabel("Remove step")
                }
                .buttonStyle(.borderless).padding(10).background(Color.primary.opacity(0.045), in: .rect(cornerRadius: 9))
            }
            Menu("Add a step") {
                ForEach(KeyAction.Kind.offered.filter { ![.sequence, .nothing].contains($0) }, id: \.self) { kind in
                    Button(kind.title, systemImage: kind.symbol) { steps.append(ActionDraft(kind: kind)) }
                }
            }
            .fixedSize()
        }
    }
}

/// Records a shortcut, or lets the user write one that macOS would otherwise react to.
private struct ShortcutField: View {
    @Binding var text: String
    @State private var monitor: Any?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text(monitor != nil ? "Press the keys…" : KeyCombo(text)?.symbols ?? "None").font(.system(.title3, design: .rounded, weight: .semibold))
                    .frame(minWidth: 90).padding(.horizontal, 12).padding(.vertical, 6).background(Color.primary.opacity(0.06), in: .rect(cornerRadius: 8))
                Button(monitor == nil ? "Record" : "Stop") { if monitor == nil { record() } else { stop() } }
                TextField("Shortcut", text: $text, prompt: Text("cmd+shift+4")).textFieldStyle(.roundedBorder)
                Menu("Examples") {
                    example("Screenshot of an area", "cmd+shift+4")
                    example("Spotlight", "cmd+space")
                    example("Emoji and symbols", "ctrl+cmd+space")
                    example("Undo", "cmd+z")
                }
                .fixedSize()
            }
            Text(!text.isEmpty && KeyCombo(text) == nil ? "That isn't a combination yet. Join the parts with +, ending in one key."
                 : "If macOS reacts to the shortcut while you record it, write it instead.")
                .font(.callout).foregroundStyle(.secondary)
        }
        .onDisappear(perform: stop)
    }

    private func example(_ title: String, _ keys: String) -> some View { Button("\(title)  \(KeyCombo(keys)!.symbols)") { text = keys } }

    private func record() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let held = event.modifierFlags
            var modifiers: Modifiers = []
            if held.contains(.command) { modifiers.insert(.command) }
            if held.contains(.shift) { modifiers.insert(.shift) }
            if held.contains(.option) { modifiers.insert(.option) }
            if held.contains(.control) { modifiers.insert(.control) }
            if let combo = KeyCombo(keyCode: event.keyCode, modifiers: modifiers) { text = combo.description; stop() }
            return nil
        }
    }

    private func stop() { if let monitor { NSEvent.removeMonitor(monitor) }; monitor = nil }
}

// MARK: - Apps and shortcuts

struct AppIcon: View {
    let app: String
    let size: CGFloat
    var body: some View {
        Group {
            if let url = SystemEffects.appURL(app) { Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable() } else { Image(systemName: "questionmark.app") }
        }
        .frame(width: size, height: size)
    }
}

struct AppPicker: View {
    let choose: (URL) -> Void
    @State private var search = ""
    @State private var apps: [(name: String, url: URL)] = []

    var body: some View {
        VStack(spacing: 10) {
            TextField("Search", text: $search).textFieldStyle(.roundedBorder)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(apps.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }, id: \.url) { app in
                        Button { choose(app.url) } label: {
                            HStack { Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path)).resizable().frame(width: 22, height: 22); Text(app.name).lineLimit(1); Spacer() }
                                .padding(4).contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            Button("Choose another app…") {
                let panel = NSOpenPanel()
                panel.allowedContentTypes = [.application]
                panel.directoryURL = URL(filePath: "/Applications")
                if panel.runModal() == .OK, let url = panel.url { choose(url) }
            }
        }
        .padding(12).frame(width: 290, height: 360)
        .onAppear { apps = Self.installed() }
    }

    private static func installed() -> [(name: String, url: URL)] {
        let manager = FileManager.default
        let folders = ["/Applications", "/System/Applications", "/System/Applications/Utilities", "/Applications/Utilities"].map { URL(filePath: $0) }
            + [manager.homeDirectoryForCurrentUser.appending(path: "Applications"), URL(filePath: "/System/Library/CoreServices/Finder.app")]
        var found: [URL] = []
        for folder in folders {
            if folder.pathExtension == "app" { found.append(folder); continue }
            for item in (try? manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] {
                if item.pathExtension == "app" { found.append(item) } else if item.hasDirectoryPath {
                    // One level down covers vendor folders and Chrome's web apps.
                    found += ((try? manager.contentsOfDirectory(at: item, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "app" }
                }
            }
        }
        return Set(found).map { (manager.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: ""), $0) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}

enum ShortcutsApp {
    static func names() async -> [String] {
        await Task.detached {
            let process = Process(), output = Pipe()
            process.executableURL = URL(filePath: "/usr/bin/shortcuts")
            process.arguments = ["list"]
            process.standardOutput = output
            process.standardError = FileHandle.nullDevice
            guard (try? process.run()) != nil else { return [] }
            return String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).split(separator: "\n").map(String.init).sorted()
        }.value
    }
}
