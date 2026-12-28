import CoreGraphics
import Foundation

/// A device drawn to scale, with the controls a person can press. Read from a strict subset of SVG.
public struct DeviceDrawing: Equatable, Sendable {
    public enum Command: Equatable, Sendable { case move(CGPoint), line(CGPoint), curve(CGPoint, CGPoint, CGPoint), close }

    /// What is clicked, what lights up on it, what is only printed on it, or the device around the controls.
    public enum Part: String, Sendable { case cap, legend, print, body }

    public struct Text: Equatable, Sendable {
        public let string: String
        public let size: CGFloat
        /// Which point of the text is at the origin: 0 its start, 0.5 its middle, 1 its end.
        public let anchor: CGFloat
        /// From the text's own origin on its baseline, with y pointing down.
        public let transform: CGAffineTransform
    }

    public struct Shape: Equatable, Sendable {
        public let part: Part
        /// Empty for text. Transforms are already applied.
        public let commands: [Command]
        public let text: Text?
        public let fill: Lighting.RGB?, stroke: Lighting.RGB?
        public let lineWidth: CGFloat
        public let opacity: Double
        /// Set on the made-up serial number of a label, so the user's own can take its place.
        public var serial: SerialNumber.Mark?

        public var path: CGPath {
            let path = CGMutablePath()
            for command in commands {
                switch command {
                case .move(let point): path.move(to: point)
                case .line(let point): path.addLine(to: point)
                case .curve(let first, let second, let end): path.addCurve(to: end, control1: first, control2: second)
                case .close: path.closeSubpath()
                }
            }
            return path
        }
    }

    public struct Control: Equatable, Sendable, Identifiable {
        /// The key's text form, or `name:Fn` for a control the app can't name.
        public let id: String
        public let key: KeyID?
        /// Other keys the same control can report, for example while the app is paused.
        public let also: Set<KeyID>
        public let name: String
        public let shapes: [Shape]
        /// Whether its light shines only through its symbols, and not around it too.
        public let lightsOnlySymbols: Bool
        /// Of its caps.
        public let bounds: CGRect

        init(key: KeyID?, also: Set<KeyID>, name: String, shapes: [Shape], lightsOnlySymbols: Bool = false) {
            id = key?.description ?? "name:\(name)"
            self.key = key; self.also = also; self.name = name; self.shapes = shapes; self.lightsOnlySymbols = lightsOnlySymbols
            bounds = shapes.filter { $0.part == .cap }.reduce(CGRect.null) { $0.union($1.path.boundingBoxOfPath) }
        }
    }

    /// The SVG's `viewBox`, in millimeters.
    public let bounds: CGRect
    /// Drawn first, so controls are always on top of it.
    public let body: [Shape]
    public let controls: [Control]

    /// Throws a `DrawingError` for anything outside the subset, so that nothing is ever drawn wrongly.
    public init(svg: Data) throws { self = try SVGReader.read(svg) }

    init(bounds: CGRect, body: [Shape], controls: [Control]) { self.bounds = bounds; self.body = body; self.controls = controls }

    /// The topmost control with a cap that contains this point.
    public func control(at point: CGPoint) -> Control? {
        controls.last { control in
            control.bounds.contains(point) && control.shapes.contains { $0.part == .cap && $0.path.contains(point) }
        }
    }

    public enum Direction: Sendable { case left, right, up, down }

    /// The nearest control in this direction, for moving with the arrow keys. Ones in the same row or column come first.
    public func control(_ direction: Direction, of id: String) -> Control? {
        guard let start = controls.first(where: { $0.id == id })?.bounds else { return nil }
        func distance(_ other: CGRect) -> CGFloat? {
            let (ahead, gap, offset): (CGFloat, CGFloat, CGFloat) = switch direction {
            case .left, .right: ((other.midX - start.midX) * (direction == .left ? -1 : 1), max(other.minY - start.maxY, start.minY - other.maxY, 0), abs(other.midY - start.midY))
            case .up, .down: ((other.midY - start.midY) * (direction == .up ? -1 : 1), max(other.minX - start.maxX, start.minX - other.maxX, 0), abs(other.midX - start.midX))
            }
            let isVertical = direction == .up || direction == .down
            // Something that is mostly beside the start isn't in this direction.
            guard ahead > (isVertical ? start.height + other.height : start.width + other.width) * 0.25 else { return nil }
            // Sideways means along the row. Up and down may drift, because rows rarely line up.
            return ahead + gap * 4 + offset * 0.1 + (gap > 0 ? (isVertical ? 10 : 1_000) : 0)
        }
        return controls.compactMap { control in control.id == id ? nil : distance(control.bounds).map { (control, $0) } }.min { $0.1 < $1.1 }?.0
    }
}

/// Why a drawing can't be used, in words its author can act on.
public struct DrawingError: Error, Equatable, LocalizedError {
    public let line: Int
    public let message: String
    public init(line: Int, message: String) { self.line = line; self.message = message }
    public var errorDescription: String? { "Line \(line): \(message)" }
}

/// Keys a pointer has been dragged across while painting.
public struct PaintStroke: Equatable, Sendable {
    public private(set) var keys: Set<KeyID> = []
    private var last: CGPoint?
    public init() {}

    /// Adds every lightable key between the last point and this one, since a fast drag reports few points.
    public mutating func move(to point: CGPoint, in drawing: DeviceDrawing, lightable: Set<KeyID>) {
        let start = last ?? point, distance = hypot(point.x - start.x, point.y - start.y)
        guard distance.isFinite else { return }
        last = point
        // Far outside the drawing there is nothing to find, so a long way there needn't be followed closely.
        let steps = min(max(Int((distance / 2).rounded(.up)), 1), 2_000)
        for step in 0...steps {
            let part = CGFloat(step) / CGFloat(steps)
            let place = CGPoint(x: start.x + (point.x - start.x) * part, y: start.y + (point.y - start.y) * part)
            if let key = drawing.control(at: place)?.key, lightable.contains(key) { keys.insert(key) }
        }
    }
}
