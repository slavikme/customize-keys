import CoreGraphics
import Foundation

/// Reads the part of SVG that device drawings may use, and refuses everything else.
/// Files can come from strangers, so nothing here follows a link, opens another file or runs anything.
final class SVGReader: NSObject, XMLParserDelegate {
    private static let maximumSize = 1_000_000, maximumShapes = 5_000
    /// Moves, lines and curves of all shapes together. The BlackWidow has under half of this.
    private static let maximumCommands = 80_000
    private static let shapeNames: Set<String> = ["rect", "circle", "ellipse", "line", "polyline", "polygon", "path", "text"]
    private static let look: Set<String> = ["id", "transform", "fill", "stroke", "stroke-width", "opacity"]
    /// Every element that can be used, with every attribute it can have.
    private static let allowed: [String: Set<String>] = [
        "svg": ["xmlns", "viewBox", "id", "fill", "stroke", "stroke-width", "opacity", "font-size", "text-anchor"],
        "g": look.union(["data-key", "data-also", "data-name", "data-light", "font-size", "text-anchor"]),
        "title": ["id"],
        "rect": look.union(["data-part", "x", "y", "width", "height", "rx", "ry"]),
        "circle": look.union(["data-part", "cx", "cy", "r"]),
        "ellipse": look.union(["data-part", "cx", "cy", "rx", "ry"]),
        "line": look.union(["data-part", "x1", "y1", "x2", "y2"]),
        "polyline": look.union(["data-part", "points"]),
        "polygon": look.union(["data-part", "points"]),
        "path": look.union(["data-part", "data-serial", "d"]),
        "text": look.union(["data-part", "x", "y", "font-size", "text-anchor"]),
    ]

    /// What an element passes on to those inside it. The starting values are SVG's own.
    private struct Style {
        var transform = CGAffineTransform.identity
        var fill: Lighting.RGB? = .init(red: 0, green: 0, blue: 0), stroke: Lighting.RGB?
        var lineWidth: CGFloat = 1, opacity = 1.0
        var fontSize: CGFloat = 16, anchor: CGFloat = 0
    }

    private struct Element { let name: String, style: Style, line: Int, startsControl: Bool }

    private struct OpenControl { let key: KeyID?, also: Set<KeyID>, name: String, lightsOnlySymbols: Bool; var shapes: [DeviceDrawing.Shape] = [] }

    private struct Problem: Error { let message: String }

    private var elements: [Element] = []
    private var control: OpenControl?
    private var openText: (part: DeviceDrawing.Part, string: String)?
    private var bounds = CGRect.zero
    private var body: [DeviceDrawing.Shape] = [], controls: [DeviceDrawing.Control] = []
    private var shapeCount = 0, commandCount = 0
    private var usedMarks: Set<SerialNumber.Mark> = []
    private var usedKeys: Set<KeyID> = [], usedNames: Set<String> = []
    private var failure: DrawingError?

    static func read(_ data: Data) throws -> DeviceDrawing {
        guard data.count <= maximumSize else { throw DrawingError(line: 1, message: "The file is larger than 1 MB") }
        let text = try plainText(data)
        if let doctype = text.range(of: "<!DOCTYPE", options: .caseInsensitive) {
            throw DrawingError(line: 1 + text[..<doctype.lowerBound].count(where: \.isNewline), message: "Remove <!DOCTYPE>. It can't be used here")
        }
        // With a declaration of our own in front, one in the file can't choose another encoding.
        let reader = SVGReader(), parser = XMLParser(data: Data((#"<?xml version="1.0" encoding="UTF-8"?>"# + text).utf8))
        parser.shouldResolveExternalEntities = false
        parser.delegate = reader
        let finished = parser.parse()
        if let failure = reader.failure { throw failure }
        guard finished else {
            let reason = parser.parserError.map { " (\($0.localizedDescription))" } ?? ""
            let open = reader.elements.last.map { ". Check that <\($0.name)> on line \($0.line) is closed" } ?? ""
            throw DrawingError(line: max(1, parser.lineNumber), message: "This isn't valid SVG\(open)\(reason)")
        }
        return DeviceDrawing(bounds: reader.bounds, body: reader.body, controls: reader.controls)
    }

    /// The text without anything that could make the parser read it in another encoding, and so see other text than was checked.
    private static func plainText(_ data: Data) throws -> String {
        let notText = DrawingError(line: 1, message: "The file should be saved as UTF-8 text")
        guard var text = String(data: data, encoding: .utf8), !text.utf8.contains(0) else { throw notText }
        if text.first == "\u{FEFF}" { text.removeFirst() }
        guard text.hasPrefix("<?xml"), let end = text.range(of: "?>") else { return text }
        let declaration = text[..<end.upperBound]
        if declaration.contains("encoding"), declaration.range(of: #"\sencoding\s*=\s*["']utf-8["']"#, options: [.regularExpression, .caseInsensitive]) == nil { throw notText }
        // Its line breaks stay, so problems are still reported on the right line.
        return declaration.filter(\.isNewline) + text[end.upperBound...]
    }

    // MARK: Walking through the file

    private func attempt(_ parser: XMLParser, line: Int? = nil, _ work: () throws -> Void) {
        guard failure == nil else { return }
        do { try work() } catch {
            failure = DrawingError(line: line ?? parser.lineNumber, message: (error as? Problem)?.message ?? error.localizedDescription)
            parser.abortParsing()
        }
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
        attempt(parser) { try start(name, Attributes(element: name, values: attributes), line: parser.lineNumber) }
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        attempt(parser, line: elements.last?.line) { try end() }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if elements.last?.name == "text" { openText?.string += string }
    }

    func parser(_ parser: XMLParser, foundCDATA block: Data) {
        attempt(parser) { throw Problem(message: "CDATA can't be used") }
    }

    func parser(_ parser: XMLParser, foundProcessingInstructionWithTarget target: String, data: String?) {
        attempt(parser) { throw Problem(message: "<?\(target)?> can't be used") }
    }

    // `read` already refuses the document type these need to be in.
    func parser(_ parser: XMLParser, foundInternalEntityDeclarationWithName name: String, value: String?) { refuseEntity(parser) }
    func parser(_ parser: XMLParser, foundExternalEntityDeclarationWithName name: String, publicID: String?, systemID: String?) { refuseEntity(parser) }
    func parser(_ parser: XMLParser, foundUnparsedEntityDeclarationWithName name: String, publicID: String?, systemID: String?, notationName: String?) { refuseEntity(parser) }
    func parser(_ parser: XMLParser, foundAttributeDeclarationWithName name: String, forElement element: String, type: String?, defaultValue: String?) { refuseEntity(parser) }
    func parser(_ parser: XMLParser, foundElementDeclarationWithName name: String, model: String) { refuseEntity(parser) }
    private func refuseEntity(_ parser: XMLParser) { attempt(parser) { throw Problem(message: "Declarations such as <!ENTITY> can't be used") } }

    private func start(_ name: String, _ attributes: Attributes, line: Int) throws {
        guard let allowed = Self.allowed[name] else { throw Problem(message: "<\(name)> can't be used") }
        if let extra = attributes.values.keys.sorted().first(where: { !allowed.contains($0) }) {
            throw Problem(message: "\(extra) can't be used on <\(name)>")
        }
        guard (name == "svg") == elements.isEmpty else {
            throw Problem(message: elements.isEmpty ? "The file should start with <svg>, not <\(name)>" : "<svg> can't be inside another <svg>")
        }
        if let parent = elements.last?.name, name != "title", parent != "svg", parent != "g" { throw Problem(message: "<\(name)> can't be inside <\(parent)>") }

        let style = try style(attributes, inside: elements.last?.style ?? Style())
        var startsControl = false
        switch name {
        case "svg": try startDrawing(attributes)
        case "g": startsControl = try startControl(attributes)
        case "title": break
        default: try addShape(name, attributes, style)
        }
        elements.append(Element(name: name, style: style, line: line, startsControl: startsControl))
    }

    private func end() throws {
        guard let element = elements.popLast() else { return }
        if element.name == "text", let text = openText {
            openText = nil
            let string = text.string.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            guard !string.isEmpty else { throw Problem(message: "<text> is empty") }
            let style = element.style
            try append(.init(part: text.part, commands: [], text: .init(string: string, size: style.fontSize, anchor: style.anchor, transform: style.transform),
                         fill: style.fill, stroke: style.stroke, lineWidth: style.lineWidth, opacity: style.opacity))
        }
        if element.startsControl, let open = control {
            control = nil
            let finished = DeviceDrawing.Control(key: open.key, also: open.also, name: open.name, shapes: open.shapes, lightsOnlySymbols: open.lightsOnlySymbols)
            guard finished.bounds.width > 0, finished.bounds.height > 0 else {
                throw Problem(message: "“\(open.key?.description ?? open.name)” needs a shape with data-part=\"cap\", so it can be clicked")
            }
            controls.append(finished)
        }
    }

    // MARK: Elements

    private func startDrawing(_ attributes: Attributes) throws {
        guard attributes.values["xmlns"] == "http://www.w3.org/2000/svg" else { throw Problem(message: "<svg> needs xmlns=\"http://www.w3.org/2000/svg\"") }
        guard let text = attributes.values["viewBox"], let box = try? Scanner.numbers(text), box.count == 4, box[2] > 0, box[3] > 0 else {
            throw Problem(message: "<svg> needs a viewBox with four numbers, such as \"0 0 440 140\"")
        }
        guard box[2...].allSatisfy({ (1...10_000).contains($0) }), (0.02...50).contains(box[2] / box[3]) else {
            throw Problem(message: "The viewBox should be 1 to 10,000 wide and high, and not more than 50 times longer one way")
        }
        bounds = CGRect(x: box[0], y: box[1], width: box[2], height: box[3])
    }

    private func startControl(_ attributes: Attributes) throws -> Bool {
        let keyText = attributes.values["data-key"], nameText = attributes.values["data-name"]
        guard keyText != nil || nameText != nil else {
            if attributes.values["data-also"] != nil { throw Problem(message: "data-also needs data-key") }
            if attributes.values["data-light"] != nil { throw Problem(message: "data-light needs data-key or data-name") }
            return false
        }
        guard control == nil else { throw Problem(message: "A control can't be inside another control") }
        let light = attributes.values["data-light"]
        guard light == nil || light == "symbols" else { throw Problem(message: "data-light can only be \"symbols\"") }
        guard let keyText else {
            let name = nameText!.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { throw Problem(message: "data-name is empty") }
            guard attributes.values["data-also"] == nil else { throw Problem(message: "data-also needs data-key") }
            guard usedNames.insert(name).inserted else { throw Problem(message: "“\(name)” is used twice") }
            control = OpenControl(key: nil, also: [], name: name, lightsOnlySymbols: light != nil)
            return true
        }
        guard nameText == nil else { throw Problem(message: "Use data-key or data-name, not both") }
        func key(_ text: String) throws -> KeyID {
            guard let key = KeyID(text) else { throw Problem(message: "“\(text)” is not a known key") }
            // A press has to belong to one control.
            guard usedKeys.insert(key).inserted else { throw Problem(message: "“\(text)” is used twice") }
            return key
        }
        let main = try key(keyText)
        let also = try (attributes.values["data-also"] ?? "").split(whereSeparator: \.isWhitespace).map { try key(String($0)) }
        control = OpenControl(key: main, also: Set(also), name: main.displayName, lightsOnlySymbols: light != nil)
        return true
    }

    private func addShape(_ name: String, _ attributes: Attributes, _ style: Style) throws {
        shapeCount += 1
        guard shapeCount <= Self.maximumShapes else { throw Problem(message: "There are more than 5,000 shapes") }
        let part: DeviceDrawing.Part
        if control == nil {
            guard attributes.values["data-part"] == nil else { throw Problem(message: "data-part is only for shapes inside a control") }
            part = .body
        } else {
            switch attributes.values["data-part"] {
            case "cap": part = .cap
            case "legend": part = .legend
            case "print": part = .print
            default: throw Problem(message: "A shape inside a control needs data-part=\"cap\", \"legend\" or \"print\"")
            }
        }
        if name == "text" {
            guard part != .cap else { throw Problem(message: "<text> can't be a cap") }
            openText = (part, "")
            return
        }
        let commands = try Self.commands(name, attributes).map { $0.applying(style.transform) }
        commandCount += commands.count
        guard commandCount <= Self.maximumCommands else { throw Problem(message: "The drawing is too detailed. All paths together can have 80,000 points") }
        var serial: SerialNumber.Mark?
        if let mark = attributes.values["data-serial"] {
            guard control == nil else { throw Problem(message: "data-serial can't be inside a control") }
            serial = SerialNumber.Mark(rawValue: mark)
            guard let serial else { throw Problem(message: "data-serial can only be \"text\" or \"code\"") }
            guard usedMarks.insert(serial).inserted else { throw Problem(message: "data-serial=\"\(mark)\" is used twice") }
        }
        try append(.init(part: part, commands: commands, text: nil, fill: name == "line" ? nil : style.fill, stroke: style.stroke, lineWidth: style.lineWidth, opacity: style.opacity, serial: serial))
    }

    private func append(_ shape: DeviceDrawing.Shape) throws {
        // Transforms inside each other multiply, so sensible numbers can still end up endless.
        let place = shape.text?.transform ?? .identity
        let numbers = shape.commands.flatMap(\.points).flatMap { [$0.x, $0.y] } + [place.a, place.b, place.c, place.d, place.tx, place.ty, shape.lineWidth]
        guard numbers.allSatisfy({ abs($0) <= Scanner.largest }) else { throw Problem(message: "A shape is far too large. Check its transforms") }
        if control == nil { body.append(shape) } else { control?.shapes.append(shape) }
    }

    // MARK: Attributes

    private struct Attributes {
        let element: String
        let values: [String: String]

        func number(_ name: String, default fallback: CGFloat? = 0) throws -> CGFloat {
            guard let text = values[name] else {
                guard let fallback else { throw Problem(message: "<\(element)> needs \(name)") }
                return fallback
            }
            guard let numbers = try? Scanner.numbers(text), numbers.count == 1 else {
                throw Problem(message: "\(name)=\"\(text.prefix(40))\" should be a plain number in millimeters, without a unit")
            }
            return numbers[0]
        }

        func size(_ name: String, default fallback: CGFloat? = nil) throws -> CGFloat {
            let number = try number(name, default: fallback)
            guard number >= 0 else { throw Problem(message: "\(name) can't be below 0") }
            return number
        }
    }

    private func style(_ attributes: Attributes, inside parent: Style) throws -> Style {
        var style = parent
        func color(_ name: String, _ inherited: Lighting.RGB?) throws -> Lighting.RGB? {
            guard let text = attributes.values[name] else { return inherited }
            if text == "none" { return nil }
            let digits = text.dropFirst()
            let long = digits.count == 3 ? digits.map { "\($0)\($0)" }.joined() : String(digits)
            guard text.hasPrefix("#"), let color = Lighting.RGB("#" + long) else {
                throw Problem(message: "\(name)=\"\(text.prefix(40))\" should be a color such as #FF8800, or none")
            }
            return color
        }
        let own = try attributes.values["transform"].map(Self.transform) ?? .identity
        style.transform = own.concatenating(parent.transform)
        style.fill = try color("fill", parent.fill)
        style.stroke = try color("stroke", parent.stroke)
        // A line grows along with what it belongs to.
        let growth = sqrt(abs(own.a * own.d - own.b * own.c))
        style.lineWidth = attributes.values["stroke-width"] == nil ? parent.lineWidth * growth
            : try attributes.size("stroke-width") * sqrt(abs(style.transform.a * style.transform.d - style.transform.b * style.transform.c))
        let opacity = try attributes.number("opacity", default: 1)
        guard (0...1).contains(opacity) else { throw Problem(message: "opacity should be between 0 and 1") }
        style.opacity *= opacity
        style.fontSize = try attributes.size("font-size", default: parent.fontSize)
        switch attributes.values["text-anchor"] {
        case nil: break
        case "start": style.anchor = 0
        case "middle": style.anchor = 0.5
        case "end": style.anchor = 1
        case let other?: throw Problem(message: "text-anchor=\"\(other.prefix(40))\" should be start, middle or end")
        }
        if attributes.element == "text" {
            style.transform = CGAffineTransform(translationX: try attributes.number("x"), y: try attributes.number("y")).concatenating(style.transform)
        }
        return style
    }

    private static func transform(_ text: String) throws -> CGAffineTransform {
        var result = CGAffineTransform.identity
        var scanner = Scanner(text)
        scanner.skipSeparators()
        while !scanner.isAtEnd {
            let name = scanner.word()
            guard scanner.take("("), let values = try? scanner.numbersUntilEnd(")") else {
                throw Problem(message: "transform=\"\(text.prefix(40))\" isn't written correctly")
            }
            let step: CGAffineTransform
            switch (name, values.count) {
            case ("translate", 1): step = CGAffineTransform(translationX: values[0], y: 0)
            case ("translate", 2): step = CGAffineTransform(translationX: values[0], y: values[1])
            case ("scale", 1): step = CGAffineTransform(scaleX: values[0], y: values[0])
            case ("scale", 2): step = CGAffineTransform(scaleX: values[0], y: values[1])
            case ("rotate", 1): step = CGAffineTransform(rotationAngle: values[0] * .pi / 180)
            case ("rotate", 3):
                step = CGAffineTransform(translationX: -values[1], y: -values[2])
                    .concatenating(CGAffineTransform(rotationAngle: values[0] * .pi / 180))
                    .concatenating(CGAffineTransform(translationX: values[1], y: values[2]))
            case ("matrix", 6): step = CGAffineTransform(a: values[0], b: values[1], c: values[2], d: values[3], tx: values[4], ty: values[5])
            case ("translate", _), ("scale", _), ("rotate", _), ("matrix", _): throw Problem(message: "\(name) in transform has the wrong number of values")
            default: throw Problem(message: "\(name) can't be used in transform. Use translate, rotate, scale or matrix")
            }
            // The last one written applies first.
            result = step.concatenating(result)
            scanner.skipSeparators()
        }
        return result
    }

    // MARK: Shapes

    private static func commands(_ name: String, _ attributes: Attributes) throws -> [DeviceDrawing.Command] {
        switch name {
        case "rect":
            let x = try attributes.number("x"), y = try attributes.number("y")
            let width = try attributes.size("width"), height = try attributes.size("height")
            // One radius stands for both.
            let rx = try attributes.size("rx", default: try attributes.size("ry", default: 0)), ry = try attributes.size("ry", default: rx)
            return rectangle(CGRect(x: x, y: y, width: width, height: height), rx: min(rx, width / 2), ry: min(ry, height / 2))
        case "circle":
            let radius = try attributes.size("r")
            return oval(x: try attributes.number("cx"), y: try attributes.number("cy"), rx: radius, ry: radius)
        case "ellipse":
            return oval(x: try attributes.number("cx"), y: try attributes.number("cy"), rx: try attributes.size("rx"), ry: try attributes.size("ry"))
        case "line":
            return [.move(CGPoint(x: try attributes.number("x1"), y: try attributes.number("y1"))), .line(CGPoint(x: try attributes.number("x2"), y: try attributes.number("y2")))]
        case "polyline", "polygon":
            guard let numbers = try? Scanner.numbers(attributes.values["points"] ?? ""), numbers.count >= 4, numbers.count.isMultiple(of: 2) else {
                throw Problem(message: "<\(name)> needs points with two numbers for each, such as \"0,0 10,0 10,5\"")
            }
            let points = stride(from: 0, to: numbers.count, by: 2).map { CGPoint(x: numbers[$0], y: numbers[$0 + 1]) }
            return [.move(points[0])] + points.dropFirst().map(DeviceDrawing.Command.line) + (name == "polygon" ? [.close] : [])
        default:
            let text = attributes.values["d"] ?? ""
            guard let commands = SVGPath.commands(text), !commands.isEmpty else { throw Problem(message: "The path \"\(text.prefix(40))\" isn't written correctly") }
            return commands
        }
    }

    /// How far a curve's control points are along a quarter circle's tangents.
    private static let quarter: CGFloat = 0.5522847498307936

    private static func rectangle(_ box: CGRect, rx: CGFloat, ry: CGFloat) -> [DeviceDrawing.Command] {
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
        let left = box.minX, right = box.maxX, top = box.minY, bottom = box.maxY
        guard rx > 0, ry > 0 else { return [.move(point(left, top)), .line(point(right, top)), .line(point(right, bottom)), .line(point(left, bottom)), .close] }
        let dx = rx * (1 - quarter), dy = ry * (1 - quarter)
        return [
            .move(point(left + rx, top)), .line(point(right - rx, top)),
            .curve(point(right - dx, top), point(right, top + dy), point(right, top + ry)), .line(point(right, bottom - ry)),
            .curve(point(right, bottom - dy), point(right - dx, bottom), point(right - rx, bottom)), .line(point(left + rx, bottom)),
            .curve(point(left + dx, bottom), point(left, bottom - dy), point(left, bottom - ry)), .line(point(left, top + ry)),
            .curve(point(left, top + dy), point(left + dx, top), point(left + rx, top)), .close,
        ]
    }

    private static func oval(x: CGFloat, y: CGFloat, rx: CGFloat, ry: CGFloat) -> [DeviceDrawing.Command] {
        rectangle(CGRect(x: x - rx, y: y - ry, width: 2 * rx, height: 2 * ry), rx: rx, ry: ry)
    }
}

extension DeviceDrawing.Command {
    var points: [CGPoint] {
        switch self {
        case .move(let point), .line(let point): [point]
        case .curve(let first, let second, let end): [first, second, end]
        case .close: []
        }
    }

    func applying(_ transform: CGAffineTransform) -> Self {
        switch self {
        case .move(let point): .move(point.applying(transform))
        case .line(let point): .line(point.applying(transform))
        case .curve(let first, let second, let end): .curve(first.applying(transform), second.applying(transform), end.applying(transform))
        case .close: .close
        }
    }
}

// MARK: - Text to numbers

/// Reads the number lists inside SVG attributes. Numbers may touch when it is clear where one ends, as in `1.5.5-2`.
private struct Scanner {
    struct Unreadable: Error {}
    /// Far more than any device needs, and small enough that adding them up stays exact.
    static let largest = 1_000_000.0

    private let bytes: [UInt8]
    private var index = 0

    init(_ text: String) { bytes = Array(text.utf8) }

    var isAtEnd: Bool { index == bytes.count }
    var next: UInt8? { index < bytes.count ? bytes[index] : nil }

    static func numbers(_ text: String) throws -> [CGFloat] {
        var scanner = Scanner(text)
        return try scanner.numbersUntilEnd(nil)
    }

    mutating func skipSpaces() { while let byte = next, [0x20, 0x09, 0x0A, 0x0D].contains(byte) { index += 1 } }

    /// Spaces, with at most one comma among them.
    mutating func skipSeparators() { skipSpaces(); if next == UInt8(ascii: ",") { index += 1; skipSpaces() } }

    mutating func take(_ character: Unicode.Scalar) -> Bool {
        skipSpaces()
        guard next == UInt8(ascii: character) else { return false }
        index += 1
        return true
    }

    mutating func word() -> String {
        skipSpaces()
        let start = index
        while let byte = next, (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(byte | 0x20) { index += 1 }
        return String(decoding: bytes[start..<index], as: UTF8.self)
    }

    /// The next letter, if a letter is next.
    mutating func letter() -> Character? {
        skipSpaces()
        guard let byte = next, (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(byte | 0x20) else { return nil }
        index += 1
        return Character(Unicode.Scalar(byte))
    }

    var startsNumber: Bool { next.map { "+-.0123456789".utf8.contains($0) } ?? false }

    mutating func number() throws -> CGFloat {
        skipSpaces()
        let start = index
        func isDigit(_ at: Int) -> Bool { at < bytes.count && (0x30...0x39).contains(bytes[at]) }
        if let byte = next, "+-".utf8.contains(byte) { index += 1 }
        while isDigit(index) { index += 1 }
        if next == UInt8(ascii: ".") { index += 1; while isDigit(index) { index += 1 } }
        if let byte = next, byte | 0x20 == UInt8(ascii: "e") {
            let digits = index + 1 < bytes.count && "+-".utf8.contains(bytes[index + 1]) ? index + 2 : index + 1
            if isDigit(digits) { index = digits; while isDigit(index) { index += 1 } }
        }
        guard let value = Double(String(decoding: bytes[start..<index], as: UTF8.self)), abs(value) <= Self.largest else { throw Unreadable() }
        return value
    }

    /// One digit, which may touch what follows.
    mutating func flag() throws -> Bool {
        skipSpaces()
        guard let byte = next, byte == 0x30 || byte == 0x31 else { throw Unreadable() }
        index += 1
        return byte == 0x31
    }

    /// Everything up to the end of the text, or up to and including `end`.
    mutating func numbersUntilEnd(_ end: Unicode.Scalar?) throws -> [CGFloat] {
        var result: [CGFloat] = []
        skipSpaces()
        while !isAtEnd, end == nil || next != UInt8(ascii: end!) {
            if !result.isEmpty { skipSeparators() }
            result.append(try number())
            skipSpaces()
        }
        if let end, !take(end) { throw Unreadable() }
        return result
    }
}

/// The `d` attribute of a path. Every kind of curve becomes a cubic one.
enum SVGPath {
    /// Nil if it isn't written correctly.
    static func commands(_ text: String) -> [DeviceDrawing.Command]? { try? read(text) }

    private static func read(_ text: String) throws -> [DeviceDrawing.Command] {
        var scanner = Scanner(text), result: [DeviceDrawing.Command] = []
        var here = CGPoint.zero, start = CGPoint.zero
        /// The last control point, which `S` and `T` mirror. Each only mirrors its own kind.
        var cubic: CGPoint?, quadratic: CGPoint?
        var command: Character = " "

        scanner.skipSpaces()
        while !scanner.isAtEnd {
            if let letter = scanner.letter() {
                command = letter
            } else {
                // Without a letter the last command goes on, and more points after a move are lines.
                scanner.skipSeparators()
                guard scanner.startsNumber, !result.isEmpty, command.lowercased() != "z" else { throw Scanner.Unreadable() }
                if command == "M" { command = "L" } else if command == "m" { command = "l" }
            }
            guard !result.isEmpty || command.lowercased() == "m" else { throw Scanner.Unreadable() }

            let origin = command.isLowercase ? here : .zero, before = here
            func number() throws -> CGFloat { scanner.skipSeparators(); return try scanner.number() }
            func point() throws -> CGPoint { let x = try number(), y = try number(); return CGPoint(x: origin.x + x, y: origin.y + y) }
            func mirrored(_ control: CGPoint?) -> CGPoint { control.map { CGPoint(x: 2 * before.x - $0.x, y: 2 * before.y - $0.y) } ?? before }
            func curve(_ control: CGPoint, _ end: CGPoint) -> DeviceDrawing.Command {
                .curve(CGPoint(x: before.x + (control.x - before.x) * 2 / 3, y: before.y + (control.y - before.y) * 2 / 3),
                       CGPoint(x: end.x + (control.x - end.x) * 2 / 3, y: end.y + (control.y - end.y) * 2 / 3), end)
            }
            var nextCubic: CGPoint?, nextQuadratic: CGPoint?

            switch command.lowercased() {
            case "m": here = try point(); start = here; result.append(.move(here))
            case "l": here = try point(); result.append(.line(here))
            case "h": here.x = origin.x + (try number()); result.append(.line(here))
            case "v": here.y = origin.y + (try number()); result.append(.line(here))
            case "c", "s":
                let first = command.lowercased() == "s" ? mirrored(cubic) : try point()
                let second = try point()
                here = try point(); nextCubic = second
                result.append(.curve(first, second, here))
            case "q", "t":
                let control = command.lowercased() == "t" ? mirrored(quadratic) : try point()
                here = try point(); nextQuadratic = control
                result.append(curve(control, here))
            case "a":
                let rx = abs(try number()), ry = abs(try number()), turn = try number() * .pi / 180
                scanner.skipSeparators()
                let large = try scanner.flag()
                scanner.skipSeparators()
                let sweep = try scanner.flag()
                here = try point()
                result += try arc(from: before, to: here, rx: rx, ry: ry, turn: turn, large: large, sweep: sweep)
            case "z": here = start; result.append(.close)
            default: throw Scanner.Unreadable()
            }
            cubic = nextCubic; quadratic = nextQuadratic
            scanner.skipSpaces()
        }
        return result
    }

    /// Finds the ellipse through both ends, as SVG 1.1 describes in appendix F.6, then follows it in curves of up to 90 degrees.
    private static func arc(from: CGPoint, to: CGPoint, rx: CGFloat, ry: CGFloat, turn: CGFloat, large: Bool, sweep: Bool) throws -> [DeviceDrawing.Command] {
        guard from != to else { return [] }
        guard rx > 0, ry > 0 else { return [.line(to)] }
        let cosine = cos(turn), sine = sin(turn)
        let halfX = (from.x - to.x) / 2, halfY = (from.y - to.y) / 2
        let x = cosine * halfX + sine * halfY, y = cosine * halfY - sine * halfX

        // Radii too short to reach both ends grow until they do.
        let reach = (x / rx) * (x / rx) + (y / ry) * (y / ry)
        let rx = reach > 1 ? rx * sqrt(reach) : rx, ry = reach > 1 ? ry * sqrt(reach) : ry
        let across = (rx * y) * (rx * y) + (ry * x) * (ry * x)
        let distance = sqrt(max(0, (rx * ry) * (rx * ry) / across - 1)) * (large == sweep ? -1 : 1)
        let centerX = distance * rx * y / ry, centerY = -distance * ry * x / rx

        let first = atan2((y - centerY) / ry, (x - centerX) / rx)
        var angle = atan2((-y - centerY) / ry, (-x - centerX) / rx) - first
        if sweep, angle < 0 { angle += 2 * .pi } else if !sweep, angle > 0 { angle -= 2 * .pi }

        // Radii close to nothing can't be calculated with.
        guard [rx, ry, centerX, centerY, first, angle].allSatisfy(\.isFinite) else { throw Scanner.Unreadable() }

        /// From the ellipse's own circle of radius 1 back to the drawing.
        func place(_ px: CGFloat, _ py: CGFloat) -> CGPoint {
            let sx = rx * px + centerX, sy = ry * py + centerY
            return CGPoint(x: cosine * sx - sine * sy + (from.x + to.x) / 2, y: sine * sx + cosine * sy + (from.y + to.y) / 2)
        }
        let count = max(1, Int((abs(angle) / (.pi / 2) - 1e-9).rounded(.up)))
        let step = angle / CGFloat(count), length = 4 / 3 * tan(step / 4)
        return (0..<count).map { index in
            let a = first + step * CGFloat(index), b = a + step
            return .curve(place(cos(a) - length * sin(a), sin(a) + length * cos(a)), place(cos(b) + length * sin(b), sin(b) - length * cos(b)),
                          index == count - 1 ? to : place(cos(b), sin(b)))
        }
    }
}
