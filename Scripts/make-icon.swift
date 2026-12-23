// Draws the app icon: one glowing key whose legend is an asterisk, the sign for "anything".
// Usage: swift Scripts/make-icon.swift Resources/Assets.xcassets/AppIcon.appiconset
import AppKit

let folder = URL(filePath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha)
}
func rounded(_ rect: CGRect, _ radius: CGFloat) -> CGPath { NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).cgPath }

func draw(_ c: CGContext) {  // On a 1024-point canvas.
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    func fill(_ path: CGPath, _ colors: [CGColor], from: CGPoint, to: CGPoint) {
        c.saveGState(); c.addPath(path); c.clip()
        c.drawLinearGradient(CGGradient(colorsSpace: space, colors: colors as CFArray, locations: nil)!, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        c.restoreGState()
    }
    func glow(_ center: CGPoint, _ radius: CGFloat, _ tint: CGColor) {
        c.drawRadialGradient(CGGradient(colorsSpace: space, colors: [tint, tint.copy(alpha: 0)!] as CFArray, locations: nil)!, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
    }
    let plate = rounded(CGRect(x: 100, y: 100, width: 824, height: 824), 186)
    c.saveGState(); c.setShadow(offset: CGSize(width: 0, height: -12), blur: 26, color: color(0, 0.35)); c.addPath(plate); c.setFillColor(color(0x1B1440)); c.fillPath(); c.restoreGState()
    fill(plate, [color(0x4A35B8), color(0x1D1548), color(0x120C30)], from: CGPoint(x: 300, y: 924), to: CGPoint(x: 700, y: 100))

    c.saveGState(); c.addPath(plate); c.clip()
    // Neighbouring keys, unlit, to make the one in the middle special.
    for row in -1...1 { for column in -1...1 where (row, column) != (0, 0) {
        let key = CGRect(x: 512 + CGFloat(column) * 492 - 225, y: 520 + CGFloat(row) * 500 - 225, width: 450, height: 450)
        fill(rounded(key, 104), [color(0xFFFFFF, 0.10), color(0xFFFFFF, 0.03)], from: CGPoint(x: key.midX, y: key.maxY), to: CGPoint(x: key.midX, y: key.minY))
    } }
    glow(CGPoint(x: 512, y: 470), 480, color(0xFF6A4D, 0.75))
    c.restoreGState()

    // The key: a darker skirt, then a top face set slightly higher.
    c.saveGState(); c.setShadow(offset: CGSize(width: 0, height: -26), blur: 50, color: color(0x0A0520, 0.7))
    c.addPath(rounded(CGRect(x: 267, y: 250, width: 490, height: 510), 124)); c.setFillColor(color(0xA82C2C)); c.fillPath(); c.restoreGState()
    fill(rounded(CGRect(x: 267, y: 250, width: 490, height: 510), 124), [color(0xE0503A), color(0x9C2440)], from: CGPoint(x: 512, y: 760), to: CGPoint(x: 512, y: 250))
    let face = CGRect(x: 291, y: 318, width: 442, height: 428)
    fill(rounded(face, 100), [color(0xFFC861), color(0xFF7A4F), color(0xFF5A5F)], from: CGPoint(x: 330, y: 746), to: CGPoint(x: 690, y: 318))
    c.saveGState(); c.addPath(rounded(face.insetBy(dx: 4, dy: 4), 96)); c.setStrokeColor(color(0xFFFFFF, 0.45)); c.setLineWidth(6); c.strokePath(); c.restoreGState()

    // The asterisk, with one arm breaking off as a spark: the key turning into something else.
    c.setLineCap(.round); c.setLineWidth(50); c.setStrokeColor(color(0xFFFFFF))
    c.setShadow(offset: CGSize(width: 0, height: -6), blur: 14, color: color(0x8A1F2E, 0.45))
    let center = CGPoint(x: 512, y: 530)
    for arm in 0..<6 {
        let angle = CGFloat(arm) * .pi / 3 + .pi / 2, length: CGFloat = 118
        c.move(to: center); c.addLine(to: CGPoint(x: center.x + cos(angle) * length, y: center.y + sin(angle) * length))
    }
    c.strokePath()
    c.setShadow(offset: .zero, blur: 0, color: nil)
    c.saveGState(); c.setBlendMode(.plusLighter); glow(CGPoint(x: 770, y: 772), 130, color(0xFFD58A, 0.8)); c.restoreGState()
    let spark = CGMutablePath(), s = CGPoint(x: 770, y: 772)
    for point in 0..<8 {
        let angle = CGFloat(point) * .pi / 4, reach: CGFloat = point % 2 == 0 ? 78 : 19
        let p = CGPoint(x: s.x + cos(angle) * reach, y: s.y + sin(angle) * reach)
        if point == 0 { spark.move(to: p) } else { spark.addLine(to: p) }
    }
    spark.closeSubpath()
    c.addPath(spark); c.setFillColor(color(0xFFF6E0)); c.fillPath()
}

var images: [String] = []
for points in [16, 32, 128, 256, 512] { for scale in [1, 2] {
    let pixels = points * scale, name = "icon-\(points)@\(scale)x.png"
    let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.interpolationQuality = .high
    context.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
    draw(context)
    try NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!.write(to: folder.appending(path: name))
    images.append(#"{"idiom":"mac","size":"\#(points)x\#(points)","scale":"\#(scale)x","filename":"\#(name)"}"#)
} }
let info = #""info":{"author":"xcode","version":1}"#
try "{\"images\":[\(images.joined(separator: ","))],\(info)}".write(to: folder.appending(path: "Contents.json"), atomically: true, encoding: .utf8)
try "{\(info)}".write(to: folder.deletingLastPathComponent().appending(path: "Contents.json"), atomically: true, encoding: .utf8)
