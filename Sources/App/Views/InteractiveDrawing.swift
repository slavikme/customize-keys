import KeysCore
import SwiftUI

/// A device's drawing with keys that can be clicked, painted and seen moving.
struct InteractiveDrawing: View {
    let drawing: DeviceDrawing
    /// By control id.
    let colors: [String: Lighting.RGB], customized: Set<String>, unavailable: Set<String>
    let held: () -> Set<KeyID>
    /// Whether the app picks keys as they are pressed, so arrows and Return don't have their job here.
    var isListening = false
    /// What a screen reader says after a control's name.
    let describe: (DeviceDrawing.Control) -> String
    @Binding var selection: Set<String>
    let open: (DeviceDrawing.Control) -> Void
    /// Nil unless painting: the keys a stroke has touched so far, and whether it has ended.
    var paint: ((Set<KeyID>, _ ended: Bool) -> Void)?
    var lightable: Set<KeyID> = []

    @State private var hovered: String?
    @State private var stroke: PaintStroke?
    @GestureState private var isPressed = false
    @FocusState private var isFocused: Bool

    var body: some View {
        DeviceDrawingView(drawing: drawing, colors: colors, customized: customized, dimmed: unavailable).equatable()
            .overlay { TopLayer(drawing: drawing, colors: colors, held: held, selection: selection, hovered: paint == nil ? hovered : nil).allowsHitTesting(false) }
            .overlay {
                GeometryReader { place in
                    Color.clear.contentShape(.rect)
                        .gesture(press(in: place.size))
                        .onContinuousHover { phase in
                            hovered = if case .active(let point) = phase { drawing.control(at: point.in(drawing, size: place.size))?.id } else { nil }
                        }
                        .accessibilityChildren { elements(in: place.size) }
                }
            }
            .pointerStyle(paint != nil ? .rectSelection : hovered != nil ? .link : nil)
            // Escape and a lost window end a drag without telling the gesture.
            .onChange(of: isPressed) { if !isPressed { finishStroke() } }
            .focusable().focusEffectDisabled().focused($isFocused)
            .onAppear { isFocused = true }
            .onKeyPress(phases: [.down, .repeat], action: pressed)
    }

    private func press(in size: CGSize) -> some SwiftUI.Gesture {
        DragGesture(minimumDistance: 0)
            .updating($isPressed) { _, isPressed, _ in isPressed = true }
            .onChanged { value in
                guard let paint else { return }
                var next = stroke ?? PaintStroke()
                if stroke == nil { next.move(to: value.startLocation.in(drawing, size: size), in: drawing, lightable: lightable) }
                next.move(to: value.location.in(drawing, size: size), in: drawing, lightable: lightable)
                if next.keys != stroke?.keys { paint(next.keys, false) }
                stroke = next
            }
            .onEnded { value in
                guard paint == nil else { return finishStroke() }
                isFocused = true
                let start = drawing.control(at: value.startLocation.in(drawing, size: size)), end = drawing.control(at: value.location.in(drawing, size: size))
                // Like any button, letting go somewhere else does nothing.
                guard start?.id == end?.id else { return }
                let adds = NSEvent.modifierFlags.contains(.command)
                guard let end else { if !adds { selection = [] }; return }
                selection = adds ? selection.symmetricDifference([end.id]) : [end.id]
            }
    }

    private func finishStroke() {
        guard let stroke else { return }
        self.stroke = nil
        paint?(stroke.keys, true)
    }

    private func pressed(_ press: KeyPress) -> KeyPress.Result {
        guard !press.modifiers.contains(.command), press.key != .tab else { return .ignored }
        guard !isListening else { return .handled }
        let direction: DeviceDrawing.Direction? = switch press.key {
        case .leftArrow: .left
        case .rightArrow: .right
        case .upArrow: .up
        case .downArrow: .down
        default: nil
        }
        if let direction {
            let next = selection.sorted().first.map { drawing.control(direction, of: $0) } ?? drawing.controls.first
            if let next { selection = [next.id] }
        } else if press.key == .return, selection.count == 1, let control = drawing.controls.first(where: { selection.contains($0.id) }) {
            open(control)
        } else if press.key == .escape { selection = [] }
        // The keys being typed only move on screen, so they shouldn't make macOS beep.
        return .handled
    }

    private func elements(in size: CGSize) -> some View {
        let scale = size.width / drawing.bounds.width
        return ZStack(alignment: .topLeading) {
            ForEach(drawing.controls) { control in
                Button(control.name) { selection = [control.id] }
                    .frame(width: control.bounds.width * scale, height: control.bounds.height * scale)
                    .offset(x: (control.bounds.minX - drawing.bounds.minX) * scale, y: (control.bounds.minY - drawing.bounds.minY) * scale)
                    .accessibilityLabel(control.name).accessibilityValue(describe(control))
                    .accessibilityAddTraits(selection.contains(control.id) ? .isSelected : [])
            }
        }
    }
}

private extension CGPoint {
    /// From a place on screen to the drawing's own units.
    func `in`(_ drawing: DeviceDrawing, size: CGSize) -> CGPoint {
        let scale = max(size.width, 1) / drawing.bounds.width
        return CGPoint(x: drawing.bounds.minX + x / scale, y: drawing.bounds.minY + y / scale)
    }
}

/// What changes while typing or pointing. Apart from the rest, so that a key press redraws only a few shapes.
private struct TopLayer: View {
    let drawing: DeviceDrawing
    let colors: [String: Lighting.RGB]
    let held: () -> Set<KeyID>
    let selection: Set<String>
    let hovered: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let held = held()
        Canvas { context, size in
            let scale = size.width / drawing.bounds.width
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: -drawing.bounds.minX, y: -drawing.bounds.minY)
            for control in drawing.controls {
                let isHeld = control.key.map(held.contains) == true || !control.also.isDisjoint(with: held)
                let isSelected = selection.contains(control.id)
                guard isHeld || isSelected || hovered == control.id, let cap = control.shapes.first(where: { $0.part == .cap }) else { continue }
                let outline = Path(cap.path)
                if isHeld {
                    if !reduceMotion {
                        var pressed = context
                        pressed.clip(to: outline)
                        pressed.fill(outline, with: .color(.black))
                        pressed.translateBy(x: 0, y: 1)
                        DeviceDrawingView.draw(control, light: colors[control.id], in: pressed)
                    }
                    context.fill(outline, with: .color(.black.opacity(reduceMotion ? 0.4 : 0.2)))
                } else { context.fill(outline, with: .color(.white.opacity(isSelected ? 0.16 : 0.09))) }
                if isSelected {
                    // Two lines, so it shows on any color.
                    context.stroke(outline, with: .color(.black.opacity(0.7)), lineWidth: 2.6)
                    context.stroke(outline, with: .color(.white), lineWidth: 1.4)
                }
            }
        }
    }
}
