import KeysCore
import SwiftUI

/// Draws a device from its shapes, as large as fits. Zooming draws it again, so small print stays sharp.
struct DeviceDrawingView: View, Equatable {
    let drawing: DeviceDrawing
    var zoom: CGFloat = 1
    /// The point that stays in place while zoomed, from 0 to 1.
    var focus = UnitPoint.center
    /// How controls are lit, and which have a mark or are faded. All by control id.
    var colors: [String: Lighting.RGB] = [:], customized: Set<String> = [], dimmed: Set<String> = []

    nonisolated static func == (old: Self, new: Self) -> Bool {
        old.zoom == new.zoom && old.focus == new.focus && old.colors == new.colors && old.customized == new.customized && old.dimmed == new.dimmed && old.drawing == new.drawing
    }

    var body: some View {
        Canvas { context, size in
            let bounds = drawing.bounds, scale = min(size.width / bounds.width, size.height / bounds.height) * zoom
            context.translateBy(x: size.width * focus.x, y: size.height * focus.y)
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: -bounds.minX - bounds.width * focus.x, y: -bounds.minY - bounds.height * focus.y)
            for shape in drawing.body { Self.draw(shape, in: context) }
            glow(in: context)
            for control in drawing.controls {
                var context = context
                if dimmed.contains(control.id) { context.opacity = 0.4 }
                Self.draw(control, light: colors[control.id], in: context)
                if customized.contains(control.id) { Self.mark(control, in: context) }
            }
        }
        .aspectRatio(drawing.bounds.width / drawing.bounds.height, contentMode: .fit)
    }

    /// The light that escapes around each key. Between two keys, each lights its own half.
    private func glow(in context: GraphicsContext) {
        let lit = drawing.controls.compactMap { control -> (outline: Path, color: Color)? in
            guard !control.lightsOnlySymbols, let color = colors[control.id], let cap = control.shapes.first(where: { $0.part == .cap }) else { return nil }
            return (Path(cap.path), Color(color.mixed(with: .white, by: 0.45)))
        }
        for width in [2.1, 1.06] { for key in lit { context.stroke(key.outline, with: .color(key.color), style: StrokeStyle(lineWidth: width, lineJoin: .round)) } }
    }

    static func draw(_ control: DeviceDrawing.Control, light: Lighting.RGB?, in context: GraphicsContext) {
        let caps = control.shapes.indices.filter { control.shapes[$0].part == .cap }
        for (index, shape) in control.shapes.enumerated() {
            guard let light else { draw(shape, in: context); continue }
            switch shape.part {
            case .legend: draw(shape, light: light, in: context)
            // The key's sides, between its outline and its top, catch some of the light.
            case .cap where !control.lightsOnlySymbols && index != caps.first && index != caps.last:
                draw(shape, light: shape.fill?.mixed(with: light, by: 0.22), in: context)
            default: draw(shape, in: context)
            }
        }
    }

    /// A small dot on keys that do something else than usual.
    private static func mark(_ control: DeviceDrawing.Control, in context: GraphicsContext) {
        // On a round button's edge, or in the lower corner of a key, away from its symbols.
        let bounds = control.bounds, isRound = control.lightsOnlySymbols
        let center = isRound ? CGPoint(x: bounds.maxX - 1.4, y: bounds.minY + 1.4) : CGPoint(x: bounds.maxX - 5, y: bounds.maxY - 5.4)
        let dot = Path(ellipseIn: CGRect(x: center.x - 1.3, y: center.y - 1.3, width: 2.6, height: 2.6))
        context.stroke(dot, with: .color(.black.opacity(0.6)), lineWidth: 0.9)
        context.fill(dot, with: .color(Theme.coral))
    }

    private static func draw(_ shape: DeviceDrawing.Shape, light: Lighting.RGB? = nil, in context: GraphicsContext) {
        var context = context
        context.opacity *= shape.opacity
        if let text = shape.text {
            guard let fill = light ?? shape.fill else { return }
            // Laid out large and scaled down, because the system spaces tiny letters differently.
            let large: CGFloat = 100
            let line = context.resolve(Text(text.string).font(.system(size: large, weight: .medium)).foregroundStyle(Color(fill)))
            let size = line.measure(in: CGSize(width: CGFloat.infinity, height: .infinity))
            context.concatenate(text.transform)
            context.scaleBy(x: text.size / large, y: text.size / large)
            context.draw(line, at: CGPoint(x: -size.width * text.anchor, y: -line.firstBaseline(in: size)), anchor: .topLeading)
            return
        }
        let path = Path(shape.path)
        if let fill = shape.fill { context.fill(path, with: .color(Color(light ?? fill))) }
        // SVG's own defaults: flat ends and pointed corners.
        if let stroke = shape.stroke { context.stroke(path, with: .color(Color(light ?? stroke)), style: StrokeStyle(lineWidth: shape.lineWidth, lineCap: .butt, lineJoin: .miter, miterLimit: 4)) }
    }
}

extension Lighting.RGB {
    func mixed(with other: Self, by amount: Double) -> Self {
        func mix(_ from: UInt8, _ to: UInt8) -> UInt8 { UInt8((Double(from) + (Double(to) - Double(from)) * amount).rounded()) }
        return Self(red: mix(red, other.red), green: mix(green, other.green), blue: mix(blue, other.blue))
    }
}
