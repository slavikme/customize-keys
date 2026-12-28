import AppKit
import KeysCore
import SwiftUI

/// A key being added or edited.
struct MappingDraft: Identifiable {
    let id = UUID()
    var original: Mapping?
    var deviceID: String?
    var key: KeyID?
    var name = ""
    var gesture = Gesture.press
    var action = ActionDraft()
    var summary = ""
    var blockOriginal = true
    var onlyInApps: [String] = []

    init() {}

    mutating func use(_ key: KeyID, on device: String?) {
        self.key = key; deviceID = device; name = key.displayName
        // Typing letters is too useful to lose by default.
        blockOriginal = !key.isTyping
    }

    init(_ mapping: Mapping) {
        original = mapping; deviceID = mapping.device; key = mapping.key; name = mapping.name; gesture = mapping.gesture
        action = ActionDraft(mapping.action); summary = mapping.summary ?? ""; blockOriginal = mapping.blockOriginal; onlyInApps = mapping.onlyInApps
    }
}

struct MappingEditor: View {
    let model: AppModel
    @State var draft: MappingDraft
    @Environment(\.dismiss) private var dismiss
    @State private var keyMonitor: Any?

    private var device: DeviceItem? { model.devices.first { $0.id == draft.deviceID } }
    private var action: KeyAction? { draft.action.built }

    private var conflict: String? {
        guard let device = device?.saved?.id, let key = draft.key else { return nil }
        let clash = model.config.active?.mappings.first {
            $0.id != draft.original?.id && $0.device == device && $0.key == key && $0.gesture == draft.gesture && Set($0.onlyInApps) == Set(draft.onlyInApps)
        }
        return clash.map { "“\($0.name)” already uses this key for a \($0.gesture.label.lowercased()). Choose another way to press it, or edit that one." }
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text(draft.original == nil ? "Add a key" : "Edit key").font(.system(.title2, design: .rounded, weight: .bold))
                    keySection
                    if draft.key != nil {
                        actionSection
                        if draft.action.kind != nil { detailSection }
                    }
                }
                .padding(24)
            }
            Divider()
            footer
        }
        .frame(width: 620, height: 640)
        .background(Theme.page)
        .tint(Theme.violet)
        .onAppear { if draft.key == nil { listen() } }
        .onDisappear(perform: stopListening)
        .onChange(of: model.captured) { if let captured = model.captured { accept(captured) } }
    }

    // MARK: Key

    @ViewBuilder private var keySection: some View {
        if let key = draft.key {
            HStack(spacing: 16) {
                Keycap(text: key.capLabel, size: 64, isLit: true)
                VStack(alignment: .leading, spacing: 6) {
                    TextField("Name", text: $draft.name, prompt: Text(key.displayName)).textFieldStyle(.roundedBorder).font(.title3)
                    Text("On \(device?.name ?? "a device that isn't connected"). Name it anything you like.").font(.callout).foregroundStyle(.secondary)
                }
                Button("Change key") { listen() }
            }
            .card()
        } else if model.permissions.inputMonitoring != .granted {
            VStack(spacing: 14) {
                Keycap(symbol: "lock.fill", size: 72)
                Text("Allow \(AppInfo.name) to see your keys first").font(.title3.weight(.semibold))
                Text("macOS needs your permission before any app can notice a key press.").foregroundStyle(.secondary)
                Button(model.permissions.inputMonitoring == .needsRelaunch ? "Relaunch to finish" : "Allow…") {
                    if model.permissions.inputMonitoring == .needsRelaunch { model.relaunch() } else { model.request(.inputMonitoring) }
                }.buttonStyle(.borderedProminent)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 60).card()
        } else {
            VStack(spacing: 16) {
                PulsingKeycap()
                Text("Press the key you want to customize").font(.system(.title3, design: .rounded, weight: .semibold))
                Text("On any keyboard, mouse, keypad or controller. You can also turn a wheel or knob.")
                    .foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 70).card()
        }
    }

    private func listen() {
        draft.key = nil
        model.startCapture()
        guard keyMonitor == nil, !model.isPreview else { return }
        // Otherwise Space would press a button and Escape would close the sheet.
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged, .otherMouseDown, .otherMouseUp, .systemDefined]) { _ in nil }
    }

    private func stopListening() {
        model.stopCapture()
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }

    private func accept(_ captured: CapturedKey) {
        guard draft.key == nil else { return }
        draft.use(captured.key, on: captured.deviceID)
        if captured.key.isMomentary, draft.gesture == .hold { draft.gesture = .press }
        // Let the key come back up before it can press anything in this window.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: stopListening)
    }

    // MARK: Action

    @ViewBuilder private var actionSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("What should it do?").font(.headline)
            if let kind = draft.action.kind {
                HStack(spacing: 12) {
                    Image(systemName: kind.symbol).font(.title3).foregroundStyle(Theme.violet).frame(width: 26)
                    Text(kind.title).fontWeight(.semibold)
                    Spacer()
                    if let action, action != .nothing {
                        Button("Try it") { model.perform(Mapping(id: "try", device: "", key: draft.key!, name: draft.name, action: action)) }.help("Run this action once, now")
                    }
                    Button("Change") { draft.action.kind = nil }
                }
                ActionFields(model: model, draft: $draft.action)
                if action?.needsControlPermission == true, model.permissions.control != .granted { PermissionBanner(model: model, permission: .control) }
            } else {
                ActionGrid { draft.action.kind = $0 }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    @ViewBuilder private var detailSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("When I", selection: $draft.gesture) {
                ForEach(Gesture.allCases.filter { !(draft.key?.isMomentary == true && $0 == .hold) }, id: \.self) {
                    Text($0 == .press ? "press it" : $0 == .doublePress ? "press it twice" : "hold it").tag($0)
                }
            }
            .pickerStyle(.segmented)
            LabeledContent("Description") {
                TextField("Description", text: $draft.summary, prompt: Text(action.map(model.summary) ?? "Written for you from the action")).textFieldStyle(.roundedBorder).labelsHidden()
            }
            LabeledContent("Works while using") { AppList(apps: $draft.onlyInApps) }
            Divider()
            originalEffect
        }
        .card()
    }

    /// Says honestly whether the key's usual job can be stopped, at the moment it matters.
    @ViewBuilder private var originalEffect: some View {
        if let key = draft.key {
            if key.canBlockWithMapping, Capability.available.contains(.keyBlocking) {
                Toggle(isOn: $draft.blockOriginal) {
                    Text("Stop the key's usual job")
                    Text(blockingHint(key)).foregroundStyle(.secondary)
                }
            } else if key.blockableMouseButton != nil, Capability.available.contains(.eventPosting) {
                Toggle(isOn: $draft.blockOriginal) {
                    Text("Stop the button's usual job")
                    Text(model.permissions.control == .granted ? "Only on this device." : "Needs “\(PermissionService.settingsName(.control))”. Until you allow it, the button does both.")
                        .foregroundStyle(.secondary)
                }
            } else if case .vendor(let module, let name) = key {
                let native = VendorCatalog.key(module: module, id: name)?.nativeMedia
                hint("checkmark.circle", native == nil ? "This is a special key with no other job, so only your action happens."
                    : "Your action replaces this key's usual job, “\(native!.label.lowercased())”.")
            } else if key.hasNativeEffect {
                hint("exclamationmark.circle", "macOS doesn't let apps stop this control's usual job, so it will do both.")
            } else {
                hint("info.circle", "If a game or another app also uses this control, both will react.")
            }
        }
    }

    private func blockingHint(_ key: KeyID) -> String {
        guard draft.blockOriginal else { return "The key will do both: its usual job and your action." }
        if key.isTyping { return "You won't be able to type “\(key.displayName)” on this device while this is on." }
        if key.isModifier { return "It will stop working as a modifier on this device, so shortcuts that use it won't work." }
        if draft.gesture != .press { return "Only on this device. A normal press will then do nothing, unless you give it an action too." }
        return "Only on this device, and only while \(AppInfo.name) is running."
    }

    private func hint(_ symbol: String, _ text: String) -> some View { Label(text, systemImage: symbol).font(.callout).foregroundStyle(.secondary) }

    // MARK: Saving

    private var footer: some View {
        HStack {
            if let conflict { Label(conflict, systemImage: "exclamationmark.triangle.fill").font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
            // Says why Save is off.
            else if draft.key != nil, let missing = draft.action.missing { Label(missing, systemImage: "arrow.up.circle").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            Spacer()
            Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
            Button("Save") { save() }.keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent).disabled(draft.key == nil || action == nil || conflict != nil)
        }
        .controlSize(.large).padding(16)
    }

    private func save() {
        guard let key = draft.key, let action, let item = device else { return }
        let name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines), summary = draft.summary.trimmingCharacters(in: .whitespacesAndNewlines)
        let canBlock = key.canBlockWithMapping || key.blockableMouseButton != nil
        let saved = model.edit { config in
            guard let deviceID = model.savedID(for: item, in: &config), let index = config.configurations.firstIndex(where: { $0.id == config.activeConfiguration }) else { return }
            let title = name.isEmpty ? key.displayName : name
            let mappings = config.configurations[index].mappings
            let id = draft.original?.id ?? Config.identifier(from: title, avoiding: mappings.map(\.id))
            let mapping = Mapping(id: id, device: deviceID, key: key, name: title, gesture: draft.gesture, action: action, summary: summary.isEmpty ? nil : summary,
                                  blockOriginal: draft.blockOriginal && canBlock, onlyInApps: draft.onlyInApps, enabled: draft.original?.enabled ?? true)
            if let existing = mappings.firstIndex(where: { $0.id == id }) { config.configurations[index].mappings[existing] = mapping } else { config.configurations[index].mappings.append(mapping) }
        }
        if saved { model.selectedDeviceID = model.devices.first { $0.saved?.match == item.saved?.match && $0.saved != nil || $0.connected != nil && $0.connected?.id == item.connected?.id }?.id ?? model.selectedDeviceID; dismiss() }
    }
}

private struct PulsingKeycap: View {
    @State private var isPressed = false
    var body: some View {
        Keycap(symbol: "asterisk", size: 84, isLit: true)
            .scaleEffect(isPressed ? 0.93 : 1).shadow(color: Theme.coral.opacity(isPressed ? 0.2 : 0.5), radius: isPressed ? 6 : 20)
            .onAppear { withAnimation(.easeInOut(duration: 0.8).repeatForever()) { isPressed = true } }
    }
}

/// Which apps a key works in. Empty means all.
private struct AppList: View {
    @Binding var apps: [String]
    @State private var isPicking = false

    var body: some View {
        HStack {
            if apps.isEmpty { Text("Every app").foregroundStyle(.secondary) }
            ForEach(apps, id: \.self) { app in
                HStack(spacing: 4) {
                    AppIcon(app: app, size: 16)
                    Text(AppModel.appName(app)).lineLimit(1)
                    Button { apps.removeAll { $0 == app } } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Remove")
                }
                .padding(.horizontal, 7).padding(.vertical, 3).background(Theme.violet.opacity(0.13), in: .capsule)
            }
            Button(apps.isEmpty ? "Choose apps…" : "Add…") { isPicking = true }
                .popover(isPresented: $isPicking) {
                    AppPicker { app in
                        if let id = Bundle(url: app)?.bundleIdentifier, !apps.contains(id) { apps.append(id) }
                        isPicking = false
                    }
                }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
