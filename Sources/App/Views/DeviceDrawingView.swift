import KeysCore
import SwiftUI

/// Draws a device from its shapes, as large as fits. Zooming draws it again, so small print stays sharp.
struct DeviceDrawingView: View, Equatable {
    let drawing: DeviceDrawing
    var zoom: CGFloat = 1
    /// The point that stays in place while zoomed, from 0 to 1.
    var focus = UnitPoint.center

    nonisolated static func == (old: Self, new: Self) -> Bool { old.zoom == new.zoom && old.focus == new.focus && old.drawing == new.drawing }

    var body: some View {
        Canvas { context, size in
            let bounds = drawing.bounds, scale = min(size.width / bounds.width, size.height / bounds.height) * zoom
            context.translateBy(x: size.width * focus.x, y: size.height * focus.y)
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: -bounds.minX - bounds.width * focus.x, y: -bounds.minY - bounds.height * focus.y)
            for shape in drawing.body { Self.draw(shape, in: context) }
            for control in drawing.controls { for shape in control.shapes { Self.draw(shape, in: context) } }
        }
        .aspectRatio(drawing.bounds.width / drawing.bounds.height, contentMode: .fit)
    }

    private static func draw(_ shape: DeviceDrawing.Shape, in context: GraphicsContext) {
        var context = context
        context.opacity = shape.opacity
        if let text = shape.text {
            guard let fill = shape.fill else { return }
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
        if let fill = shape.fill { context.fill(path, with: .color(Color(fill))) }
        // SVG's own defaults: flat ends and pointed corners.
        if let stroke = shape.stroke { context.stroke(path, with: .color(Color(stroke)), style: StrokeStyle(lineWidth: shape.lineWidth, lineCap: .butt, lineJoin: .miter, miterLimit: 4)) }
    }
}
