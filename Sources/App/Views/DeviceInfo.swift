import KeysCore
import SwiftUI

/// What a device looks like from both sides, and what its label says.
struct DeviceInfoPage: View {
    let model: AppModel
    let entry: DeviceLibrary.Entry
    let item: DeviceItem
    @State var showsBack = false
    @State var isZoomed = false
    @State private var focus = Self.usualFocus
    /// The serial number while it is being typed.
    @State var draft: String?
    @FocusState private var isTyping: Bool
    /// The height of all details, so their card isn't taller than they are.
    @State private var factsHeight = CGFloat.infinity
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

    private var hasSerial: Bool { entry.back(layout)?.serialBounds != nil }
    private static let serialHeight: CGFloat = 70
    /// Three rows and a half, because the half shows that there is more.
    private static let leastFacts: CGFloat = 88

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            GeometryReader { header(isNarrow: $0.size.width < 820) }.frame(height: 46)
            if let front = entry.drawing(layout) {
                GeometryReader { place in
                    let fit = InfoLayout(room: place.size, shape: front.bounds.width / front.bounds.height, leastDetails: Self.leastFacts + (hasSerial ? Self.serialHeight + 1 : 0))
                    // The same views in both, so resizing the window doesn't end typing.
                    let arrangement = fit.isBeside ? AnyLayout(HStackLayout(alignment: .top, spacing: InfoLayout.gap)) : AnyLayout(VStackLayout(spacing: InfoLayout.gap))
                    arrangement {
                        picture(front).frame(width: fit.drawing.width, height: fit.drawing.height).frame(maxWidth: .infinity)
                        details(isNarrow: fit.isBeside).frame(width: fit.detailsWidth)
                    }
                    .frame(width: place.size.width, height: place.size.height, alignment: .top)
                }
            }
        }
        .padding(.bottom, 20)
    }

    private func header(isNarrow: Bool) -> some View {
        HStack(spacing: 14) {
            // While typing, Escape only cancels that.
            Button { model.showsInfo = false } label: { Label("Back", systemImage: "chevron.left") }
                .keyboardShortcut(draft == nil ? .cancelAction : nil).fixedSize()
            VStack(alignment: .leading, spacing: 2) {
                Text("\(entry.file.maker) \(entry.file.name)").font(.system(.title2, design: .rounded, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
                Text(item.name == entry.file.name ? "About this \(kind)" : "About “\(item.name)”").foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            let tools = HStack {
                Button { zoom(at: nil) } label: { Label(isZoomed ? "Zoom out" : "Zoom in", systemImage: isZoomed ? "minus.magnifyingglass" : "plus.magnifyingglass") }
                    .help(isZoomed ? "Zoom out" : "Zoom in")
                if back != nil { Button(action: turn) { Label("Turn around", systemImage: "arrow.trianglehead.2.clockwise.rotate.90") }.help("Turn around") }
            }
            .fixedSize()
            if isNarrow { tools.labelStyle(.iconOnly) } else { tools.labelStyle(.titleAndIcon) }
        }
        .controlSize(.large).frame(height: 46)
    }

    // MARK: Serial number

    private func serialNumber(isNarrow: Bool) -> some View {
        let arrangement = isNarrow ? AnyLayout(VStackLayout(alignment: .leading, spacing: 9)) : AnyLayout(HStackLayout(spacing: 14))
        return arrangement {
            HStack(spacing: 14) {
                Image(systemName: "barcode").font(.title2).foregroundStyle(serial.isEmpty ? AnyShapeStyle(.secondary) : AnyShapeStyle(Theme.violet)).frame(width: 30)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Serial number").font(.callout).foregroundStyle(.secondary)
                    if draft != nil {
                        TextField("Serial number", text: Binding(get: { draft ?? "" }, set: { draft = SerialNumber.cleaned($0) }), prompt: Text("As on the label"))
                            .textFieldStyle(.roundedBorder).font(.title3.monospaced()).frame(maxWidth: 260).focused($isTyping)
                    } else if serial.isEmpty {
                        Text("Not added yet").font(.title3.weight(.semibold)).foregroundStyle(.secondary).fixedSize()
                    } else {
                        HStack(spacing: 12) {
                            Text(serial).font(.title2.monospaced().weight(.bold)).lineLimit(1).minimumScaleFactor(0.6).textSelection(.enabled)
                            Button("Change", action: typeSerial).fixedSize()
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Label(draft != nil ? "Stays only on this Mac. Leave it empty to remove it." : serial.isEmpty ? "The drawing shows a made-up one. Add yours to see it on the label. It stays only on this Mac."
                  : "Kept only on this Mac.", systemImage: "lock.fill")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).frame(maxWidth: 330, alignment: isNarrow ? .leading : .trailing)
            if draft != nil {
                HStack {
                    Button("Cancel") { draft = nil }.keyboardShortcut(.cancelAction)
                    Button("Save", action: saveSerial).keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
                }
                .fixedSize()
            } else if serial.isEmpty {
                Button("Add yours", action: typeSerial).buttonStyle(.borderedProminent).fixedSize()
            }
        }
        .padding(.horizontal, 14).padding(.vertical, isNarrow ? 12 : 0)
        .frame(height: isNarrow ? nil : Self.serialHeight)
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

    private func picture(_ front: DeviceDrawing) -> some View {
        GeometryReader { place in
            TwoSides(angle: showsBack ? 180 : 0, front: front, back: back ?? front, zoom: isZoomed ? Self.zoom : 1, focus: focus)
                .contentShape(.rect)
                .onContinuousHover { if isZoomed, case .active(let point) = $0 { focus = Self.unit(point, in: place.size) } }
                .onTapGesture { zoom(at: Self.unit($0, in: place.size)) }
        }
        .clipShape(.rect(cornerRadius: 9))
        .help(isZoomed ? "Move the pointer to look around. Click to zoom out" : "Click to zoom in")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(showsBack ? "Drawing of the back" : "Drawing of the front")
    }

    private func details(isNarrow: Bool) -> some View {
        let facts = facts, half = isNarrow ? facts.count : (facts.count + 1) / 2
        return VStack(spacing: 0) {
            if hasSerial { serialNumber(isNarrow: isNarrow); Divider() }
            ScrollView {
                HStack(alignment: .top, spacing: 28) {
                    column(facts.prefix(half))
                    if !isNarrow { column(facts.dropFirst(half)) }
                }
                .padding(14)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { factsHeight = $0 }
            }
            .frame(maxHeight: factsHeight)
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
