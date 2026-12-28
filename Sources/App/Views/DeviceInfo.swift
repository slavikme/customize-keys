import KeysCore
import SwiftUI

/// What a device looks like from both sides, and what its label says.
struct DeviceInfoSheet: View {
    let model: AppModel
    let entry: DeviceLibrary.Entry
    let item: DeviceItem
    /// The height of the window this opens over, to stay inside it.
    var room = CGFloat.infinity
    @State var showsBack = false
    @State var isZoomed = false
    @State private var focus = Self.usualFocus
    /// The serial number while it is being typed.
    @State var draft: String?
    @FocusState private var isTyping: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let zoom: CGFloat = 3.4
    /// Where many keyboards have their label, for zooming without a pointer.
    private static let usualFocus = UnitPoint(x: 0.5, y: 0.01)

    private var layout: String? { item.saved?.layout }
    private var kind: String { item.kind.label.lowercased() }
    private var serial: String { draft ?? model.serial(of: item) }
    private var back: DeviceDrawing? { entry.back(layout)?.showing(serial: serial) }

    private var facts: [DeviceFile.Detail] {
        let file = entry.file
        var facts = [DeviceFile.Detail(name: "Type", value: file.kind.label), .init(name: "Maker", value: file.maker)]
        if let model = file.model { facts.append(.init(name: "Model number", value: model)) }
        if let version = entry.layout(layout) { facts.append(.init(name: "Key layout", value: version.name)); facts += version.details }
        if let device = item.connected {
            if let transport = device.transport { facts.append(.init(name: "Connected by", value: transport)) }
            if let vendor = device.hardware.vendorID, let product = device.hardware.productID { facts.append(.init(name: "USB ID", value: String(format: "%04X:%04X", vendor, product))) }
        }
        return facts
    }

    var body: some View {
        UpToHeight(limit: room - 40) { sheet }
            .frame(width: 900)
            .background(Theme.page)
            .tint(Theme.violet)
    }

    private var sheet: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 16) {
                PageHeader(title: "\(entry.file.maker) \(entry.file.name)", subtitle: item.name == entry.file.name ? "About this \(kind)" : "About “\(item.name)”") {
                    HStack {
                        Button { zoom(at: nil) } label: { Label(isZoomed ? "Zoom out" : "Zoom in", systemImage: isZoomed ? "minus.magnifyingglass" : "plus.magnifyingglass") }
                        if back != nil { Button(action: turn) { Label("Turn around", systemImage: "arrow.trianglehead.2.clockwise.rotate.90") } }
                    }
                    .controlSize(.large).fixedSize()
                }
                .layoutPriority(2)
                // The details give up their height first.
                picture.layoutPriority(1)
                facts(facts)
            }
            .padding(24)
            Divider()
            HStack {
                Spacer()
                // While typing, Return saves the serial number.
                Button("Done") { dismiss() }.keyboardShortcut(draft == nil ? .defaultAction : nil).buttonStyle(.borderedProminent).controlSize(.large).disabled(draft != nil)
            }
            .padding(16)
        }
    }

    // MARK: Serial number

    private var serialNumber: some View {
        HStack(spacing: 14) {
            Image(systemName: "barcode").font(.title2).foregroundStyle(serial.isEmpty ? AnyShapeStyle(.secondary) : AnyShapeStyle(Theme.violet)).frame(width: 30)
            VStack(alignment: .leading, spacing: 3) {
                Text("Serial number").font(.callout).foregroundStyle(.secondary)
                if draft != nil {
                    TextField("Serial number", text: Binding(get: { draft ?? "" }, set: { draft = SerialNumber.cleaned($0) }), prompt: Text("As on the label"))
                        .textFieldStyle(.roundedBorder).font(.title3.monospaced()).frame(width: 260).focused($isTyping)
                } else if serial.isEmpty {
                    Text("Not added yet").font(.title3.weight(.semibold)).foregroundStyle(.secondary)
                } else {
                    HStack(spacing: 12) {
                        Text(serial).font(.title2.monospaced().weight(.bold)).textSelection(.enabled)
                        Button("Change", action: typeSerial)
                    }
                }
            }
            Spacer(minLength: 12)
            Label(draft != nil ? "Stays only on this Mac. Leave it empty to remove it." : serial.isEmpty ? "The drawing shows a made-up one. Add yours to see it on the label. It stays only on this Mac."
                  : "Kept only on this Mac.", systemImage: "lock.fill")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).frame(maxWidth: 330, alignment: .trailing)
            if draft != nil {
                Button("Cancel") { draft = nil }.keyboardShortcut(.cancelAction)
                Button("Save", action: saveSerial).keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
            } else if serial.isEmpty {
                Button("Add yours", action: typeSerial).buttonStyle(.borderedProminent)
            }
        }
        .frame(height: 50).padding(.horizontal, 14).padding(.vertical, 10)
        .background(Theme.violet.opacity(serial.isEmpty && draft == nil ? 0.04 : 0.10))
    }

    /// Shows the label up close, so the number can be seen on it while typing.
    private func typeSerial() {
        draft = serial
        isTyping = true
        if let back = entry.back(layout), let place = back.serialBounds {
            focus = UnitPoint(x: (place.midX - back.bounds.minX) / back.bounds.width, y: (place.midY - back.bounds.minY) / back.bounds.height)
        }
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.7)) { showsBack = true; isZoomed = true }
    }

    private func saveSerial() {
        if let draft { model.setSerial(draft, for: item) }
        draft = nil
    }

    @ViewBuilder private var picture: some View {
        if let front = entry.drawing(layout) {
            GeometryReader { place in
                TwoSides(angle: showsBack ? 180 : 0, front: front, back: back ?? front, zoom: isZoomed ? Self.zoom : 1, focus: focus)
                    .contentShape(.rect)
                    .onContinuousHover { if isZoomed, case .active(let point) = $0 { focus = Self.unit(point, in: place.size) } }
                    .onTapGesture { zoom(at: Self.unit($0, in: place.size)) }
            }
            .aspectRatio(front.bounds.width / front.bounds.height, contentMode: .fit)
            .clipShape(.rect(cornerRadius: 9))
            .help(isZoomed ? "Move the pointer to look around. Click to zoom out" : "Click to zoom in")
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(showsBack ? "Drawing of the back" : "Drawing of the front")
            .frame(maxWidth: .infinity)
        }
    }

    private func facts(_ facts: [DeviceFile.Detail]) -> some View {
        VStack(spacing: 0) {
            if entry.back(layout)?.serialBounds != nil { serialNumber; Divider() }
            ScrollView {
                HStack(alignment: .top, spacing: 28) {
                    column(facts.prefix((facts.count + 1) / 2))
                    column(facts.dropFirst((facts.count + 1) / 2))
                }
                .padding(14)
            }
            // At least three rows and a half, because the half shows that there is more.
            .frame(minHeight: 88, idealHeight: 230, maxHeight: 230)
        }
        .background(Theme.card)
        .clipShape(.rect(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.line))
    }

    private func column(_ facts: ArraySlice<DeviceFile.Detail>) -> some View {
        Grid(alignment: .topLeading, horizontalSpacing: 12, verticalSpacing: 7) {
            ForEach(facts.indices, id: \.self) { index in
                GridRow {
                    Text(facts[index].name).foregroundStyle(.secondary).frame(width: 130, alignment: .leading)
                    Text(facts[index].value).textSelection(.enabled).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .font(.callout)
    }

    private func turn() {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.7)) { showsBack.toggle(); isZoomed = false }
    }

    private func zoom(at point: UnitPoint?) {
        if !isZoomed { focus = point ?? Self.usualFocus }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) { isZoomed.toggle() }
    }

    private static func unit(_ point: CGPoint, in size: CGSize) -> UnitPoint {
        UnitPoint(x: min(max(point.x / max(size.width, 1), 0), 1), y: min(max(point.y / max(size.height, 1), 0), 1))
    }
}

/// As tall as its content likes to be, but not taller than the limit.
private struct UpToHeight: Layout {
    let limit: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ideal = subviews[0].sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        return CGSize(width: ideal.width, height: min(ideal.height, limit))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews[0].place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

/// Turns like the real thing in your hands: the back appears once the front faces away.
private struct TwoSides: View, @MainActor Animatable {
    var angle: Double
    let front: DeviceDrawing, back: DeviceDrawing
    var zoom: CGFloat
    let focus: UnitPoint

    var animatableData: AnimatablePair<Double, CGFloat> {
        get { AnimatablePair(angle, zoom) }
        set { angle = newValue.first; zoom = newValue.second }
    }

    var body: some View {
        let facesAway = angle > 90
        DeviceDrawingView(drawing: facesAway ? back : front, zoom: zoom, focus: focus).equatable()
            .rotation3DEffect(.degrees(facesAway ? angle - 180 : angle), axis: (x: 0, y: 1, z: 0), perspective: 0.35)
    }
}
