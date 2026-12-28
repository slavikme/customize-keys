import KeysCore
import SwiftUI

struct KeysPage: View {
    @Bindable var model: AppModel
    @State private var editing: MappingDraft?

    private var selected: DeviceItem? { model.devices.first { $0.id == model.selectedDeviceID } }

    var body: some View {
        HStack(spacing: 0) {
            deviceList.frame(width: 262)
            Divider().padding(.vertical, 20)
            if let selected {
                DeviceDetail(model: model, item: selected, edit: { editing = $0 }).id(selected.id)
            } else {
                ContentUnavailableView("No input devices found", systemImage: "keyboard", description: Text("Connect a keyboard, mouse or keypad and it will appear here."))
            }
        }
        .sheet(item: $editing) { MappingEditor(model: model, draft: $0) }
    }

    private var deviceList: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Your devices").font(.system(.title3, design: .rounded, weight: .bold))
            Text("Press any key or click. The device you used lights up.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).padding(.top, 2).padding(.bottom, 14)
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(model.devices) { item in
                        DeviceRow(item: item, count: model.mappings(for: item.id).count, lastUsed: model.activity[item.id], isSelected: item.id == model.selectedDeviceID) {
                            model.selectedDeviceID = item.id
                        }
                    }
                }
                .padding(2)
            }
        }
        .padding(.leading, 24).padding(.trailing, 14).padding(.vertical, 20)
    }
}

private struct DeviceRow: View {
    let item: DeviceItem
    let count: Int
    let lastUsed: Date?
    let isSelected: Bool
    let select: () -> Void

    static let fade: TimeInterval = 3

    var body: some View {
        // Redraws only while there is a glow to fade.
        TimelineView(.animation(minimumInterval: 1 / 30, paused: lastUsed.map { Date.now.timeIntervalSince($0) > Self.fade } ?? true)) { context in
            row(glow: lastUsed.map { max(0, 1 - context.date.timeIntervalSince($0) / Self.fade) } ?? 0)
        }
        .id(lastUsed)
    }

    private func row(glow: Double) -> some View {
        Button(action: select) {
            HStack(spacing: 11) {
                Image(systemName: item.kind.symbol).font(.system(size: 17)).frame(width: 34, height: 34)
                    .foregroundStyle(glow > 0.4 ? .white : .primary)
                    .background { RoundedRectangle(cornerRadius: 9).fill(Color.primary.opacity(0.07)); RoundedRectangle(cornerRadius: 9).fill(Theme.warm).opacity(min(1, glow * 1.4)) }
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.name).fontWeight(.medium).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    Text(item.connected == nil ? "Not connected" : count == 0 ? item.kind.label : "\(count) customized \(count == 1 ? "key" : "keys")")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(9)
            .background(isSelected ? Theme.violet.opacity(0.14) : Theme.card, in: .rect(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(isSelected ? Theme.violet.opacity(0.5) : Theme.line))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.coral, lineWidth: 2).opacity(glow))
            .shadow(color: Theme.coral.opacity(0.55 * glow), radius: 9)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .opacity(item.connected == nil ? 0.6 : 1)
        .help(item.connected?.detectedName ?? item.name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct DeviceDetail: View {
    let model: AppModel
    let item: DeviceItem
    let edit: (MappingDraft) -> Void
    @State private var confirmsForget = false
    @State private var showsInfo = false

    var body: some View {
        let mappings = model.mappings(for: item.id)
        VStack(alignment: .leading, spacing: 14) {
            header
            vendorNote
            if item.connected?.vendorState != nil { LightingCard(model: model, item: item) }
            if mappings.isEmpty { empty } else {
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(mappings) { mapping in
                            MappingRow(model: model, mapping: mapping) { edit(MappingDraft(mapping)) }
                        }
                    }
                    .padding(.bottom, 20)
                }
            }
        }
        .padding(.horizontal, 24).padding(.top, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .confirmationDialog("Forget “\(item.name)”?", isPresented: $confirmsForget) {
            Button("Forget device and its keys", role: .destructive) { model.forget(item) }
        } message: { Text("This removes its customized keys from every configuration.") }
    }

    private var header: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    CommitField(placeholder: item.connected?.detectedName ?? "Device name", value: item.name, hugsText: true) { model.rename(item, to: $0) }
                        .textFieldStyle(.plain).font(.system(.title2, design: .rounded, weight: .bold)).help("Click to give this device your own name")
                    Image(systemName: "pencil").foregroundStyle(.tertiary)
                    Spacer(minLength: 0)
                }
                if let detected = item.connected?.detectedName, detected != item.name { Text(detected).font(.callout).foregroundStyle(.secondary).lineLimit(1) }
            }
            if let entry = model.entry(for: item) {
                Button { showsInfo = true } label: { Image(systemName: "info.circle").frame(width: 16, height: 16) }
                    .controlSize(.large).help("About this \(item.kind.label.lowercased())").accessibilityLabel("About this \(item.kind.label.lowercased())")
                    .sheet(isPresented: $showsInfo) { DeviceInfoSheet(entry: entry, item: item) }
            }
            if item.saved != nil {
                Menu { Button("Forget this device…", role: .destructive) { confirmsForget = true } } label: { MoreIcon() }
                    .menuStyle(.button).menuIndicator(.hidden).fixedSize().controlSize(.large)
            }
            Button { edit(MappingDraft()) } label: { Label("Add a key", systemImage: "plus") }
                .buttonStyle(.borderedProminent).controlSize(.large)
        }
    }

    @ViewBuilder private var vendorNote: some View {
        switch item.connected?.vendorState {
        case .active: note("checkmark.seal.fill", .green, item.connected?.turnsRoller == true ? "Special keys are unlocked, including M1 to M4, AI, Copilot and the roller."
                : "Special keys are unlocked, including M1 to M4, AI and Copilot. Use the cable to customize turning the roller.")
            if item.connected?.rollerScrolls == true {
                note("exclamationmark.triangle.fill", .orange, "macOS didn't let the app take over the roller, so turning it also scrolls. Quit any other keyboard software, then pause and resume \(AppInfo.name).")
            }
        case .starting: note("hourglass", .secondary, "Unlocking this keyboard's special keys…")
        case .failed: note("exclamationmark.triangle.fill", .orange, "The special keys couldn't be unlocked. Unplug the keyboard, plug it in again, and quit any Razer software.")
        default:
            if item.connected?.hardware.vendorID == RazerProtocol.vendorID, item.connected?.transport?.contains("Bluetooth") == true {
                note("info.circle", .secondary, "Over Bluetooth, only ordinary keys are available. Use the cable or the dongle for the special keys.")
            }
        }
    }

    private func note(_ symbol: String, _ color: Color, _ text: String) -> some View {
        Label { Text(text).foregroundStyle(.secondary) } icon: { Image(systemName: symbol).foregroundStyle(color) }.font(.callout)
    }

    private var empty: some View {
        VStack(spacing: 14) {
            HStack(spacing: 8) { Keycap(text: "M1", size: 52); Image(systemName: "arrow.right").foregroundStyle(.tertiary); Keycap(symbol: "sparkles", size: 52, isLit: true) }
            Text("No customized keys yet").font(.system(.title3, design: .rounded, weight: .semibold))
            Text("Choose Add a key, press the key you want, then pick what it should do.")
                .foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 320)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).padding(.bottom, 60)
    }
}

/// Shows what the keyboard's lights are really doing. Nothing is sent until the user changes something.
private struct LightingCard: View {
    let model: AppModel
    let item: DeviceItem
    /// Follows the controls at once. Saved a moment after the last change, since dragging makes many.
    @State private var draft: Lighting?
    @State private var saving: Task<Void, Never>?
    @State private var isColoringKeys = false

    private var status: LightingStatus {
        item.connected.flatMap { model.lightingNow[$0.id] } ?? (item.connected?.vendorState == .failed ? .unreadable : .reading)
    }
    private var now: CurrentLighting? { if case .known(let now) = status { now } else { nil } }
    private var shown: Lighting? { draft ?? Lighting.shown(chosen: item.saved?.lighting, now: now) }
    /// What is really lit, unless the user is choosing a colour right now.
    private var color: Lighting.RGB? { draft?.color ?? (now == nil || now?.showsKeyColors == true ? shown?.color : now?.color) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            main
            if model.keyLights(for: item) != nil, let shown, shown.on {
                HStack(spacing: 12) {
                    Image(systemName: "keyboard").foregroundStyle(.secondary).frame(width: 18)
                    Text(shown.keys.isEmpty ? "All keys have the same color" : shown.keys.count == 1 ? "1 key has its own color" : "\(shown.keys.count) keys have their own color").foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    Button("Key colors…") { isColoringKeys = true }
                }
            }
        }
        .card(padding: 11)
        .sheet(isPresented: $isColoringKeys) {
            if let lights = model.keyLights(for: item), let shown {
                KeyColorsSheet(lights: lights, lighting: Lighting(on: shown.on, color: color, brightness: shown.brightness, keys: shown.keys)) { keys in
                    // The other keys keep the colour they have now.
                    change { $0.keys = keys; $0.color = $0.color ?? color ?? .white }
                }
            }
        }
        .onDisappear { if let draft { saving?.cancel(); model.setLighting(draft, for: item) } }
    }

    private var main: some View {
        HStack(spacing: 12) {
            Image(systemName: shown?.on == false ? "lightbulb.slash" : "lightbulb").foregroundStyle(.secondary).frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text("Lighting").fontWeight(.semibold)
                if let note { Text(note.text).font(.caption).foregroundStyle(note.isProblem ? .orange : .secondary).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 8)
            if let lighting = shown { controls(lighting) }
            if status == .unreadable { Button("Try again") { model.refreshLighting() } }
            if item.saved?.lighting != nil {
                Menu { Button("Stop managing the lighting") { saving?.cancel(); draft = nil; model.setLighting(nil, for: item) } } label: { MoreIcon() }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            }
        }
    }

    private var note: (text: String, isProblem: Bool)? {
        if item.connected?.lightingFailed == true { return ("The keyboard didn't accept it. Unplug it and plug it in again.", true) }
        switch status {
        case .reading where model.permissions.inputMonitoring != .granted:
            return ("Needs “\(PermissionService.settingsName(.inputMonitoring))” to read the brightness.", true)
        case .reading: return ("Reading the brightness…", false)
        case .unreadable: return (shown == nil ? "The brightness couldn't be read." : "The brightness couldn't be read. This is your last setting.", true)
        case .known: return shown?.on == true && color == nil ? ("Keyboard's own effect", false) : nil
        }
    }

    @ViewBuilder private func controls(_ lighting: Lighting) -> some View {
        if lighting.on {
            if let color {
                ColorPicker("Color", selection: Binding(get: { Color(color) }, set: { color in change { $0.color = Lighting.RGB(color) } }), supportsOpacity: false)
                    .labelsHidden().help("Color").accessibilityLabel("Lighting color")
            } else {
                Button("Set color") { change { $0.color = .white } }.fixedSize().help("Replace the effect with one steady color")
            }
            Image(systemName: "sun.max").foregroundStyle(.secondary).accessibilityHidden(true)
            Slider(value: Binding(get: { Double(lighting.brightness) }, set: { value in change { $0.brightness = Int(value.rounded()) } }), in: 1...100)
                .frame(width: 120).help("Brightness").accessibilityLabel("Brightness")
            Text("\(lighting.brightness)%").monospacedDigit().foregroundStyle(.secondary).frame(width: 40, alignment: .trailing)
        } else {
            Text("Off").foregroundStyle(.secondary)
        }
        Toggle("Lighting", isOn: Binding(get: { lighting.on }, set: { on in change { $0.on = on } })).toggleStyle(.switch).controlSize(.small).labelsHidden()
    }

    private func change(_ body: (inout Lighting) -> Void) {
        guard let shown else { return }
        var lighting = shown
        body(&lighting)
        guard lighting != shown else { return }
        draft = lighting
        saving?.cancel()
        saving = Task {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            model.setLighting(lighting, for: item)
            draft = nil
        }
    }
}

extension Color {
    init(_ rgb: Lighting.RGB) { self.init(.sRGB, red: Double(rgb.red) / 255, green: Double(rgb.green) / 255, blue: Double(rgb.blue) / 255) }
}

extension Lighting.RGB {
    init(_ color: Color) {
        let color = NSColor(color).usingColorSpace(.sRGB) ?? .white
        func byte(_ value: CGFloat) -> UInt8 { UInt8((min(max(value, 0), 1) * 255).rounded()) }
        self.init(red: byte(color.redComponent), green: byte(color.greenComponent), blue: byte(color.blueComponent))
    }
}

private struct MappingRow: View {
    let model: AppModel
    let mapping: Mapping
    let edit: () -> Void
    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 14) {
            Button(action: edit) {
                HStack(spacing: 14) {
                    Keycap(text: mapping.key.capLabel)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(mapping.name).fontWeight(.semibold).lineLimit(1)
                            if mapping.gesture != .press { tag(mapping.gesture.label) }
                            if !mapping.onlyInApps.isEmpty { tag("Only in " + mapping.onlyInApps.map(AppModel.appName).joined(separator: ", ")) }
                        }
                        Label(model.summary(mapping), systemImage: mapping.action.kind.symbol).font(.callout).foregroundStyle(.secondary).lineLimit(2)
                    }
                    Spacer(minLength: 8)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            Toggle("On", isOn: Binding(get: { mapping.enabled }, set: { on in change { $0.enabled = on } })).toggleStyle(.switch).controlSize(.small).labelsHidden()
                .help(mapping.enabled ? "Turn this key off" : "Turn this key on")
            Menu {
                Button("Edit…", action: edit)
                Button("Duplicate…") { duplicate() }
                Divider()
                Button("Delete", role: .destructive) { _ = model.editActive { $0.mappings.removeAll { $0.id == mapping.id } } }
            } label: { MoreIcon() }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        }
        .card(padding: 11)
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.violet.opacity(isHovering ? 0.5 : 0)))
        .opacity(mapping.enabled ? 1 : 0.55)
        .onHover { isHovering = $0 }
    }

    private func change(_ body: (inout Mapping) -> Void) {
        _ = model.editActive { configuration in
            guard let index = configuration.mappings.firstIndex(where: { $0.id == mapping.id }) else { return }
            body(&configuration.mappings[index])
        }
    }

    /// Starts from a gesture this key doesn't use yet, so the copy is useful straight away.
    private func duplicate() {
        _ = model.editActive { configuration in
            guard let index = configuration.mappings.firstIndex(where: { $0.id == mapping.id }) else { return }
            var copy = mapping
            let used = configuration.mappings.filter { $0.device == mapping.device && $0.key == mapping.key }.map(\.gesture)
            copy.gesture = Gesture.allCases.first { !used.contains($0) && !(mapping.key.isMomentary && $0 == .hold) } ?? mapping.gesture
            copy.id = Config.identifier(from: "\(mapping.name) \(copy.gesture.rawValue)", avoiding: configuration.mappings.map(\.id))
            copy.enabled = false
            configuration.mappings.insert(copy, at: index + 1)
        }
    }

    private func tag(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(Theme.violet).padding(.horizontal, 6).padding(.vertical, 1.5)
            .background(Theme.violet.opacity(0.13), in: .capsule).lineLimit(1)
    }
}

extension KeyID {
    /// A label short enough for a keycap.
    var capLabel: String {
        switch self {
        case .usage(Self.buttonPage, let usage): "B\(usage)"
        case .step(1, 0x38, let value): value > 0 ? "↑" : "↓"
        case .step(0x0C, _, let value): value > 0 ? "→" : "←"
        case .vendor(_, "rollerUp"): "↑"
        case .vendor(_, "rollerDown"): "↓"
        case .vendor(_, "rollerPress"): "◉"
        case .vendor(_, "playPause"), .usage(Self.consumerPage, 0xCD): "⏯"
        case .vendor(_, "next"), .usage(Self.consumerPage, 0xB5): "⏭"
        case .vendor(_, "previous"), .usage(Self.consumerPage, 0xB6): "⏮"
        case .report: "✦"
        default: displayName
        }
    }
}
