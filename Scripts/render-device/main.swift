// Draws a device folder's SVG files with the app's own reader, alone or under a photo at the same scale.
import AppKit
import CoreImage

func stop(_ message: String) -> Never { FileHandle.standardError.write(Data((message + "\n").utf8)); exit(1) }

var arguments = Array(CommandLine.arguments.dropFirst())
@MainActor func option(_ name: String) -> String? {
    guard let index = arguments.firstIndex(of: name) else { return nil }
    guard index + 1 < arguments.count else { stop("\(name) needs a value") }
    defer { arguments.removeSubrange(index...index + 1) }
    return arguments[index + 1]
}
let output = URL(filePath: option("--output") ?? "build/devices"), photo = option("--photo"), corners = option("--corners"), side = option("--side") ?? "front"
let width = option("--width").flatMap(Int.init) ?? 2400
guard arguments.count == 1, ["front", "back"].contains(side), (200...20_000).contains(width) else {
    stop("Usage: Scripts/render-device.sh FOLDER [--photo FILE [--corners \"X,Y X,Y X,Y X,Y\"] [--side front|back]] [--width PIXELS]\nCorners are pixels in the photo: top left, top right, bottom right, bottom left.")
}
let folder = URL(filePath: arguments[0]).standardizedFileURL

func color(_ rgb: Lighting.RGB) -> CGColor { CGColor(srgbRed: CGFloat(rgb.red) / 255, green: CGFloat(rgb.green) / 255, blue: CGFloat(rgb.blue) / 255, alpha: 1) }

func canvas(_ width: Int, _ height: Int) -> CGContext {
    guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { stop("The picture would be too large") }
    return context
}

@MainActor func save(_ context: CGContext, _ name: String) {
    let url = output.appending(path: name)
    guard let image = context.makeImage(), let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]), (try? data.write(to: url)) != nil else { stop("Couldn't write \(url.path)") }
    print(url.path)
}

func draw(_ drawing: DeviceDrawing, in context: CGContext, width: Int, height: Int) {
    let scale = CGFloat(width) / drawing.bounds.width
    context.saveGState(); defer { context.restoreGState() }
    context.translateBy(x: 0, y: CGFloat(height)); context.scaleBy(x: scale, y: -scale); context.translateBy(x: -drawing.bounds.minX, y: -drawing.bounds.minY)
    for shape in drawing.body + drawing.controls.flatMap(\.shapes) {
        context.saveGState(); defer { context.restoreGState() }
        context.setAlpha(shape.opacity)
        if let text = shape.text {
            guard let fill = shape.fill else { continue }
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text.string, attributes: [.font: NSFont.systemFont(ofSize: 100, weight: .medium), .foregroundColor: NSColor(cgColor: color(fill)) ?? .white]))
            context.concatenate(text.transform); context.scaleBy(x: text.size / 100, y: -text.size / 100)
            context.textPosition = CGPoint(x: -CTLineGetTypographicBounds(line, nil, nil, nil) * text.anchor, y: 0)
            CTLineDraw(line, context)
            continue
        }
        if let fill = shape.fill { context.addPath(shape.path); context.setFillColor(color(fill)); context.fillPath() }
        if let stroke = shape.stroke {
            context.addPath(shape.path); context.setStrokeColor(color(stroke)); context.setLineWidth(shape.lineWidth)
            context.setLineCap(.butt); context.setLineJoin(.miter); context.setMiterLimit(4); context.strokePath()
        }
    }
}

/// The photo as if taken from straight above, if its corners are given.
@MainActor func readPhoto(_ path: String) -> CGImage {
    guard var image = CIImage(contentsOf: URL(filePath: path), options: [.applyOrientationProperty: true]) else { stop("Couldn't read \(path)") }
    if let corners {
        let numbers = corners.split(whereSeparator: { $0 == " " || $0 == "," }).compactMap { Double($0) }
        guard numbers.count == 8 else { stop("--corners needs four points, such as \"10,20 1990,22 1985,740 12,745\"") }
        let points = stride(from: 0, to: 8, by: 2).map { CIVector(x: numbers[$0], y: image.extent.height - numbers[$0 + 1]) }
        image = image.applyingFilter("CIPerspectiveCorrection", parameters: ["inputTopLeft": points[0], "inputTopRight": points[1], "inputBottomRight": points[2], "inputBottomLeft": points[3]])
    }
    guard let result = CIContext().createCGImage(image, from: image.extent) else { stop("Couldn't straighten the photo with these corners") }
    return result
}

// A short path from the script would otherwise count as a link.
let library = DeviceLibrary(folders: [folder.deletingLastPathComponent()])
if let problem = library.problems.first(where: { $0.folder == folder.lastPathComponent }) { stop("\(problem.folder): \(problem.message)") }
guard let data = try? Data(contentsOf: folder.appending(path: "device.json")), let file = try? DeviceFile.read(String(decoding: data, as: UTF8.self)),
      let entry = library.entries.first(where: { $0.file.id == file.id }) else { stop("There is no device in \(folder.path)") }
do { try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true) } catch { stop("Couldn't make \(output.path)") }

for layout in entry.file.layouts {
    for (name, drawing) in [("front", entry.drawings[layout.id]), ("back", entry.backs[layout.id])] {
        guard let drawing else { continue }
        let height = Int((CGFloat(width) * drawing.bounds.height / drawing.bounds.width).rounded())
        if let photo {
            guard name == side else { continue }
            let picture = canvas(width, height * 2 + 20)
            picture.interpolationQuality = .high
            picture.draw(readPhoto(photo), in: CGRect(x: 0, y: height + 20, width: width, height: height))
            draw(drawing, in: picture, width: width, height: height)
            save(picture, "\(entry.file.id)-\(layout.id)-\(name)-compared.png")
        } else {
            let picture = canvas(width, height)
            draw(drawing, in: picture, width: width, height: height)
            save(picture, "\(entry.file.id)-\(layout.id)-\(name).png")
        }
        let outside = drawing.controls.filter { !drawing.bounds.contains($0.bounds) }.map(\.name)
        guard outside.isEmpty else { stop("These controls reach outside the drawing: \(outside.joined(separator: ", "))") }
        if name == "front" { print("\(drawing.controls.count) controls. Without a light: \(drawing.controls.filter { $0.key.map { entry.file.lights?.positions[$0] == nil } ?? true }.count)") }
    }
}
