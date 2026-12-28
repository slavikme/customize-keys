import CoreGraphics
import Foundation
import CoreImage
import Testing
@testable import KeysCore

struct SVGReaderTests {
    private func read(_ content: String) throws -> DeviceDrawing {
        try DeviceDrawing(svg: Data(#"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 40">\#(content)</svg>"#.utf8))
    }

    private func problem(_ svg: Data) -> DrawingError? {
        do { _ = try DeviceDrawing(svg: svg); return nil } catch { return error as? DrawingError }
    }

    private func problem(_ content: String) -> DrawingError? {
        do { _ = try read(content); return nil } catch { return error as? DrawingError }
    }

    @Test func readsAKey() throws {
        let drawing = try read(##"<rect width="100" height="40"/><g data-key="keyboard.a"><rect data-part="cap" x="10" y="10" width="18" height="18" rx="2"/><text data-part="legend" x="19" y="20" font-size="4" text-anchor="middle" fill="#fff"> A </text></g>"##)
        #expect(drawing.bounds == CGRect(x: 0, y: 0, width: 100, height: 40))
        #expect(drawing.body.count == 1 && drawing.body[0].part == .body)
        #expect(drawing.controls.map(\.key) == [KeyID("keyboard.a")])
        #expect(drawing.controls[0].name == "A")
        #expect(drawing.controls[0].bounds == CGRect(x: 10, y: 10, width: 18, height: 18))
        let legend = drawing.controls[0].shapes[1]
        #expect(legend.part == .legend && legend.fill == .white && legend.commands.isEmpty)
        #expect(legend.text == .init(string: "A", size: 4, anchor: 0.5, transform: CGAffineTransform(translationX: 19, y: 20)))
    }

    @Test func tellsPrintedSymbolsFromLitOnes() throws {
        let shapes = try read(#"<g data-key="keyboard.f9"><rect data-part="cap" width="9" height="9"/><circle data-part="legend" r="1"/><circle data-part="print" r="1"/></g>"#).controls[0].shapes
        #expect(shapes.map(\.part) == [.cap, .legend, .print])
    }

    @Test func appliesNestedTransforms() throws {
        let drawing = try read(##"<g transform="translate(10 5)"><g data-key="keyboard.a" transform="scale(2)"><rect data-part="cap" width="5" height="5" stroke="#000" stroke-width="0.5"/></g></g>"##)
        #expect(drawing.controls[0].bounds == CGRect(x: 10, y: 5, width: 10, height: 10))
        #expect(drawing.controls[0].shapes[0].lineWidth == 1)
        // The one written last applies first.
        let turned = try read(#"<path transform="translate(20,10) rotate(90)" d="M5 0L5 1"/>"#).body[0].path.boundingBox
        #expect(abs(turned.minX - 19) < 1e-9 && abs(turned.maxX - 20) < 1e-9 && abs(turned.minY - 15) < 1e-9)
        let around = try read(#"<path transform="rotate(180 5 5)" d="M0 0L1 0"/>"#).body[0].path.boundingBox
        #expect(abs(around.maxX - 10) < 1e-9 && abs(around.maxY - 10) < 1e-9)
    }

    @Test func groupsPassOnTheirLook() throws {
        let shapes = try read(##"<rect width="1" height="1"/><g fill="none" stroke="#FF0000" stroke-width="2" opacity="0.5"><rect width="1" height="1" opacity="0.5"/><rect width="1" height="1" fill="#00f"/></g>"##).body
        #expect(shapes[0].fill == Lighting.RGB("#000000") && shapes[0].stroke == nil && shapes[0].opacity == 1)
        #expect(shapes[1].fill == nil && shapes[1].stroke == Lighting.RGB("#FF0000") && shapes[1].lineWidth == 2 && shapes[1].opacity == 0.25)
        #expect(shapes[2].fill == Lighting.RGB("#0000FF"))
    }

    @Test func readsNamesAndOtherKeys() throws {
        let drawing = try read(#"<g data-name="Fn"><circle data-part="cap" cx="5" cy="5" r="4"/></g><g data-key="razer.rollerUp" data-also="media.volumeUp"><rect data-part="cap" x="20" width="5" height="5"/></g>"#)
        #expect(drawing.controls.map(\.id) == ["name:Fn", "razer.rollerUp"])
        #expect(drawing.controls[0].key == nil && drawing.controls[0].name == "Fn")
        #expect(drawing.controls[1].also == [KeyID("media.volumeUp")!])
    }

    @Test func findsTheTopmostControl() throws {
        let drawing = try read(#"<g data-key="keyboard.a"><rect data-part="cap" width="20" height="20"/></g><g data-key="keyboard.b"><rect data-part="cap" x="10" width="20" height="20"/></g><g data-key="keyboard.c"><circle data-part="cap" cx="50" cy="20" r="10"/></g>"#)
        #expect(drawing.control(at: CGPoint(x: 15, y: 5))?.key == KeyID("keyboard.b"))
        #expect(drawing.control(at: CGPoint(x: 5, y: 5))?.key == KeyID("keyboard.a"))
        #expect(drawing.control(at: CGPoint(x: 50, y: 20))?.key == KeyID("keyboard.c"))
        #expect(drawing.control(at: CGPoint(x: 41, y: 11)) == nil, "the corner next to a round key")
    }

    /// Each is refused for the right reason, not because something else about it is wrong.
    @Test(arguments: [
        ("<script/>", "script"), ("<style/>", "style"), ("<defs/>", "defs"), ("<image/>", "image"), ("<use/>", "use"), ("<a/>", "<a>"),
        ("<foreignObject/>", "foreignObject"), ("<svg/>", "svg"), (#"<text>a<tspan>b</tspan></text>"#, "tspan"), (#"<?xml-stylesheet href="x"?>"#, "xml-stylesheet"),
        (#"<rect width="1" height="1" onclick="x"/>"#, "onclick"), (#"<rect width="1" height="1" style="fill:red"/>"#, "style"), (#"<g data-part="cap"/>"#, "data-part"),
        (#"<rect width="10px" height="5"/>"#, "10px"), (#"<rect width="inf" height="5"/>"#, "inf"), (#"<rect width="1e9" height="5"/>"#, "1e9"),
        (#"<rect width="-1" height="5"/>"#, "width"), (#"<rect height="5"/>"#, "width"),
        (#"<rect width="1" height="1" fill="url(#x)"/>"#, "url(#x)"), (#"<rect width="1" height="1" fill="red"/>"#, "red"), (#"<rect width="1" height="1" opacity="2"/>"#, "opacity"),
        (#"<rect width="1" height="1" transform="skewX(5)"/>"#, "skewX"), (#"<rect width="1" height="1" transform="scale(1 2 3)"/>"#, "scale"),
        (#"<path d="M 0"/>"#, "M 0"), (#"<path d="L 0 0"/>"#, "L 0 0"), (#"<path d=""/>"#, "path"), (#"<path d="M0 0 a1 1 0 2 0 1 1"/>"#, "a1 1"), (#"<polygon points="1 2 3"/>"#, "points"),
        (#"<g data-key="keyboard.nope"/>"#, "keyboard.nope"), (#"<g data-key="keyboard.a"/>"#, "cap"), (#"<g data-name=" "/>"#, "data-name"),
        (#"<g data-key="keyboard.a" data-name="A"/>"#, "data-name"), (#"<g data-also="keyboard.a"/>"#, "data-also"),
        (#"<g data-key="keyboard.a"><g data-key="keyboard.b"/></g>"#, "inside"),
        (#"<g data-key="keyboard.a"><rect width="1" height="1"/></g>"#, "data-part"), (#"<rect data-part="cap" width="1" height="1"/>"#, "data-part"),
        (#"<g data-key="keyboard.a"><text data-part="cap">a</text></g>"#, "cap"), (#"<g data-key="keyboard.a"><line data-part="cap" x2="5"/></g>"#, "cap"),
        ("<rect>", "rect"),
    ])
    func refuses(_ content: String, _ reason: String) throws {
        let message = try #require(problem(content)?.message)
        #expect(message.contains(reason), "\(message)")
    }

    @Test func refusesTheSameKeyTwice() {
        func key(_ x: Int, _ attributes: String) -> String { #"<g \#(attributes)><rect data-part="cap" x="\#(x)" width="5" height="5"/></g>"# }
        #expect(problem(key(0, #"data-key="keyboard.a""#) + key(9, #"data-key="keyboard.b""#)) == nil)
        #expect(problem(key(0, #"data-key="keyboard.a""#) + key(9, #"data-key="keyboard.a""#))?.message.contains("keyboard.a") == true)
        #expect(problem(key(0, #"data-key="keyboard.a" data-also="media.mute""#) + key(9, #"data-key="media.mute""#))?.message.contains("media.mute") == true)
        #expect(problem(key(0, #"data-name="Fn""#) + key(9, #"data-name="Fn""#))?.message.contains("Fn") == true)
    }

    @Test func refusesEntitiesAndOtherEncodings() {
        let svg = #"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1 1"/>"#
        #expect(problem(Data((#"<?xml version="1.0" encoding="UTF-8"?>"# + svg).utf8)) == nil)
        for hostile in [#"<!DOCTYPE svg [<!ENTITY a "b">]>"#, #"<!DOCTYPE svg SYSTEM "file:///etc/hosts">"#] {
            #expect(problem(Data((hostile + svg).utf8))?.message.contains("DOCTYPE") == true)
        }
        // Written another way, a document type could slip past.
        #expect(problem((#"<!DOCTYPE svg>"# + svg).data(using: .utf16)!)?.message.contains("UTF-8") == true)
        #expect(problem(Data((#"<?xml version="1.0" encoding="UTF-7"?>"# + svg).utf8))?.message.contains("UTF-8") == true)
    }

    /// The parser guesses the encoding by itself, so nothing may make it read other text than was checked.
    @Test func cannotHideADocumentType() {
        let svg = #"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1 1"/>"#, mark = "\u{FEFF}"
        let hidden = #"+ADwAIQ-DOCTYPE svg [+ADwAIQ-ENTITY a "b"+AD4]+AD4-"#
        #expect(problem(Data((mark + svg).utf8)) == nil, "a byte order mark alone is fine")
        #expect(problem(Data((mark + #"<?xml version="1.0" encoding="UTF-7"?>"# + hidden + svg).utf8))?.message.contains("UTF-8") == true)
        #expect(problem(Data((#"<?xml version=">" encoding="UTF-7"?>"# + hidden + svg).utf8))?.message.contains("UTF-8") == true)
        // Only the first declaration is removed, so a second one must not count.
        for second in [#"<?xml version="1.0" encoding="UTF-7"?>"#, #"<?xml version="1.0" encoding="ISO-8859-1"?>"#] {
            #expect(problem(Data((#"<?xml version="1.0"?>"# + second + hidden + svg).utf8)) != nil)
            #expect(problem(Data((#"<?xml version="1.0"?>"# + second + svg).utf8)) != nil)
            #expect(problem(Data((" " + second + svg).utf8)) != nil)
        }
        // UTF-16 text made of plain letters is also valid UTF-8, with a zero after each letter.
        #expect(problem(("<!DOCTYPE svg>" + svg).data(using: .utf16LittleEndian)!)?.message.contains("UTF-8") == true)
        // Removing the first line must not move the others.
        #expect(problem(Data(("<?xml version=\"1.0\"\n?>\n" + #"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1 1"><script/></svg>"#).utf8))?.line == 3)
    }

    @Test(arguments: [
        #"<path d="M0 0A1e-200 1e-200 0 0 1 1 1"/>"#, #"<path d="M0 0A1e-160 1e6 0 0 1 1e6 1e6"/>"#, #"<path d="M0 0A1e-300 1 45 1 0 1e-300 0"/>"#,
        #"<path d="M0 0a1e6 1e6 0 0 1 1e-300 1e-300"/>"#, String(repeating: #"<g transform="scale(1000000)">"#, count: 60) + #"<rect width="1" height="1"/>"# + String(repeating: "</g>", count: 60),
        #"<g transform="scale(1000000)"><g transform="scale(1000000)"><text x="5" y="5">a</text></g></g>"#,
    ])
    func extremeNumbersNeverBreakIt(_ content: String) throws {
        guard let drawing = try? read(content) else { return }
        for command in drawing.body.flatMap(\.commands) {
            let points: [CGPoint] = switch command { case .move(let a), .line(let a): [a]; case .curve(let a, let b, let c): [a, b, c]; case .close: [] }
            #expect(points.allSatisfy { $0.x.isFinite && $0.y.isFinite })
        }
    }

    @Test func refusesHugeFiles() {
        let shape = #"<rect width="1" height="1"/>"#
        #expect(problem(String(repeating: shape, count: 5_000)) == nil)
        #expect(problem(String(repeating: shape, count: 5_001))?.message.contains("5,000") == true)
        #expect(problem(Data(repeating: 0x20, count: 1_000_001))?.message.contains("1 MB") == true)
        #expect(problem(String(repeating: "<g>", count: 50_000)) != nil, "deep nesting ends in an error, not a crash")
    }

    @Test(arguments: [#"viewBox="0 0 0 5""#, #"viewBox="0 0 5""#, "", #"viewBox="0 0 5 5" width="5""#])
    func needsAUsableSize(_ attributes: String) {
        #expect(problem(Data(#"<svg xmlns="http://www.w3.org/2000/svg" \#(attributes)/>"#.utf8)) != nil)
    }

    @Test func needsToBeAnSVG() {
        #expect(problem(Data("<html/>".utf8))?.message.contains("html") == true)
        #expect(problem(Data(#"<svg viewBox="0 0 1 1"/>"#.utf8))?.message.contains("xmlns") == true)
        #expect(problem(Data("hello".utf8)) != nil)
        #expect(problem(Data()) != nil)
    }

    @Test func saysWhereTheProblemIs() throws {
        let script = try #require(problem("\n\n<script/>"))
        #expect(script.line == 3 && script.localizedDescription.contains("Line 3") && script.localizedDescription.contains("script"))
        #expect(problem("\n<g data-key=\"keyboard.a\">\n\n</g>")?.line == 2, "where the key starts, not where it ends")
    }

    @Test func readsEveryPathCommand() throws {
        let shape = try read(#"<path d="M0 0h10v10H0V0z m20 0 l5 5 q5 0 5 5 t5 5 c1 1 2 2 3 3 s1 1 2 2 a4 4 0 0 1 4 4"/>"#).body[0]
        #expect(shape.commands.first == .move(.zero))
        #expect(shape.commands[4] == .line(.zero) && shape.commands[5] == .close)
        #expect(shape.commands[6] == .move(CGPoint(x: 20, y: 0)))
        guard case .curve(_, _, let end)? = shape.commands.last else { Issue.record("an arc becomes a curve"); return }
        #expect(abs(end.x - 44) < 1e-9 && abs(end.y - 24) < 1e-9)
        #expect(shape.path.boundingBox.minX == 0)
    }

    @Test func pathNumbersCanTouch() throws {
        #expect(try read(#"<path d="M1.5.5-2-3 4e0,5"/>"#).body[0].commands == [.move(.init(x: 1.5, y: 0.5)), .line(.init(x: -2, y: -3)), .line(.init(x: 4, y: 5))])
        // Two arc flags may be written without a space.
        #expect(try read(#"<path d="M0 0a5 5 0 0110 0"/>"#).body[0].commands == (try read(#"<path d="M0 0a5 5 0 0 1 10 0"/>"#).body[0].commands))
    }

    @Test func arcsBendTheRightWay() throws {
        func box(_ flags: String) throws -> CGRect { try read(#"<path d="M0 0A5 5 0 \#(flags) 10 0"/>"#).body[0].path.boundingBoxOfPath }
        let up = try box("0 1"), down = try box("0 0")
        #expect(abs(up.minY + 5) < 0.01 && abs(up.maxY) < 0.01, "clockwise on a screen, where y points down")
        #expect(abs(down.maxY - 5) < 0.01 && abs(down.minY) < 0.01)
        // Too small to reach, so it grows until it does.
        let grown = try read(#"<path d="M0 0A1 1 0 0 1 10 0"/>"#).body[0].path.boundingBoxOfPath
        #expect(abs(grown.minY + 5) < 0.01)
    }

    @Test func readsTheOtherShapes() throws {
        let shapes = try read(#"<ellipse cx="10" cy="10" rx="4" ry="2"/><line x1="1" y1="2" x2="3" y2="4"/><polyline points="0,0 1,0 1,1"/><polygon points="0,0 1,0 1,1"/><title>Hi</title>"#).body
        #expect(shapes.count == 4)
        let ellipse = shapes[0].path.boundingBoxOfPath
        #expect(abs(ellipse.minX - 6) < 1e-9 && abs(ellipse.maxY - 12) < 1e-9)
        #expect(shapes[1].commands == [.move(.init(x: 1, y: 2)), .line(.init(x: 3, y: 4))])
        #expect(shapes[2].commands.count == 3 && shapes[3].commands.last == .close)
    }
}

let deviceExample = """
{
  "format": 1,
  "id": "razer-blackwidow-v4-lp-hyperspeed",
  "name": "BlackWidow V4 Low-Profile HyperSpeed",
  "maker": "Razer",
  "kind": "keyboard",
  "match": [{ "vendorID": "0x1532", "productIDs": ["0x02CC", "0x02C9"] }],
  "layouts": [{ "id": "us", "name": "US", "file": "layout.svg" }],
  "lights": ["keyboard.escape - keyboard.f1"]
}
"""

struct DeviceFileTests {
    private func problem(_ text: String) -> ConfigError? {
        do { _ = try DeviceFile.read(text); return nil } catch { return error as? ConfigError }
    }

    @Test func reads() throws {
        let file = try DeviceFile.read(deviceExample)
        #expect(file.id == "razer-blackwidow-v4-lp-hyperspeed" && file.name == "BlackWidow V4 Low-Profile HyperSpeed" && file.maker == "Razer")
        #expect(file.kind == .keyboard)
        #expect(file.match == [DeviceMatch(vendorID: 0x1532, productIDs: [0x02CC, 0x02C9])])
        #expect(file.layouts == [.init(id: "us", name: "US", file: "layout.svg")])
        #expect(file.lights?.positions[KeyID("keyboard.f1")!] == .init(row: 0, column: 2))
    }

    @Test func lightsAreOptional() throws {
        let without = deviceExample.replacingOccurrences(of: ",\n  \"lights\": [\"keyboard.escape - keyboard.f1\"]", with: "")
        #expect(!without.contains("lights"))
        #expect(try DeviceFile.read(without).lights == nil)
    }

    @Test(arguments: [
        (#""format": 1"#, #""format": 2"#, "format"), (#""format": 1,"#, "", "format"),
        (#""razer-blackwidow-v4-lp-hyperspeed""#, #""Bad Id""#, "id"), (#""razer-blackwidow-v4-lp-hyperspeed""#, #""../up""#, "id"),
        (#""layout.svg""#, #""../x.svg""#, "layouts[0].file"), (#""layout.svg""#, #""layout.png""#, "layouts[0].file"), (#""layout.svg""#, #"".svg""#, "layouts[0].file"), (#""layout.svg""#, #""sub/x.svg""#, "layouts[0].file"),
        (#"[{ "id": "us", "name": "US", "file": "layout.svg" }]"#, "[]", "layouts"),
        (#"[{ "id": "us", "name": "US", "file": "layout.svg" }]"#, #"[{ "id": "us", "name": "US", "file": "a.svg" }, { "id": "us", "name": "UK", "file": "b.svg" }]"#, "layouts"),
        (#"[{ "vendorID": "0x1532", "productIDs": ["0x02CC", "0x02C9"] }]"#, "[]", "match"),
        (#""productIDs": ["0x02CC", "0x02C9"]"#, #""productIDs": []"#, "match[0].productIDs"), (#""vendorID": "0x1532", "#, "", "match[0].vendorID"),
        (#""keyboard","#, #""toaster","#, "kind"),
        (#"["keyboard.escape - keyboard.f1"]"#, #"["keyboard.escape - keyboard.f1", "-"]"#, "lights"), (#"["keyboard.escape - keyboard.f1"]"#, #"["keyboard.nope"]"#, "lights"),
        (#""maker": "Razer","#, "", "maker"),
        (#""file": "layout.svg""#, #""file": "layout.svg", "back": "../x.svg""#, "layouts[0].back"), (#""file": "layout.svg""#, #""file": "layout.svg", "back": "layout.svg""#, "layouts"),
        (#""file": "layout.svg""#, #""file": "layout.svg", "details": [{ "name": "Rating" }]"#, "layouts[0].details[0].value"),
        (#""lights""#, #""light""#, "light"), (#""file": "layout.svg""#, #""file": "layout.svg", "size": 1"#, "layouts[0].size"),
    ])
    func refuses(_ old: String, _ new: String, _ path: String) {
        #expect(deviceExample.contains(old))
        #expect(problem(deviceExample.replacingOccurrences(of: old, with: new))?.path == path)
    }

    @Test func readsTheBackAndTheLabel() throws {
        let file = try DeviceFile.read(deviceExample.replacingOccurrences(of: #""file": "layout.svg""#, with: #""file": "layout.svg", "back": "back.svg", "details": [{ "name": "Rating", "value": "5V" }]"#)
            .replacingOccurrences(of: #""maker": "Razer","#, with: #""maker": "Razer", "model": "RZ03-0527","#))
        #expect(file.model == "RZ03-0527" && file.layouts == [.init(id: "us", name: "US", file: "layout.svg", back: "back.svg", details: [.init(name: "Rating", value: "5V")])])
        #expect(try DeviceFile.read(deviceExample).model == nil)
    }

    /// Each layout is a file to read, so a short list can't be made to cost a lot.
    @Test func limitsTheLayouts() {
        func layouts(_ count: Int, file: (Int) -> String) -> String {
            let list = (0..<count).map { #"{ "id": "l\#($0)", "name": "L", "file": "\#(file($0))" }"# }.joined(separator: ", ")
            return deviceExample.replacingOccurrences(of: #"{ "id": "us", "name": "US", "file": "layout.svg" }"#, with: list)
        }
        #expect(problem(layouts(20) { "\($0).svg" }) == nil)
        #expect(problem(layouts(21) { "\($0).svg" })?.path == "layouts")
        #expect(problem(layouts(2) { _ in "same.svg" })?.path == "layouts")
        #expect(problem(layouts(2) { ["same.svg", "SAME.svg"][$0] })?.path == "layouts", "one file on most Macs")
    }

    @Test func saysWhereTheTextIsBroken() {
        #expect(problem("{\n  \"format\": 1,,\n}")?.path.hasPrefix("line 2") == true)
    }

    @Test func matchesAnyConnection() throws {
        let file = try DeviceFile.read(deviceExample)
        #expect(file.matches(vendorID: 0x1532, productIDs: [0x02C9]))
        #expect(!file.matches(vendorID: 0x046D, productIDs: [0x02C9]))
        #expect(!file.matches(vendorID: 0x1532, productIDs: []))
        #expect(!file.matches(vendorID: nil, productIDs: [0x02C9]))
    }
}

final class DeviceLibraryTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "device-library-\(UUID().uuidString)")
    private var shipped: URL { root.appending(path: "shipped") }
    private var own: URL { root.appending(path: "own") }
    private let drawing = #"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 20 20"><g data-key="keyboard.a"><rect data-part="cap" width="5" height="5"/></g></svg>"#

    deinit { try? FileManager.default.removeItem(at: root) }

    /// Writes a device with one layout for each drawing, and returns its folder.
    @discardableResult
    private func add(_ folder: String, to parent: URL, id: String = "kb", name: String = "Shipped", products: [String] = ["0x02CC", "0x02C9"], drawings: [String]? = nil) throws -> URL {
        let url = parent.appending(path: folder), drawings = drawings ?? [drawing]
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let layouts = drawings.indices.map { #"{ "id": "l\#($0)", "name": "Layout \#($0)", "file": "\#($0).svg" }"# }.joined(separator: ", ")
        let products = products.map { "\"\($0)\"" }.joined(separator: ", ")
        try #"{ "format": 1, "id": "\#(id)", "name": "\#(name)", "maker": "M", "kind": "keyboard", "match": [{ "vendorID": "0x1532", "productIDs": [\#(products)] }], "layouts": [\#(layouts)] }"#
            .write(to: url.appending(path: "device.json"), atomically: true, encoding: .utf8)
        for (index, drawing) in drawings.enumerated() { try drawing.write(to: url.appending(path: "\(index).svg"), atomically: true, encoding: .utf8) }
        return url
    }

    private func hardware(_ product: Int) -> HardwareID { HardwareID(vendorID: 0x1532, productID: product) }

    @Test func usersFolderWins() throws {
        try add("a", to: shipped); try add("b", to: own, name: "Mine")
        let library = DeviceLibrary(folders: [shipped, own])
        #expect(library.entries.map(\.file.name) == ["Mine"] && library.problems.isEmpty)
        #expect(library.entry(for: hardware(0x02CC))?.file.name == "Mine")
    }

    @Test func usersFolderWinsForTheSameHardwareToo() throws {
        try add("z", to: shipped, id: "z"); try add("a", to: own, id: "a", name: "Mine")
        let library = DeviceLibrary(folders: [shipped, own])
        #expect(library.entry(for: hardware(0x02CC))?.file.name == "Mine" && library.problems.isEmpty)
    }

    @Test func brokenUserFileFallsBack() throws {
        try add("a", to: shipped); try add("mine", to: own, name: "Mine", drawings: ["<svg>\n<script/></svg>"])
        let library = DeviceLibrary(folders: [shipped, own])
        #expect(library.entry(for: hardware(0x02CC))?.file.name == "Shipped")
        #expect(library.problems.count == 1 && library.problems[0].folder == "mine")
        #expect(library.problems[0].message.hasPrefix("0.svg: Line 1:"), "\(library.problems)")
    }

    @Test func oneBrokenFolderDoesNotStopTheOthers() throws {
        try add("good", to: own)
        try FileManager.default.createDirectory(at: own.appending(path: "empty"), withIntermediateDirectories: true)
        let bad = try add("bad", to: own, id: "bad")
        try "{".write(to: bad.appending(path: "device.json"), atomically: true, encoding: .utf8)
        try add("no-keys", to: own, id: "no-keys", drawings: [#"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1 1"/>"#])
        try "notes".write(to: own.appending(path: "README.md"), atomically: true, encoding: .utf8)
        let library = DeviceLibrary(folders: [own])
        #expect(library.entries.map(\.file.id) == ["kb"])
        #expect(library.problems.map(\.folder) == ["bad", "empty", "no-keys"])
        #expect(library.problems[1].message.contains("device.json"))
    }

    @Test func missingFoldersAreFine() {
        let library = DeviceLibrary(folders: [root.appending(path: "nowhere")])
        #expect(library.entries.isEmpty && library.problems.isEmpty)
    }

    @Test func unknownLayoutUsesTheFirst() throws {
        try add("a", to: shipped, drawings: [drawing, drawing.replacing("keyboard.a", with: "keyboard.b")])
        let entry = try #require(DeviceLibrary(folders: [shipped]).entry(for: hardware(0x02CC)))
        func key(_ layout: String?) -> KeyID? { entry.drawing(layout)?.controls[0].key }
        #expect(key("l1") == KeyID("keyboard.b"))
        #expect(key(nil) == KeyID("keyboard.a") && key("gone") == KeyID("keyboard.a"))
    }

    @Test func theBackHasNoKeysAndTheSameSize() throws {
        func problem(_ back: String) throws -> String? {
            let folder = try add("a", to: own), file = folder.appending(path: "device.json")
            try String(contentsOf: file, encoding: .utf8).replacingOccurrences(of: #""file": "0.svg""#, with: #""file": "0.svg", "back": "back.svg""#).write(to: file, atomically: true, encoding: .utf8)
            try back.write(to: folder.appending(path: "back.svg"), atomically: true, encoding: .utf8)
            return DeviceLibrary(folders: [own]).problems.first?.message
        }
        let start = try #require(drawing.firstRange(of: "<g")), empty = String(drawing[..<start.lowerBound]) + "</svg>"
        #expect(try problem(empty) == nil)
        #expect(DeviceLibrary(folders: [own]).entries.first?.back("gone") != nil)
        #expect(try problem(drawing)?.contains("controls") == true)
        #expect(try problem(#"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1 2"/>"#)?.contains("viewBox") == true)
    }

    @Test func findsByEitherProductID() throws {
        try add("a", to: shipped)
        let library = DeviceLibrary(folders: [shipped])
        #expect(library.entry(for: hardware(0x02CC))?.file.id == "kb" && library.entry(for: hardware(0x02C9))?.file.id == "kb")
        #expect(library.entry(for: hardware(0x0001)) == nil && library.entry(for: HardwareID(product: "Shipped")) == nil)
        #expect(library.entry(for: DeviceMatch(vendorID: 0x1532, productIDs: [0x02C9]))?.file.id == "kb")
        #expect(library.entry(for: DeviceMatch(product: "Shipped")) == nil)
    }

    @Test func twoDevicesCannotClaimTheSameHardwareOrName() throws {
        try add("a", to: shipped, id: "a"); try add("b", to: shipped, id: "b", products: ["0x02C9"]); try add("c", to: shipped, id: "a", products: ["0x0003"])
        let library = DeviceLibrary(folders: [shipped])
        #expect(library.entries.map(\.file.id) == ["a"])
        #expect(library.problems.map(\.folder) == ["b", "c"])
        #expect(library.problems.allSatisfy { $0.message.contains("“a”") })
    }

    @Test func linksCannotLeadOutside() throws {
        let files = FileManager.default
        let elsewhere = try add("elsewhere", to: root)
        try files.createDirectory(at: own, withIntermediateDirectories: true)
        try files.createSymbolicLink(at: own.appending(path: "linked"), withDestinationURL: elsewhere)
        let inside = try add("inside", to: own, id: "inside")
        try files.removeItem(at: inside.appending(path: "0.svg"))
        try files.createSymbolicLink(at: inside.appending(path: "0.svg"), withDestinationURL: elsewhere.appending(path: "0.svg"))
        let library = DeviceLibrary(folders: [own])
        #expect(library.entries.isEmpty && library.problems.map(\.folder) == ["inside", "linked"])
        // The whole folder may be a link, like the config file.
        try files.createSymbolicLink(at: root.appending(path: "dotfiles"), withDestinationURL: shipped)
        try add("a", to: shipped)
        #expect(DeviceLibrary(folders: [root.appending(path: "dotfiles")]).entries.count == 1)
    }

    @Test func hugeFilesAreNotRead() throws {
        let folder = try add("a", to: own)
        try Data(repeating: 0x20, count: 1_000_001).write(to: folder.appending(path: "device.json"))
        #expect(DeviceLibrary(folders: [own]).problems.first?.message.contains("1 MB") == true)
    }
}

/// The drawings that come with the app.
struct ShippedDevicesTests {
    private let library = DeviceLibrary(folders: [URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "Devices")])

    @Test func allLoad() {
        #expect(!library.entries.isEmpty)
        #expect(library.problems.isEmpty)
    }

    @Test func controlsStayInside() {
        for entry in library.entries {
            for (layout, drawing) in entry.drawings {
                for control in drawing.controls {
                    #expect(drawing.bounds.contains(control.bounds), "\(control.id) in \(entry.file.id), \(layout)")
                }
            }
        }
    }

    @Test func blackWidowIsComplete() throws {
        let entry = try #require(library.entry(for: HardwareID(vendorID: 0x1532, productID: 0x02CC)))
        let drawn = Set(try #require(entry.drawing(nil)).controls.map(\.id))
        let letters = "abcdefghijklmnopqrstuvwxyz0123456789".map { "keyboard.\($0)" }
        let expected = (RazerProtocol.keys + RazerProtocol.lightOnlyKeys).map { "razer.\($0.id)" } + letters + (1...12).map { "keyboard.f\($0)" }
        #expect(expected.filter { !drawn.contains($0) } == [])
    }

    /// The serial number belongs to one person's keyboard, so the drawing has a made-up one.
    @Test func blackWidowHasABackAndItsLabel() throws {
        let entry = try #require(library.entry(for: HardwareID(vendorID: 0x1532, productID: 0x02CC)))
        let layout = try #require(entry.layout(nil)), back = try #require(entry.back(nil))
        #expect(entry.file.model == "RZ03-0527" && layout.details.contains(.init(name: "Part number", value: "RZ03-05270800-R3M1")))
        #expect(!layout.details.contains { $0.name.localizedCaseInsensitiveContains("serial") })
        #expect(back.controls.isEmpty && back.body.count > 50 && back.bounds == entry.drawing(nil)?.bounds)
    }

    @Test func lightsAreDrawn() {
        for entry in library.entries {
            for (layout, drawing) in entry.drawings {
                let drawn = Set(drawing.controls.compactMap(\.key))
                #expect((entry.file.lights?.positions.keys.filter { !drawn.contains($0) } ?? []) == [], "\(entry.file.id), \(layout)")
            }
        }
    }

    /// Places the owner of one confirmed by eye.
    @Test func blackWidowLightsAreWhereTheyWereSeen() throws {
        let lights = try #require(library.entry(for: HardwareID(vendorID: 0x1532, productID: 0x02CC))?.file.lights)
        #expect(lights.rows.count == 7 && lights.columns == 22)
        for (key, row, column) in [("razer.m1", 0, 2), ("razer.next", 0, 17), ("keyboard.escape", 1, 1), ("keyboard.f8", 1, 9), ("keyboard.f9", 1, 11), ("keyboard.f12", 1, 14), ("keyboard.equals", 2, 12), ("keyboard.delete", 2, 14), ("razer.ai", 1, 20), ("keyboard.r", 3, 4), ("keyboard.capsLock", 4, 0),
                                   ("keyboard.a", 4, 2), ("keyboard.space", 6, 6), ("razer.copilot", 6, 12), ("keyboard.left", 6, 14), ("keyboard.keypad0", 6, 18), ("keyboard.keypadPeriod", 6, 20)] {
            #expect(lights.positions[KeyID(key)!] == .init(row: row, column: column), "\(key)")
        }
        for key in "abcdefghijklmnopqrstuvwxyz0123456789" { #expect(lights.positions[KeyID("keyboard.\(key)")!] != nil) }
        #expect(KeyLights(lights.text) == lights)
    }

    @Test func onlyTheRollerHasNoLight() throws {
        let entry = try #require(library.entry(for: HardwareID(vendorID: 0x1532, productID: 0x02CC)))
        let unlit = Set(try #require(entry.drawing(nil)).controls.map(\.id)).subtracting(try #require(entry.file.lights).positions.keys.map(\.description))
        #expect(unlit == ["razer.rollerUp", "razer.rollerPress", "razer.rollerDown"])
    }

    @Test func someKeysOnlyHaveAColor() throws {
        let fn = try #require(KeyID("razer.fn"))
        #expect(fn.isLightOnly && !fn.isMomentary && !KeyID("razer.m1")!.isLightOnly && KeyID("razer.rollerUp")!.isMomentary)
        let text = ##"{"version": 1, "devices": [{"id": "k", "name": "K", "match": {"vendorID": 1, "productIDs": [1]}, "lighting": {"keys": {"razer.fn": "#FF0000"}}}], "configurations": [{"id": "c", "name": "C", "mappings": [MAPPING]}], "activeConfiguration": "c"}"##
        #expect(try Config.read(text.replacingOccurrences(of: "MAPPING", with: "")).config.devices[0].lighting?.keys[fn] != nil)
        let mapping = #"{"device": "k", "key": "razer.fn", "name": "Fn", "action": {"type": "media", "command": "mute"}}"#
        #expect { try Config.read(text.replacingOccurrences(of: "MAPPING", with: mapping)) } throws: { ($0 as? ConfigError)?.message.contains("can't be customized") == true }
    }

    @Test func rollerNeedsTheCable() throws {
        let model = try #require(RazerProtocol.model(vendorID: 0x1532, productID: 0x02C9))
        for key in ["razer.rollerUp", "razer.rollerDown"] {
            #expect(model.unavailable(KeyID(key)!, productID: 0x02C9) == "Turning the roller needs the cable")
            #expect(model.unavailable(KeyID(key)!, productID: 0x02CC) == nil)
        }
        for product in model.productIDs { #expect(model.unavailable(KeyID("razer.m1")!, productID: product) == nil && model.unavailable(KeyID("razer.rollerPress")!, productID: product) == nil) }
    }

    @Test func refusesTooManyLights() throws {
        let start = #"{"format": 1, "id": "x", "name": "X", "maker": "X", "kind": "keyboard", "match": [{"vendorID": 1, "productIDs": [1]}], "layouts": [{"id": "us", "name": "US", "file": "a.svg"}], "lights": ["#
        func read(_ rows: [String]) throws -> DeviceFile { try DeviceFile.read(start + rows.map { "\"\($0)\"" }.joined(separator: ",") + "]}") }
        let widest = Array(repeating: "-", count: 32).joined(separator: " ")
        #expect(try read(Array(repeating: widest, count: 16)).lights?.columns == 32)
        for rows in [Array(repeating: "-", count: 17), [widest + " -"]] {
            #expect { try read(rows) } throws: { ($0 as? ConfigError)?.path == "lights" }
        }
    }

    /// The folder for the user's own devices usually doesn't exist when the app starts.
    @MainActor @Test func noticesAFolderMadeLater() async throws {
        let parent = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString), folder = parent.appending(path: "devices")
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: parent) }
        var changes = 0
        let watcher = DeviceLibrary.watch([folder]) { changes += 1 }
        try await Task.sleep(for: .milliseconds(300))
        #expect(changes == 0)
        try FileManager.default.createDirectory(at: folder.appending(path: "mine"), withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: folder.appending(path: "mine/device.json"))
        for _ in 0..<50 where changes == 0 { try await Task.sleep(for: .milliseconds(100)) }
        #expect(changes > 0)
        withExtendedLifetime(watcher) {}
    }
}

struct ScreenStateTests {
    private let a = KeyID("keyboard.a")!, w = KeyID("keyboard.w")!
    private let red = Lighting.RGB(red: 255, green: 0, blue: 0), blue = Lighting.RGB(red: 0, green: 0, blue: 255)

    @Test func heldKeysStayWithTheirDevice() {
        var held = HeldControls()
        held.down(a, on: "one"); held.down(w, on: "one"); held.down(a, on: "two")
        held.up(a, on: "one")
        #expect(held.keys(on: "one") == [w] && held.keys(on: "two") == [a] && held.keys(on: "three") == [])
        held.forget(device: "one")
        #expect(held.keys(on: "one") == [] && held.keys(on: "two") == [a])
        held.forget { $0 == "two" }
        #expect(held == HeldControls())
        held.down(a, on: "one"); held.forgetAll()
        #expect(held == HeldControls())
    }

    @Test func screenColorFollowsBrightness() {
        func color(_ brightness: Int, on: Bool = true) -> String? { Lighting(on: on, color: red, brightness: brightness).screenColor(of: a, now: nil)?.text }
        #expect(color(100) == "#FF0000" && color(50) == "#D20000")
        #expect(color(0) == "#A60000", "Dim, but brighter than an unlit key")
        #expect(color(100, on: false) == nil)
    }

    @Test func screenColorShowsWhatIsReallyLit() {
        let effect = CurrentLighting(level: 255), steady = CurrentLighting(level: 255, color: blue), keys = CurrentLighting(level: 255, showsKeyColors: true)
        #expect(Lighting().screenColor(of: a, now: effect) == nil && Lighting(color: red).screenColor(of: a, now: effect) == nil)
        #expect(Lighting().screenColor(of: a, now: steady) == blue && Lighting(color: red).screenColor(of: nil, now: keys) == red)
        #expect(Lighting(color: blue, keys: [w: red]).screenColor(of: w, now: keys) == red)
    }

    @Test func paintingKeepsOtherKeys() {
        let painted = Lighting().painting([w], red, base: blue)
        #expect(painted.color == blue && painted.keys == [w: red])
        #expect(painted.painting([a], blue, base: red).keys == [w: red, a: blue], "The color for all keys can be a key's own too")
        #expect(painted.painting([w], nil, base: red) == Lighting(color: blue))
        #expect(Lighting().painting([w], nil, base: blue) == Lighting(), "Erasing nothing changes nothing")
    }
}

struct PaintTests {
    private let drawing = try! DeviceDrawing(svg: Data((#"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 60">"#
        + [("a", 0, 0), ("b", 20, 0), ("c", 40, 0), ("d", 5, 20), ("e", 40, 40)].map {
            #"<g data-key="keyboard.\#($0.0)"><rect data-part="cap" x="\#($0.1)" y="\#($0.2)" width="18" height="18"/></g>"#
        }.joined() + "</svg>").utf8))
    private func keys(_ names: String) -> Set<KeyID> { Set(names.map { KeyID("keyboard.\($0)")! }) }

    @Test func fastDragsSkipNothing() {
        var stroke = PaintStroke()
        stroke.move(to: CGPoint(x: 9, y: 9), in: drawing, lightable: keys("abcde"))
        #expect(stroke.keys == keys("a"))
        stroke.move(to: CGPoint(x: 49, y: 9), in: drawing, lightable: keys("abcde"))
        #expect(stroke.keys == keys("abc"))
    }

    @Test func leavingTheDrawingKeepsTheStroke() {
        var stroke = PaintStroke()
        stroke.move(to: CGPoint(x: 9, y: 9), in: drawing, lightable: keys("abcde"))
        stroke.move(to: CGPoint(x: -500, y: 9), in: drawing, lightable: keys("abcde"))
        stroke.move(to: CGPoint(x: CGFloat.infinity, y: 9), in: drawing, lightable: keys("abcde"))
        #expect(stroke.keys == keys("a"))
    }

    @Test func skipsKeysWithoutALight() {
        var stroke = PaintStroke()
        stroke.move(to: CGPoint(x: 9, y: 9), in: drawing, lightable: keys("ac"))
        stroke.move(to: CGPoint(x: 49, y: 9), in: drawing, lightable: keys("ac"))
        #expect(stroke.keys == keys("ac"))
    }

    @Test func arrowKeysFindTheNearestKey() {
        func next(_ direction: DeviceDrawing.Direction, _ key: String) -> String? { drawing.control(direction, of: "keyboard.\(key)")?.name.lowercased() }
        #expect(next(.right, "a") == "b" && next(.right, "b") == "c" && next(.left, "c") == "b" && next(.left, "a") == nil)
        #expect(next(.down, "a") == "d" && next(.up, "d") == "a" && next(.down, "c") == "e" && next(.up, "a") == nil)
        #expect(drawing.control(.up, of: "unknown") == nil)
    }

    @Test func arrowKeysReachEveryKeyOfTheBlackWidow() throws {
        let folder = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "Devices")
        let drawing = try #require(DeviceLibrary(folders: [folder]).entry(for: HardwareID(vendorID: 0x1532, productID: 0x02CC))?.drawing(nil))
        var reached: Set<String> = ["keyboard.a"], open = ["keyboard.a"]
        while let id = open.popLast() {
            for direction in [DeviceDrawing.Direction.left, .right, .up, .down] {
                if let next = drawing.control(direction, of: id)?.id, reached.insert(next).inserted { open.append(next) }
            }
        }
        #expect(drawing.controls.map(\.id).filter { !reached.contains($0) } == [])
        #expect(drawing.control(.right, of: "keyboard.a")?.id == "keyboard.s" && drawing.control(.down, of: "keyboard.space") == nil)
    }

    @Test func readsHowAControlLightsUp() throws {
        func read(_ attributes: String) throws -> DeviceDrawing {
            try DeviceDrawing(svg: Data(#"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 9 9"><g \#(attributes)><rect data-part="cap" width="5" height="5"/></g></svg>"#.utf8))
        }
        #expect(try read(#"data-key="razer.m1" data-light="symbols""#).controls[0].lightsOnlySymbols)
        #expect(try !read(#"data-key="razer.m1""#).controls[0].lightsOnlySymbols)
        #expect(throws: DrawingError.self) { try read(#"data-key="razer.m1" data-light="all""#) }
    }
}

struct SerialNumberTests {
    private var back: DeviceDrawing {
        get throws {
            let library = DeviceLibrary(folders: [URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "Devices")])
            return try #require(library.entries.compactMap { $0.back(nil) }.first { $0.serialBounds != nil })
        }
    }

    private func shape(_ mark: SerialNumber.Mark, in drawing: DeviceDrawing) throws -> CGPath { try #require(drawing.body.first { $0.serial == mark }).path }

    /// What a phone would read from the code.
    private func scan(_ path: CGPath) throws -> String? {
        let box = path.boundingBoxOfPath, scale = 400 / box.width
        let context = try #require(CGContext(data: nil, width: 500, height: 500, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 500, height: 500))
        context.translateBy(x: 50, y: 450)
        context.scaleBy(x: scale, y: -scale)
        context.translateBy(x: -box.minX, y: -box.minY)
        context.addPath(path)
        context.setFillColor(gray: 0, alpha: 1)
        context.fillPath()
        let detector = try #require(CIDetector(ofType: CIDetectorTypeQRCode, context: nil))
        return try detector.features(in: CIImage(cgImage: #require(context.makeImage()))).compactMap { ($0 as? CIQRCodeFeature)?.messageString }.first
    }

    @Test func takesThePlaceOfTheMadeUpOne() throws {
        let back = try back, changed = back.showing(serial: "ab1234c56789012")
        for mark in [SerialNumber.Mark.text, .code] {
            let old = try shape(mark, in: back).boundingBoxOfPath, new = try shape(mark, in: changed).boundingBoxOfPath
            #expect(abs(old.minX - new.minX) < 0.1 && abs(old.maxX - new.maxX) < 0.1 && abs(old.minY - new.minY) < 0.1 && abs(old.maxY - new.maxY) < 0.1, "\(mark): \(old) \(new)")
        }
        #expect(try scan(shape(.code, in: changed)) == "AB1234C56789012")
        #expect(try scan(shape(.code, in: back)) == "XX0000X00000000")
        #expect(changed.body.filter { $0.serial == nil } == back.body.filter { $0.serial == nil })
    }

    @Test(arguments: ["1", "ABC-123", "MWMWMWMWMWMWMWMWMWMWMWMW"]) func staysOnTheLabel(_ text: String) throws {
        let back = try back, changed = back.showing(serial: text), place = try #require(back.serialBounds), new = try #require(changed.serialBounds)
        #expect(place.insetBy(dx: -0.1, dy: -0.1).contains(new))
        #expect(try scan(shape(.code, in: changed)) == text)
    }

    @Test func keepsOnlyWhatLabelsHave() throws {
        #expect(SerialNumber.cleaned(" ab-12 é😀\n") == "AB-12")
        #expect(SerialNumber.cleaned(String(repeating: "7", count: 99)).count == SerialNumber.longest)
        let back = try back
        #expect(back.showing(serial: "é ") == back)
    }

    @Test func markBelongsOnALabel() throws {
        func problem(_ content: String) -> String? {
            do { _ = try DeviceDrawing(svg: Data("<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 9 9\">\(content)</svg>".utf8)); return nil } catch { return (error as? DrawingError)?.message }
        }
        #expect(problem(#"<path data-serial="text" d="M0 0H5V5Z"/>"#) == nil)
        #expect(problem(#"<path data-serial="number" d="M0 0H5V5Z"/>"#)?.contains("data-serial") == true)
        #expect(problem(#"<path data-serial="code" d="M0 0H5V5Z"/><path data-serial="code" d="M0 0H5V5Z"/>"#)?.contains("twice") == true)
        #expect(problem(#"<g data-key="keyboard.a"><path data-part="cap" data-serial="text" d="M0 0H5V5Z"/></g>"#)?.contains("data-serial") == true)
    }
}

struct ListeningTests {
    private let drawing = try! DeviceDrawing(svg: Data("""
    <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 30 10"><g data-key="keyboard.a"><rect data-part="cap" width="9" height="9"/></g>
    <g data-key="keyboard.b"><rect data-part="cap" x="10" width="9" height="9"/></g>
    <g data-key="razer.m1" data-also="keyboard.f20"><rect data-part="cap" x="20" width="9" height="9"/></g></svg>
    """.utf8))
    private func key(_ text: String) -> KeyID { KeyID(text)! }

    @Test func pressPicksOneKey() {
        #expect(drawing.picked(["keyboard.a"], pressing: key("keyboard.b"), held: [key("keyboard.b")]) == ["keyboard.b"])
        #expect(drawing.picked([], pressing: key("keyboard.f20"), held: []) == ["razer.m1"], "Another name for the same control")
        #expect(drawing.picked(["keyboard.a"], pressing: key("keyboard.z"), held: [key("keyboard.z")]) == ["keyboard.a"], "Not on the drawing")
    }

    @Test func heldKeysPickSeveral() {
        let both: Set<KeyID> = [key("keyboard.a"), key("keyboard.b")]
        #expect(drawing.picked(["keyboard.a"], pressing: key("keyboard.b"), held: both) == ["keyboard.a", "keyboard.b"])
        #expect(drawing.picked(["razer.m1"], pressing: key("keyboard.a"), held: [key("keyboard.a"), key("keyboard.z")]) == ["keyboard.a"], "A held key that isn't drawn doesn't count")
    }

    @Test func keysHeldBeforeListeningAreReleased() {
        var keys = SilencedKeys(downBefore: [1, 56])
        let swallowed = [keys.swallows(1, .down), keys.swallows(1, .up), keys.swallows(1, .up), keys.swallows(56, .modifier), keys.swallows(56, .modifier), keys.swallows(9, .up)]
        #expect(swallowed == [true, false, true, false, true, true])
    }
}

struct StrangersFilesTests {
    private func problem(_ content: String, viewBox: String = "0 0 100 40") -> String? {
        do { _ = try DeviceDrawing(svg: Data(#"<svg xmlns="http://www.w3.org/2000/svg" viewBox="\#(viewBox)">\#(content)</svg>"#.utf8)); return nil } catch { return (error as? DrawingError)?.message }
    }

    @Test func limitsHowDetailedADrawingIs() {
        let path = #"<path d="M0 0\#(String(repeating: "h1", count: 30_000))"/>"#
        #expect(problem(path + path) == nil)
        #expect(problem(path + path + path)?.contains("too detailed") == true)
    }

    @Test(arguments: ["0 0 1e6 1e-320", "0 0 1e-320 1e6", "0 0 100 1", "0 0 1 100", "0 0 20000 20000"]) func refusesExtremeSizes(viewBox: String) {
        #expect(problem("", viewBox: viewBox)?.contains("viewBox") == true)
    }

    @Test func shortensAndRevealsWhatAFileSays() throws {
        let parent = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString), folder = parent.appending(path: "device")
        defer { try? FileManager.default.removeItem(at: parent) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(#"{ "format": 1, "id": "a", "name": "A", "maker": "B", "kind": "\u202e\#(String(repeating: "x", count: 5_000))" }"#.utf8).write(to: folder.appending(path: "device.json"))
        let message = try #require(DeviceLibrary(folders: [parent]).problems.first?.message)
        #expect(message.count < 400 && !message.contains("\u{202E}"))
        let hidden = DeviceLibrary.Problem(folder: "a", message: "a" + String(repeating: "\u{E0100}", count: 5_000)).message
        #expect(hidden.unicodeScalars.count < 4_000 && !hidden.unicodeScalars.contains("\u{E0100}"))
        #expect(ReviewItem.revealed("❤️") == "❤️")
    }

    /// Eight times the names take about eight times as long, on any Mac. Comparing each name with all others took 48 times as long.
    @Test func timeGrowsEvenlyWithNames() throws {
        func time(_ count: Int) throws -> Double {
            let text = "{" + (0..<count).map { "\"n\($0)\":0" }.joined(separator: ",") + "}"
            // Of this thread only, so other tests don't count.
            let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            _ = try JSONValue.parse(text)
            return Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start)
        }
        let few = try time(4_000), many = try time(32_000)
        #expect(many / few < 24)
    }
}

struct InfoLayoutTests {
    private func fit(_ width: CGFloat, _ height: CGFloat, _ shape: CGFloat) -> InfoLayout { InfoLayout(room: CGSize(width: width, height: height), shape: shape, leastDetails: 160) }

    @Test func putsTheDetailsWhereTheDrawingIsBigger() {
        // A keyboard, in an ordinary window and in a wide but short one.
        #expect(!fit(780, 580, 2.75).isBeside)
        #expect(fit(1250, 480, 2.75).isBeside)
        // Something as tall as a mouse is limited by the height, unless the window is tall.
        #expect(fit(780, 580, 0.6).isBeside)
        #expect(!fit(650, 1100, 0.6).isBeside)
    }

    @Test func alwaysFitsAndKeepsTheShape() {
        for shape in [0.2, 0.6, 1, 1.6, 2.75, 10] as [CGFloat] {
            for width in stride(from: 640, through: 2600, by: 70) as StrideThrough<CGFloat> {
                for height in stride(from: 420, through: 1500, by: 60) as StrideThrough<CGFloat> {
                    let fit = fit(width, height, shape), drawing = fit.drawing
                    #expect(abs(drawing.width / drawing.height - shape) < 0.001)
                    if fit.isBeside {
                        #expect(drawing.width + InfoLayout.gap + fit.detailsWidth <= width + 0.001 && drawing.height <= height + 0.001 && fit.detailsWidth >= 319.999)
                    } else {
                        #expect(drawing.width <= width + 0.001 && drawing.height + InfoLayout.gap + 160 <= height + 0.001)
                    }
                }
            }
        }
    }
}
