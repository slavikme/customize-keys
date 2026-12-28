import CoreGraphics
import CoreImage
import Foundation

/// The user's own serial number, printed on a device's drawing in place of the made-up one.
/// It is private: it must never get into the config, an export, `status.json` or a log.
public enum SerialNumber {
    public static let longest = 24

    /// Only what the label's lettering has, in capitals like on real labels.
    public static func cleaned(_ text: String) -> String {
        String(text.uppercased().filter { Letters.table[$0] != nil }.prefix(longest))
    }

    /// Which part of a label a shape stands for.
    public enum Mark: String, Sendable { case text, code }
}

extension DeviceDrawing {
    /// Where the serial number is, or nil if the drawing doesn't show one.
    public var serialBounds: CGRect? { body.first { $0.serial == .text }?.path.boundingBoxOfPath }

    /// The same drawing with this serial number on its label, and a square code that holds it.
    public func showing(serial: String) -> DeviceDrawing {
        let serial = SerialNumber.cleaned(serial)
        guard !serial.isEmpty else { return self }
        return DeviceDrawing(bounds: bounds, body: body.map { shape in
            let box = shape.path.boundingBoxOfPath
            switch shape.serial {
            case .text: return shape.replacing(Letters.line(serial, in: box))
            case .code: return SquareCode.path(serial, in: box).map(shape.replacing) ?? shape
            case nil: return shape
            }
        }, controls: controls)
    }
}

private extension DeviceDrawing.Shape {
    func replacing(_ path: CGPath) -> Self {
        Self(part: part, commands: path.drawingCommands, text: nil, fill: fill, stroke: stroke, lineWidth: lineWidth, opacity: opacity, serial: serial)
    }
}

private extension CGPath {
    var drawingCommands: [DeviceDrawing.Command] {
        var commands: [DeviceDrawing.Command] = [], last = CGPoint.zero
        applyWithBlock { element in
            let points = element.pointee.points
            switch element.pointee.type {
            case .moveToPoint: last = points[0]; commands.append(.move(last))
            case .addLineToPoint: last = points[0]; commands.append(.line(last))
            case .addQuadCurveToPoint:
                func third(_ end: CGPoint) -> CGPoint { CGPoint(x: end.x + (points[0].x - end.x) * 2 / 3, y: end.y + (points[0].y - end.y) * 2 / 3) }
                commands.append(.curve(third(last), third(points[1]), points[1])); last = points[1]
            case .addCurveToPoint: last = points[2]; commands.append(.curve(points[0], points[1], last))
            case .closeSubpath: commands.append(.close)
            @unknown default: break
            }
        }
        return commands
    }
}

/// Letters like the ones printed on labels. Kept the same as in `.claude/skills/device-layout/letters.py`.
private enum Letters {
    /// The middle of the strokes of a capital 100 high, standing on y 0.
    struct Letter {
        let strokes: String, before: CGFloat, after: CGFloat, isTrimmed: Bool
        init(_ strokes: String, before: CGFloat = 5, after: CGFloat = 5, isTrimmed: Bool = true) {
            self.strokes = strokes; self.before = before; self.after = after; self.isTrimmed = isTrimmed
        }

        func outline(thickness: CGFloat) -> CGPath {
            guard let commands = SVGPath.commands(strokes) else { return CGMutablePath() }
            // Thin strokes sit further out, so the letter stays as large.
            let scale = isTrimmed ? (100 - thickness) / 81 : 1
            let place = CGAffineTransform(a: scale, b: 0, c: 0, d: scale, tx: 0, ty: 50 * scale - 50)
            let middle = CGMutablePath()
            for command in commands {
                switch command.applying(place) {
                case .move(let point): middle.move(to: point)
                case .line(let point): middle.addLine(to: point)
                case .curve(let first, let second, let end): middle.addCurve(to: end, control1: first, control2: second)
                case .close: middle.closeSubpath()
                }
            }
            let thick = middle.copy(strokingWithWidth: thickness, lineCap: .butt, lineJoin: .miter, miterLimit: 6).normalized(using: .winding)
            return isTrimmed ? thick.intersection(CGPath(rect: CGRect(x: -999, y: -100, width: 1998, height: 100), transform: nil)) : thick
        }
    }

    private static let thickness: CGFloat = 15

    /// Stands on the bottom of the box and is as high as it. Fills its width, unless that would distort the letters.
    static func line(_ text: String, in box: CGRect) -> CGPath {
        var placed: [(path: CGPath, x: CGFloat)] = [], x: CGFloat = 0, end: CGFloat = 0, previous: CGFloat?
        for letter in text.compactMap({ table[$0] }) {
            let path = letter.outline(thickness: thickness), own = path.boundingBoxOfPath
            if let previous { x += previous + letter.before + 5 }
            placed.append((path, x - own.minX))
            x += own.width
            end = x
            previous = letter.after
        }
        let height = box.height / 100, spare = placed.count > 1 ? (box.width / height - end) / CGFloat(placed.count - 1) : 0
        // First the gaps change a little, then the letters.
        let gap = min(max(spare, -6), 10), width = end + gap * CGFloat(max(placed.count - 1, 0))
        let fitting = box.width / (width * height), stretch = fitting > 1.15 ? 1 : fitting
        let line = CGMutablePath()
        for (index, letter) in placed.enumerated() {
            line.addPath(letter.path, transform: CGAffineTransform(a: height * stretch, b: 0, c: 0, d: height,
                                                                   tx: box.minX + (letter.x + gap * CGFloat(index)) * height * stretch, ty: box.maxY))
        }
        return line
    }

    static let table: [Character: Letter] = [
        "A": .init("M9 6L33 -106M68 6L44 -106M18 -29H59", before: -1, after: -1),
        "B": .init("M9.5 0V-100M9.5 -90.5H38C54 -90.5 61 -85 61 -73C61 -58 53 -53 38 -53H9.5M38 -53C56 -53 64.5 -47 64.5 -32C64.5 -15 56 -9.5 38 -9.5H9.5"),
        "C": .init("M66 -90C58 -90.5 50 -90.5 43 -90.5C18 -90.5 9.5 -80 9.5 -50C9.5 -20 18 -9.5 43 -9.5C50 -9.5 58 -9.5 66 -10"),
        "D": .init("M9.5 0V-100M9.5 -90.5H33C58 -90.5 66.5 -78 66.5 -50C66.5 -22 58 -9.5 33 -9.5H9.5"),
        "E": .init("M9.5 0V-100M9.5 -90.5H63M9.5 -50.5H57M9.5 -9.5H63"),
        "F": .init("M9.5 0V-100M9.5 -90.5H65M9.5 -44H57", before: 7, after: 4),
        "G": .init("M69 -90C60 -90.5 51 -90.5 43 -90.5C18 -90.5 9.5 -80 9.5 -50C9.5 -20 18 -9.5 43 -9.5C52 -9.5 60 -10.5 64.5 -12V-54M42 -47H74"),
        "H": .init("M9.5 0V-100M70.5 0V-100M9.5 -50.5H70.5"),
        "I": .init("M9.5 0V-100"),
        "J": .init("M26 -100V-24C26 -10 19 -3 4 2", isTrimmed: false),
        "K": .init("M9.5 0V-100M58 -106L31 -50L64 6M9.5 -50H34", before: 7, after: -1),
        "L": .init("M9.5 0V-100M9.5 -9.5H60", before: 7, after: -1),
        "M": .init("M9.5 0V-100M89.5 0V-100M14 -106L49.5 -38L85 -106", before: 7, after: 7),
        "N": .init("M9.5 0V-100M67.5 0V-100M11 -106L66 6"),
        "O": .init("M39 -90.5C60 -90.5 68.5 -78 68.5 -50C68.5 -22 60 -9.5 39 -9.5C18 -9.5 9.5 -22 9.5 -50C9.5 -78 18 -90.5 39 -90.5Z"),
        "P": .init("M9.5 0V-100M9.5 -90.5H38C57 -90.5 63.5 -82 63.5 -63C63.5 -43 56 -35 38 -35H9.5"),
        "Q": .init("M39 -90.5C60 -90.5 68.5 -78 68.5 -50C68.5 -22 60 -9.5 39 -9.5C18 -9.5 9.5 -22 9.5 -50C9.5 -78 18 -90.5 39 -90.5ZM42 -12C46 4 54 9 72 8", isTrimmed: false),
        "R": .init("M9.5 0V-100M9.5 -90.5H38C56 -90.5 62.5 -82 62.5 -64C62.5 -46 56 -38 38 -38H9.5M37 -42L64 6"),
        "S": .init("M61 -89.5C52 -90.5 42 -90.5 34 -90.5C18 -90.5 9.5 -85 9.5 -72C9.5 -59 17 -55.5 34 -51C51 -46.5 58.5 -43 58.5 -29C58.5 -14 50 -9.5 33 -9.5C24 -9.5 13 -9.5 4 -10.5"),
        "T": .init("M0 -90.5H67M33.5 -100V0", before: -1, after: -1),
        "U": .init("M9.5 -100V-36C9.5 -17 17 -9.5 37 -9.5C57 -9.5 64.5 -17 64.5 -36V-100"),
        "V": .init("M8 -106L36 6M71 -106L43 6", before: -1, after: -1),
        "W": .init("M8.5 -106L30 6M58 -106L35 6M63 -106L86 6M112.5 -106L91 6", before: -1, after: -1),
        "X": .init("M9 -106L63 6M63 -106L9 6"),
        "Y": .init("M8 -106L34.5 -44M61 -106L34.5 -44M34.5 -52V0", before: -1, after: -1),
        "Z": .init("M3 -90.5H66M1 -9.5H67M58 -96L9 -4"),
        "0": .init("M38 -90.5C59 -90.5 66.5 -78 66.5 -50C66.5 -22 59 -9.5 38 -9.5C17 -9.5 9.5 -22 9.5 -50C9.5 -78 17 -90.5 38 -90.5Z"),
        "1": .init("M38.5 0V-100M3 -74L42 -98", before: 5, after: 8),
        "2": .init("M4 -89.5C14 -90.5 22 -90.5 31 -90.5C48 -90.5 54.5 -84 54.5 -69C54.5 -56 50 -49 38 -36L11 -8M1 -9.5H64"),
        "3": .init("M4 -89.5C14 -90.5 22 -90.5 31 -90.5C49 -90.5 55.5 -85 55.5 -72C55.5 -57 48 -52.5 32 -52.5H14M32 -52.5C50 -52.5 57 -46 57 -31C57 -14 49 -9.5 30 -9.5C21 -9.5 12 -9.5 3 -10.5"),
        "4": .init("M40 -106L11 -24M2 -24.5H74M55 -52V0"),
        "5": .init("M14.5 -100V-45M14.5 -90.5H62M14 -56C22 -60 29 -61 36 -61C52 -61 58.5 -53 58.5 -36C58.5 -16 50 -9.5 31 -9.5C22 -9.5 12 -9.5 3 -10.5"),
        "6": .init("M65 -89.5C57 -90.5 50 -90.5 44 -90.5C18 -90.5 9.5 -76 9.5 -46C9.5 -20 17 -9.5 37 -9.5C56 -9.5 64.5 -18 64.5 -35C64.5 -53 57 -60.5 39 -60.5C28 -60.5 19 -58 10 -54"),
        "7": .init("M1 -90.5H66.5M56.5 -96L25 6"),
        "8": .init("M37 -53.5C22 -53.5 12 -60 12 -72C12 -85 21 -90.5 37 -90.5C53 -90.5 62 -85 62 -72C62 -60 52 -53.5 37 -53.5ZM37 -53.5C18 -53.5 9.5 -45 9.5 -31C9.5 -16 19 -9.5 37 -9.5C55 -9.5 64.5 -16 64.5 -31C64.5 -45 56 -53.5 37 -53.5Z"),
        "9": .init("M5 -10.5C14 -9.5 20 -9.5 27 -9.5C55 -9.5 63.5 -26 63.5 -56C63.5 -80 56 -90.5 36 -90.5C17 -90.5 9.5 -81 9.5 -65C9.5 -47 17 -39.5 35 -39.5C45 -39.5 54 -41 63 -44"),
        "-": .init("M0 -40H40", isTrimmed: false),
    ]
}

/// The square code (QR) next to a serial number.
private enum SquareCode {
    /// Slow to make.
    private static let context = CIContext(options: [.cacheIntermediates: false])

    static func path(_ text: String, in box: CGRect) -> CGPath? {
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(Data(text.utf8), forKey: "inputMessage")
        filter.setValue("L", forKey: "inputCorrectionLevel")
        guard let image = filter.outputImage else { return nil }
        let size = Int(image.extent.width)
        var pixels = [UInt8](repeating: 255, count: size * size)
        context.render(image, toBitmap: &pixels, rowBytes: size, bounds: image.extent, format: .L8, colorSpace: CGColorSpaceCreateDeviceGray())
        let dark = pixels.indices.filter { pixels[$0] < 128 }.map { (x: $0 % size, y: $0 / size) }
        // Without the empty edge around it.
        guard let left = dark.map(\.x).min(), let right = dark.map(\.x).max(), let top = dark.map(\.y).min() else { return nil }
        let unit = box.width / CGFloat(right - left + 1), path = CGMutablePath()
        for dot in dark {
            // A hair larger, so no lines show between neighbors.
            path.addRect(CGRect(x: box.minX + CGFloat(dot.x - left) * unit, y: box.minY + CGFloat(dot.y - top) * unit, width: unit * 1.02, height: unit * 1.02))
        }
        return path
    }
}
