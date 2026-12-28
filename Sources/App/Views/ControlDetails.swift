import KeysCore
import SwiftUI

/// What the keys picked on the drawing do, and their color.
struct ControlDetails: View {
    let model: AppModel
    let edits: LightingEdits
    let controls: [DeviceDrawing.Control]
    let edit: (MappingDraft) -> Void

    private var item: DeviceItem { edits.item }
    private var only: DeviceDrawing.Control? { controls.count == 1 ? controls.first : nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if controls.isEmpty { hint } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) { title; Spacer(minLength: 8); color; addButton }
                    VStack(alignment: .leading, spacing: 10) { HStack(spacing: 12) { title; Spacer(minLength: 0) }; color; addButton }
                }
                if let only { actions(of: only) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var hint: some View {
        HStack(spacing: 10) {
            Image(systemName: model.isListening ? "ear" : model.isPainting ? "paintbrush" : "cursorarrow.click").foregroundStyle(.secondary)
            Text(model.isListening ? "Press a key on your keyboard to pick it. Hold one and press others to pick several." : model.isPainting ? "⌘Z undoes a stroke. Turn Paint off to pick keys again." : edits.lightable.isEmpty ? "Click a key to choose what it does." : "Click a key to choose what it does and its color. Hold ⌘ to pick several.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 4)
    }

    private var title: some View {
        HStack(spacing: 10) {
            if let only { Keycap(text: only.key?.capLabel ?? only.name, size: 34) }
            Text(only?.name ?? "\(controls.count) keys").font(.system(.title3, design: .rounded, weight: .bold)).lineLimit(1).fixedSize()
        }
    }

    // MARK: Actions

    @ViewBuilder private var addButton: some View {
        if let only, let key = only.key, model.reasonNotCustomizable(only, on: item) == nil {
            Button { edit(MappingDraft(key: key, on: item)) } label: { Label("Add an action", systemImage: "plus") }.fixedSize()
        }
    }

    @ViewBuilder private func actions(of control: DeviceDrawing.Control) -> some View {
        let mappings = model.mappings(of: control, on: item)
        if let reason = model.reasonNotCustomizable(control, on: item) {
            Label { Text(reason).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: "info.circle").foregroundStyle(.secondary) }
        } else if mappings.isEmpty { Text("Does its usual job.").foregroundStyle(.secondary) }
        ForEach(mappings) { mapping in MappingRow(model: model, mapping: mapping) { edit(MappingDraft(mapping)) } }
    }

    // MARK: Color

    @ViewBuilder private var color: some View {
        let keys = Set(controls.compactMap(\.key)).intersection(edits.lightable)
        if !keys.isEmpty, let lighting = edits.shown {
            if lighting.on {
                HStack(spacing: 8) {
                    if keys.contains(where: { lighting.keys[$0] != nil }) {
                        Button("Use the color for all keys") { edits.setColor(nil, for: keys) }.fixedSize()
                    }
                    let current = keys.sorted { $0.description < $1.description }.lazy.compactMap { lighting.keys[$0] }.first ?? edits.color ?? .white
                    ColorPicker("Color", selection: Binding(get: { Color(current) }, set: { edits.setColor(Lighting.RGB($0), for: keys) }), supportsOpacity: false)
                        .fixedSize().accessibilityLabel(only.map { "Color of \($0.name)" } ?? "Color of \(keys.count) keys")
                }
            } else { Text("Turn the lighting on to change colors.").font(.callout).foregroundStyle(.secondary).fixedSize() }
        }
    }
}

extension MappingDraft {
    /// A new action for a key that is already known.
    init(key: KeyID, on item: DeviceItem) { self.key = key; deviceID = item.id; name = key.displayName }
}
