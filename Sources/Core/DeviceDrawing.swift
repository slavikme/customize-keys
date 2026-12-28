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
        /// Of its caps.
        public let bounds: CGRect

        init(key: KeyID?, also: Set<KeyID>, name: String, shapes: [Shape]) {
            id = key?.description ?? "name:\(name)"
            self.key = key; self.also = also; self.name = name; self.shapes = shapes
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
}

/// Why a drawing can't be used, in words its author can act on.
public struct DrawingError: Error, Equatable, LocalizedError {
    public let line: Int
    public let message: String
    public init(line: Int, message: String) { self.line = line; self.message = message }
    public var errorDescription: String? { "Line \(line): \(message)" }
}
