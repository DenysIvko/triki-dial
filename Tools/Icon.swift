import AppKit

let folder = URL(fileURLWithPath: ".build/Triki.iconset")
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
let lilac = NSColor(srgbRed: 0.49, green: 0.84, blue: 1.0, alpha: 1)
let pink = NSColor(srgbRed: 1.0, green: 0.45, blue: 0.29, alpha: 1)
let dark = NSColor(srgbRed: 0.052, green: 0.042, blue: 0.08, alpha: 1)

func draw(_ pixels: Int) -> Data {
    let image = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0,
        bitsPerPixel: 0)!
    let ctx = NSGraphicsContext(bitmapImageRep: image)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = ctx
    ctx.cgContext.scaleBy(x: Double(pixels) / 1024, y: Double(pixels) / 1024)
    let square = NSBezierPath(
        roundedRect: NSRect(x: 96, y: 96, width: 832, height: 832), xRadius: 192, yRadius: 192)
    NSGradient(starting: dark, ending: NSColor(srgbRed: 0.19, green: 0.11, blue: 0.31, alpha: 1))!.draw(
        in: square, angle: 80)
    NSColor.white.withAlphaComponent(0.14).setStroke()
    square.lineWidth = 6
    square.stroke()
    ctx.cgContext.translateBy(x: 512, y: 512)
    let disc = NSBezierPath(ovalIn: NSRect(x: -242, y: -242, width: 484, height: 484))
    NSGradient(colors: [
        pink, NSColor(srgbRed: 0.96, green: 0.36, blue: 0.8, alpha: 1),
        NSColor(srgbRed: 0.67, green: 0.5, blue: 1, alpha: 1), lilac,
    ])!.draw(in: disc, angle: 48)
    let ticks = pixels <= 32 ? 12 : 36
    for i in 0..<ticks {
        (i == 0 ? lilac : NSColor.white.withAlphaComponent(i % 3 == 0 ? 0.9 : 0.48)).setFill()
        let w = i == 0 || pixels <= 32 ? 36.0 : 14.0
        let tick = NSBezierPath(
            roundedRect: NSRect(x: -w / 2, y: 274, width: w, height: i == 0 ? 75 : 48), xRadius: w / 2,
            yRadius: w / 2)
        tick.fill()
        ctx.cgContext.rotate(by: 2 * Double.pi / Double(ticks))
    }
    dark.setFill()
    let mark = NSBezierPath()
    mark.move(to: NSPoint(x: -120, y: 17))
    mark.line(to: NSPoint(x: -60, y: 17))
    mark.curve(to: NSPoint(x: 0, y: -43), controlPoint1: NSPoint(x: 0, y: 17), controlPoint2: NSPoint(x: 0, y: 17))
    mark.line(to: NSPoint(x: 0, y: -127))
    mark.lineWidth = 72
    mark.lineCapStyle = .round
    dark.setStroke()
    mark.stroke()
    NSBezierPath(roundedRect: NSRect(x: 0, y: 52, width: 150, height: 73), xRadius: 36, yRadius: 36).fill()
    NSGraphicsContext.restoreGraphicsState()
    return image.representation(using: .png, properties: [:])!
}
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"
        try draw(size * scale).write(to: folder.appendingPathComponent(name))
    }
}
