import KeysCore
import SwiftUI

/// Colours for single keys, picked on a drawing of the keyboard's lights.
struct KeyColorsSheet: View {
    let lights: KeyLights
    let lighting: Lighting
    let change: ([KeyID: Lighting.RGB]) -> Void
    @State var selected: KeyID?
    @Environment(\.dismiss) private var dismiss

    private var base: Lighting.RGB { lighting.color ?? .white }
    /// Columns with a key in them, so gaps in the wiring don't leave gaps on screen.
    private var columns: [Int] { (0..<lights.columns).filter { column in lights.rows.contains { $0[column] != nil } } }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 18) {
                PageHeader(title: "Key colors", subtitle: "Pick a key, then its color. The other keys keep the color for all keys.")
                VStack(spacing: 4) {
                    ForEach(lights.rows.indices, id: \.self) { row in
                        HStack(spacing: 4) { ForEach(columns, id: \.self) { cell(lights.rows[row][$0]) } }
                    }
                }
                HStack(spacing: 12) {
                    if let selected {
                        Text(selected.displayName).fontWeight(.semibold)
                        ColorPicker("Color of \(selected.displayName)", selection: Binding(
                            get: { Color(lighting.keys[selected] ?? base) }, set: { set(selected, Lighting.RGB($0)) }), supportsOpacity: false).labelsHidden()
                        if lighting.keys[selected] != nil { Button("Use the color for all keys") { set(selected, nil) } }
                    } else {
                        Text("No key picked").foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .frame(height: 28)
                .card(padding: 11)
            }
            .padding(24)
            Divider()
            HStack {
                Button("Reset all keys") { change([:]) }.disabled(lighting.keys.isEmpty)
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
            }
            .controlSize(.large).padding(16)
        }
        .fixedSize()
        .background(Theme.page)
        .tint(Theme.violet)
    }

    private func set(_ key: KeyID, _ color: Lighting.RGB?) {
        var keys = lighting.keys
        guard keys[key] != color else { return }
        keys[key] = color
        change(keys)
    }

    @ViewBuilder private func cell(_ key: KeyID?) -> some View {
        if let key {
            let color = lighting.keys[key] ?? base
            Button { selected = key } label: {
                Text(key.smallLabel).font(.system(size: 11, weight: .semibold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.5)
                    .foregroundStyle(color.isBright ? .black : .white).padding(.horizontal, 2)
                    .frame(width: 32, height: 32)
                    .background(Color(color), in: .rect(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.line))
                    .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Theme.violet, lineWidth: 2).padding(-3).opacity(selected == key ? 1 : 0))
                    .contentShape(.rect)
            }
            .buttonStyle(.plain).help(key.displayName)
            .accessibilityLabel(key.displayName).accessibilityValue(lighting.keys[key] == nil ? "Color for all keys" : "Own color")
            .accessibilityAddTraits(selected == key ? .isSelected : [])
        } else {
            Color.clear.frame(width: 32, height: 32)
        }
    }
}

private extension Lighting.RGB {
    /// Whether dark text is easier to read on it.
    var isBright: Bool { 0.299 * Double(red) + 0.587 * Double(green) + 0.114 * Double(blue) > 140 }
}

private extension KeyID {
    /// What is printed on the key, short enough for a small square.
    var smallLabel: String {
        guard case .usage(Self.keyboardPage, let usage) = self else {
            return ["razer.fn": "fn", "razer.wireless": "2.4", "razer.bluetooth": "BT", "razer.battery": "bat", "razer.copilot": "cop"][description] ?? capLabel
        }
        let symbols: [UInt32: String] = [
            0x28: "↩", 0x29: "esc", 0x2A: "⌫", 0x2B: "⇥", 0x2C: "␣", 0x2D: "-", 0x2E: "=", 0x31: "\\", 0x33: ";", 0x34: "'", 0x35: "`", 0x36: ",", 0x37: ".", 0x38: "/",
            0x39: "⇪", 0x46: "prt", 0x47: "scr", 0x48: "pse", 0x49: "ins", 0x4A: "↖", 0x4B: "⇞", 0x4C: "⌦", 0x4D: "↘", 0x4E: "⇟", 0x4F: "→", 0x50: "←", 0x51: "↓", 0x52: "↑",
            0x53: "num", 0x58: "⌤", 0x64: "iso", 0x65: "☰", 0xE0: "⌃", 0xE1: "⇧", 0xE2: "⌥", 0xE3: "⌘", 0xE4: "⌃", 0xE5: "⇧", 0xE6: "⌥", 0xE7: "⌘",
        ]
        return symbols[usage] ?? displayName.replacingOccurrences(of: "Keypad ", with: "")
    }
}
