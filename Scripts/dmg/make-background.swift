// Draws the picture behind the icons in the disk image window, at 1x and 2x.
// Usage: swift Scripts/dmg/make-background.swift <folder>
import AppKit

let folder = URL(filePath: CommandLine.arguments[1])
// Keep in step with settings.py.
let size = CGSize(width: 680, height: 540)
let appCenter = CGPoint(x: 178, y: 212), folderCenter = CGPoint(x: 502, y: 212)

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha)
}
func rounded(_ rect: CGRect, _ radius: CGFloat) -> NSBezierPath { NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius) }

func text(_ string: String, y: CGFloat, size points: CGFloat, weight: NSFont.Weight, _ tint: NSColor) {
    let base = NSFont.systemFont(ofSize: points, weight: weight)
    let font = NSFont(descriptor: base.fontDescriptor.withDesign(.rounded) ?? base.fontDescriptor, size: points) ?? base
    let line = NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: tint])
    line.draw(at: CGPoint(x: (size.width - line.size().width) / 2, y: y))
}

func shadow(_ tint: NSColor, blur: CGFloat, down: CGFloat, _ draw: () -> Void) {
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = tint; shadow.shadowBlurRadius = blur; shadow.shadowOffset = CGSize(width: 0, height: -down)
    shadow.set(); draw()
    NSGraphicsContext.restoreGraphicsState()
}

/// A big keycap for an icon to sit on. Finder writes the icon's name in black or white, depending on whether the Mac
/// is in light or dark mode, so the strip under the icon is a middle tone on which both can be read.
func keycap(at center: CGPoint, top: UInt32, bottom: UInt32, skirt: UInt32, glow: UInt32) {
    NSGradient(colors: [color(glow, 0.55), color(glow, 0)])!.draw(fromCenter: CGPoint(x: center.x, y: center.y + 14), radius: 0, toCenter: CGPoint(x: center.x, y: center.y + 14), radius: 200, options: [])
    let face = CGRect(x: center.x - 96, y: center.y - 88, width: 192, height: 196)
    shadow(color(0x05020F, 0.6), blur: 22, down: 10) {
        color(skirt).setFill(); rounded(face.insetBy(dx: -7, dy: -5).offsetBy(dx: 0, dy: 9), 40).fill()
    }
    NSGradient(starting: color(top), ending: color(bottom))!.draw(in: rounded(face, 34), angle: 90)
    color(0xFFFFFF, 0.28).setStroke()
    let rim = rounded(face.insetBy(dx: 1, dy: 1), 33); rim.lineWidth = 1.5; rim.stroke()
}

func draw() {
    NSGradient(colors: [color(0x3A2A94), color(0x1D1548), color(0x120C30)])!.draw(in: CGRect(origin: .zero, size: size), angle: 60)
    // A keyboard in the dark, so the two lit keys stand out.
    for row in 0..<7 { for column in -1..<9 {
        let key = CGRect(x: CGFloat(column) * 86 + CGFloat(row % 2) * 34 - 6, y: CGFloat(row) * 86 - 26, width: 74, height: 74)
        NSGradient(starting: color(0xFFFFFF, 0.055), ending: color(0xFFFFFF, 0.015))!.draw(in: rounded(key, 16), angle: 90)
    } }
    text("Drag the key onto the folder", y: 30, size: 25, weight: .bold, color(0xFFFFFF))
    text("That's the whole installation.", y: 63, size: 13.5, weight: .medium, color(0xFFFFFF, 0.72))

    keycap(at: appCenter, top: 0xF6A94E, bottom: 0xC4573F, skirt: 0x8A2B35, glow: 0xFF6A4D)
    keycap(at: folderCenter, top: 0x9B86F0, bottom: 0x7661CC, skirt: 0x3F2D92, glow: 0x7A5CFF)

    // The arrow is three chevrons that get brighter towards the folder.
    for step in 0..<3 {
        let x = 322 + CGFloat(step) * 18, chevron = NSBezierPath()
        chevron.move(to: CGPoint(x: x - 6, y: 204)); chevron.line(to: CGPoint(x: x + 6, y: 218)); chevron.line(to: CGPoint(x: x - 6, y: 232))
        chevron.lineWidth = 6; chevron.lineCapStyle = .round; chevron.lineJoinStyle = .round
        color(0xFFD58A, 0.35 + CGFloat(step) * 0.32).setStroke(); chevron.stroke()
    }
    text("First time you open it, macOS will say it can't check the app.", y: 357, size: 12.5, weight: .semibold, color(0xFFFFFF, 0.88))
    text("Go to System Settings › Privacy & Security, scroll down and choose Open Anyway.", y: 376, size: 12.5, weight: .regular, color(0xFFFFFF, 0.72))
}

try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
for scale in [1, 2] {
    let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale, pixelsHigh: Int(size.height) * scale, bitsPerSample: 8, samplesPerPixel: 4,
                                 hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!.retagging(with: .sRGB)!
    image.size = size
    let context = NSGraphicsContext(bitmapImageRep: image)!.cgContext
    context.translateBy(x: 0, y: size.height); context.scaleBy(x: 1, y: -1)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
    draw()
    try image.representation(using: .png, properties: [:])!.write(to: folder.appending(path: scale == 1 ? "background.png" : "background@2x.png"))
}
