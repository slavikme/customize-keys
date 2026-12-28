import KeysCore
import SwiftUI

struct KeysPage: View {
    @Bindable var model: AppModel
    @State private var editing: MappingDraft?

    private var selected: DeviceItem? { model.devices.first { $0.id == model.selectedDeviceID } }

    private var showsInfo: Bool { model.showsInfo && selected.flatMap(model.entry) != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // The room is for the device then.
            if !showsInfo { deviceStrip }
            if let selected {
                // By the device itself, because saving it for the first time gives it another id.
                DeviceDetail(model: model, item: selected, edit: { editing = $0 }).id(selected.connected?.id ?? selected.id)
            } else {
                ContentUnavailableView("No input devices found", systemImage: "keyboard", description: Text("Connect a keyboard, mouse or keypad and it will appear here."))
            }
        }
        .sheet(item: $editing) { MappingEditor(model: model, draft: $0) }
        // Its fields need the keys.
        .onChange(of: editing != nil) { if editing != nil { model.stopListening() } }
        .onDisappear { model.stopListening(); model.showsInfo = false; model.isPainting = false }
        .onChange(of: model.selectedDeviceID) { old, new in
            // Not when the same device was only saved.
            if !model.devices.contains(where: { $0.id == new && $0.connected != nil && "hw:\($0.connected!.id)" == old }) { model.selectedControls = []; model.isPainting = false; model.showsInfo = false; model.stopListening() }
        }
    }

    private var deviceStrip: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(model.devices) { item in
                    DeviceRow(item: item, count: model.mappings(for: item.id).count, lastUsed: model.activity[item.id], isSelected: item.id == model.selectedDeviceID) {
                        model.selectedDeviceID = item.id
                    }
                }
            }
            // Room for the glow.
            .padding(.horizontal, 24).padding(.vertical, 10)
        }
        .scrollIndicators(.never).fixedSize(horizontal: false, vertical: true)
        .padding(.top, 8)
        .help("Press any key or click. The device you used lights up.")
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
            HStack(spacing: 9) {
                Image(systemName: item.kind.symbol).font(.system(size: 14)).frame(width: 28, height: 28)
                    .foregroundStyle(glow > 0.4 ? .white : .primary)
                    .background { RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.07)); RoundedRectangle(cornerRadius: 8).fill(Theme.warm).opacity(min(1, glow * 1.4)) }
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.name).fontWeight(.medium).lineLimit(1).frame(maxWidth: 190, alignment: .leading).fixedSize()
                    Text(item.connected == nil ? "Not connected" : count == 0 ? item.kind.label : "\(count) customized \(count == 1 ? "key" : "keys")")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(.leading, 7).padding(.trailing, 12).padding(.vertical, 6)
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
    @State private var edits: LightingEdits
    @State private var confirmsForget = false
    @State private var paintColor = Color(red: 1, green: 0.45, blue: 0.36)
    @Environment(\.undoManager) private var undoManager

    init(model: AppModel, item: DeviceItem, edit: @escaping (MappingDraft) -> Void) {
        self.model = model; self.item = item; self.edit = edit
        _edits = State(initialValue: LightingEdits(model: model, item: item))
    }

    private var entry: DeviceLibrary.Entry? { model.entry(for: item) }

    var body: some View {
        let entry = entry, drawing = entry?.drawing(item.saved?.layout)
        Group {
            if model.showsInfo, let entry { DeviceInfoPage(model: model, entry: entry, item: item) } else { keys(entry, drawing) }
        }
        .padding(.horizontal, 24).padding(.top, model.showsInfo && entry != nil ? 14 : 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onDisappear { edits.finish() }
        .onChange(of: edits.shown?.on) { if edits.shown?.on == false { model.isPainting = false } }
        .confirmationDialog("Forget “\(item.name)”?", isPresented: $confirmsForget) {
            Button("Forget device and its keys", role: .destructive) { model.forget(item) }
        } message: { Text("This removes its customized keys from every configuration.") }
    }

    private func keys(_ entry: DeviceLibrary.Entry?, _ drawing: DeviceDrawing?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            header(entry)
            libraryProblems
            vendorNote(showsDrawing: drawing != nil && !model.showsList)
            if item.connected?.vendorState != nil { LightingCard(model: model, edits: edits) }
            if let entry, let drawing {
                toolbar(entry)
                if model.showsList { list } else { picture(drawing) }
            } else {
                list
                Link("Add a drawing of this device", destination: AppInfo.drawingGuide).font(.callout).padding(.bottom, 14)
            }
        }
    }

    // MARK: Drawing

    private func toolbar(_ entry: DeviceLibrary.Entry) -> some View {
        HStack(spacing: 12) {
            Picker("Show", selection: Binding(get: { model.showsList }, set: { model.stopListening(); model.showsList = $0 })) { Text("Drawing").tag(false); Text("List").tag(true) }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
            if entry.file.layouts.count > 1 {
                Picker("Key layout", selection: Binding(get: { entry.layout(item.saved?.layout)?.id ?? "" }, set: { model.setLayout($0, for: item) })) {
                    ForEach(entry.file.layouts, id: \.id) { Text($0.name).tag($0.id) }
                }
                .fixedSize()
            }
            Spacer(minLength: 0)
            if !model.showsList, item.connected != nil {
                Toggle(isOn: Binding(get: { model.isListening }, set: { $0 ? model.startListening() : model.stopListening() })) { Label("Listen", systemImage: "ear") }
                    .toggleStyle(.button).tint(model.isListening ? buttonColor : Theme.violet)
                    .disabled(!model.canListen).help(model.canListen ? "Press keys on your keyboard to pick them here. Until you stop, they do nothing else" : "The app can't see your keys until you allow Input Monitoring")
            }
            if !model.showsList, !edits.lightable.isEmpty {
                if model.isPainting {
                    ColorPicker("Paint color", selection: $paintColor, supportsOpacity: false).labelsHidden().disabled(model.isErasing)
                    Toggle(isOn: Bindable(model).isErasing) { Label("Eraser", systemImage: "eraser") }.toggleStyle(.button).tint(model.isErasing ? buttonColor : Theme.violet).help("Return keys to the color for all keys")
                }
                Toggle(isOn: Bindable(model).isPainting) { Label("Paint", systemImage: "paintbrush") }.toggleStyle(.button).tint(model.isPainting ? buttonColor : Theme.violet)
                    .disabled(edits.shown?.on != true).help(edits.shown?.on == true ? "Color keys by clicking or dragging. ⌘Z undoes a stroke" : "Turn the lighting on to paint")
            }
        }
        .frame(height: 26)
    }

    private var mode: DrawingMode? {
        if model.isListening { return .listening(isSilencing: model.isSilencing) }
        guard model.isPainting, edits.shown?.on == true, !edits.lightable.isEmpty else { return nil }
        return model.isErasing ? .erasing : .painting
    }

    private var buttonColor: Color { mode?.buttonColor ?? Theme.violet }

    /// The details go below, or to the right where that leaves a bigger drawing: in a wide but short window.
    private func picture(_ drawing: DeviceDrawing) -> some View {
        GeometryReader { place in
            // Always keeps room for a mode's label, so that turning one on doesn't resize the drawing.
            let shape = drawing.bounds.width / drawing.bounds.height, height = place.size.height - ModeFrame<EmptyView>.labelHeight
            let below = min(place.size.width, max(height - 100, 120) * shape), beside = min(place.size.width - 320, (height - ModeFrame<EmptyView>.gap - 14) * shape)
            if place.size.width >= 950, beside > below {
                HStack(alignment: .top, spacing: 20) {
                    framed(drawing, width: beside)
                    details(drawing).frame(maxWidth: .infinity)
                }
            } else {
                VStack(spacing: 10) {
                    framed(drawing, width: below)
                    details(drawing).frame(width: max(below, min(place.size.width, 700)))
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func framed(_ drawing: DeviceDrawing, width: CGFloat) -> some View {
        ModeFrame(mode: mode, stop: { model.stopListening(); model.isPainting = false }) {
            interactive(drawing).frame(width: width, height: width * drawing.bounds.height / drawing.bounds.width)
        }
        .frame(width: width)
    }

    private func details(_ drawing: DeviceDrawing) -> some View {
        ScrollView {
            ControlDetails(model: model, edits: edits, controls: drawing.controls.filter { model.selectedControls.contains($0.id) }, edit: edit).padding(.bottom, 16)
        }
    }

    private func interactive(_ drawing: DeviceDrawing) -> some View {
        let used = Set(model.mappings(for: item.id).filter(\.enabled).map(\.key)), device = item.connected?.id
        let isPainting = mode == .painting || mode == .erasing
        let color = model.isErasing ? nil : Lighting.RGB(paintColor)
        return InteractiveDrawing(
            drawing: drawing, colors: edits.colors(of: drawing.controls),
            customized: Set(drawing.controls.filter { $0.key.map(used.contains) == true }.map(\.id)),
            unavailable: Set(drawing.controls.filter { model.unavailable($0, on: item) != nil }.map(\.id)),
            held: { device.map { model.held.keys(on: $0) } ?? [] },
            isListening: model.isListening, describe: describe, selection: Bindable(model).selectedControls,
            open: { control in
                if let key = control.key, model.reasonNotCustomizable(control, on: item) == nil { edit(MappingDraft(key: key, on: item)) }
            },
            paint: isPainting ? { keys, ended in
                edits.preview(keys, color)
                if ended { edits.finishStroke(undo: undoManager) }
            } : nil,
            lightable: edits.lightable)
    }

    private func describe(_ control: DeviceDrawing.Control) -> String {
        let count = model.mappings(of: control, on: item).count
        let actions = model.reasonNotCustomizable(control, on: item) ?? (count == 0 ? "No actions" : count == 1 ? "1 action" : "\(count) actions")
        guard let key = control.key, edits.lightable.contains(key), let lighting = edits.shown, lighting.on else { return actions }
        return "\(actions), \(lighting.keys[key].map { "own color \($0.text)" } ?? "color for all keys")"
    }

    /// Drawings of the user's own that can't be used, since nothing else would say why they are missing.
    private var libraryProblems: some View {
        ForEach(model.library.problems, id: \.folder) { problem in
            note("exclamationmark.triangle.fill", .orange, "The drawing in “\(problem.folder)” can't be used: \(problem.message)")
        }
    }

    // MARK: List

    @ViewBuilder private var list: some View {
        let mappings = model.mappings(for: item.id)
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

    private func header(_ entry: DeviceLibrary.Entry?) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    CommitField(placeholder: item.connected?.detectedName ?? "Device name", value: item.name, hugsText: true, started: model.stopListening) { model.rename(item, to: $0) }
                        .textFieldStyle(.plain).font(.system(.title2, design: .rounded, weight: .bold)).help("Click to give this device your own name")
                    Image(systemName: "pencil").foregroundStyle(.tertiary)
                    Spacer(minLength: 0)
                }
                if let detected = item.connected?.detectedName, detected != item.name { Text(detected).font(.callout).foregroundStyle(.secondary).lineLimit(1) }
            }
            if entry != nil {
                Button { model.showsInfo = true } label: { Image(systemName: "info.circle").frame(width: 16, height: 16) }
                    .controlSize(.large).help("About this \(item.kind.label.lowercased())").accessibilityLabel("About this \(item.kind.label.lowercased())")
            }
            if item.saved != nil {
                Menu { Button("Forget this device…", role: .destructive) { confirmsForget = true } } label: { MoreIcon() }
                    .menuStyle(.button).menuIndicator(.hidden).fixedSize().controlSize(.large)
            }
            Button { edit(MappingDraft()) } label: { Label("Add a key", systemImage: "plus") }
                .buttonStyle(.borderedProminent).controlSize(.large)
        }
    }

    @ViewBuilder private func vendorNote(showsDrawing: Bool) -> some View {
        switch item.connected?.vendorState {
        case .active:
            // The drawing shows this by itself.
            if !showsDrawing { note("checkmark.seal.fill", .green, item.connected?.turnsRoller == true ? "Special keys are unlocked, including M1 to M4, AI, Copilot and the roller."
                : "Special keys are unlocked, including M1 to M4, AI and Copilot. Use the cable to customize turning the roller.") }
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
        Label { Text(text).foregroundStyle(.secondary) } icon: { Image(systemName: symbol).foregroundStyle(color) }.font(.callout).fixedSize(horizontal: false, vertical: true)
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

struct MappingRow: View {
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
