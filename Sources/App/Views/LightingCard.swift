import KeysCore
import SwiftUI

/// The lighting of one device as it is being changed. The card, the drawing and Undo all use this one,
/// so they always show the same. Nothing is sent until the user changes something.
@Observable
final class LightingEdits {
    @ObservationIgnored private let model: AppModel
    @ObservationIgnored private let original: DeviceItem
    /// Follows the controls at once. Saved a moment after the last change, since dragging makes many.
    private var draft: Lighting?
    @ObservationIgnored private var saving: Task<Void, Never>?
    @ObservationIgnored private var beforeStroke: (lighting: Lighting, color: Lighting.RGB)?
    @ObservationIgnored private weak var undo: UndoManager?

    init(model: AppModel, item: DeviceItem) { self.model = model; original = item }

    /// As it is now. A device that wasn't saved before gets another id once it is.
    var item: DeviceItem {
        model.devices.first { $0.id == original.id || ($0.connected != nil && $0.connected?.id == original.connected?.id) } ?? original
    }
    var status: LightingStatus {
        let device = item.connected
        return device.flatMap { model.lightingNow[$0.id] } ?? (device?.vendorState == .failed ? .unreadable : .reading)
    }
    private var now: CurrentLighting? { if case .known(let now) = status { now } else { nil } }
    var shown: Lighting? { draft ?? Lighting.shown(chosen: item.saved?.lighting, now: now) }
    /// The color for all keys that is really lit, unless the user is choosing one right now.
    var color: Lighting.RGB? { draft?.color ?? shown?.steadyColor(now: now) }
    /// Keys that can have a color of their own.
    var lightable: Set<KeyID> { Set(model.keyLights(for: item)?.positions.keys.map(\.self) ?? []) }

    /// How each of these keys is lit on screen. Empty with the lights off, or while the device shows its own effect.
    func colors(of controls: [DeviceDrawing.Control]) -> [String: Lighting.RGB] {
        guard item.connected?.vendorState != nil, let shown else { return [:] }
        let now = draft?.color == nil ? now : nil, lightable = lightable
        return Dictionary(uniqueKeysWithValues: controls.compactMap { control in
            guard control.key.map(lightable.contains) ?? true else { return nil }
            return shown.screenColor(of: control.key, now: now).map { (control.id, $0) }
        })
    }

    func change(_ body: (inout Lighting) -> Void) {
        guard let shown else { return }
        var lighting = shown
        body(&lighting)
        guard lighting != shown else { return }
        draft = lighting
        saving?.cancel()
        saving = Task {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            save()
        }
    }

    /// A nil color returns the keys to the color for all keys.
    func setColor(_ color: Lighting.RGB?, for keys: Set<KeyID>) {
        let base = self.color ?? .white
        change { $0 = $0.painting(keys, color, base: base) }
    }

    /// Saves what is still waiting.
    func save() {
        saving?.cancel()
        if let draft { model.setLighting(draft, for: item) }
        draft = nil
    }

    func stopManaging() { saving?.cancel(); draft = nil; model.setLighting(nil, for: item) }

    // MARK: Painting

    /// Shows a stroke that isn't finished. Only the last one of a stroke is saved.
    func preview(_ keys: Set<KeyID>, _ color: Lighting.RGB?) {
        guard let start = beforeStroke ?? shown.map({ ($0, self.color ?? .white) }) else { return }
        beforeStroke = start
        saving?.cancel()
        draft = start.lighting.painting(keys, color, base: start.color)
    }

    func finishStroke(undo: UndoManager?) {
        guard let start = beforeStroke else { return }
        beforeStroke = nil
        let isChanged = shown != start.lighting
        save()
        if isChanged { remember(start.lighting.painting([], start.color, base: start.color), undo) }
    }

    /// Lets Undo return to these colors. Doing so remembers the current ones, for Redo.
    private func remember(_ lighting: Lighting, _ undo: UndoManager?) {
        self.undo = undo
        undo?.registerUndo(withTarget: self) { edits in
            guard var next = edits.shown else { return }
            let before = next
            next.color = lighting.color; next.keys = lighting.keys
            edits.draft = next
            edits.save()
            edits.remember(before, undo)
        }
        undo?.setActionName("Paint")
    }

    /// The undo manager doesn't keep this object alive, so it must not outlive what it registered.
    func finish() { beforeStroke = nil; save(); undo?.removeAllActions(withTarget: self) }
}

struct LightingCard: View {
    let model: AppModel
    let edits: LightingEdits

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: edits.shown?.on == false ? "lightbulb.slash" : "lightbulb").foregroundStyle(.secondary).frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text("Lighting").fontWeight(.semibold)
                if let note { Text(note.text).font(.caption).foregroundStyle(note.isProblem ? .orange : .secondary).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 8)
            if let lighting = edits.shown { controls(lighting) }
            if edits.status == .unreadable { Button("Try again") { model.refreshLighting() } }
            if edits.item.saved?.lighting != nil {
                Menu {
                    if edits.shown?.keys.isEmpty == false { Button("Use one color for all keys") { edits.change { $0.keys = [:] } } }
                    Button("Stop managing the lighting") { edits.stopManaging() }
                } label: { MoreIcon() }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            }
        }
        .card(padding: 11)
    }

    private var note: (text: String, isProblem: Bool)? {
        if edits.item.connected?.lightingFailed == true { return ("The keyboard didn't accept it. Unplug it and plug it in again.", true) }
        switch edits.status {
        case .reading where model.permissions.inputMonitoring != .granted:
            return ("Needs “\(PermissionService.settingsName(.inputMonitoring))” to read the brightness.", true)
        case .reading: return ("Reading the brightness…", false)
        case .unreadable: return (edits.shown == nil ? "The brightness couldn't be read." : "The brightness couldn't be read. This is your last setting.", true)
        case .known: return edits.shown?.on == true && edits.color == nil ? ("Keyboard's own effect", false) : nil
        }
    }

    @ViewBuilder private func controls(_ lighting: Lighting) -> some View {
        if lighting.on {
            if let color = edits.color {
                ColorPicker("Color", selection: Binding(get: { Color(color) }, set: { color in edits.change { $0.color = Lighting.RGB(color) } }), supportsOpacity: false)
                    .labelsHidden().help("Color").accessibilityLabel("Lighting color")
            } else {
                Button("Set color") { edits.change { $0.color = .white } }.fixedSize().help("Replace the effect with one steady color")
            }
            Image(systemName: "sun.max").foregroundStyle(.secondary).accessibilityHidden(true)
            Slider(value: Binding(get: { Double(lighting.brightness) }, set: { value in edits.change { $0.brightness = Int(value.rounded()) } }), in: 1...100)
                .frame(width: 120).help("Brightness").accessibilityLabel("Brightness")
            Text("\(lighting.brightness)%").monospacedDigit().foregroundStyle(.secondary).frame(width: 40, alignment: .trailing)
        } else {
            Text("Off").foregroundStyle(.secondary)
        }
        Toggle("Lighting", isOn: Binding(get: { lighting.on }, set: { on in edits.change { $0.on = on } })).toggleStyle(.switch).controlSize(.small).labelsHidden()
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
