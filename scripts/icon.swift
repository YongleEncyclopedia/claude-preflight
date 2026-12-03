// Draw the two ends of a checked connection in a 128-point coordinate system.
import AppKit

let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0)!
        let context = NSGraphicsContext(bitmapImageRep: bitmap)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        let factor = CGFloat(pixels) / 128
        context.cgContext.scaleBy(x: factor, y: factor)
        let tile = NSBezierPath(roundedRect: NSRect(x: 8, y: 8, width: 112, height: 112), xRadius: 26, yRadius: 26)
        NSGradient(starting: NSColor(srgbRed: 0.10, green: 0.29, blue: 0.25, alpha: 1),
                   ending: NSColor(srgbRed: 0.17, green: 0.45, blue: 0.37, alpha: 1))!.draw(in: tile, angle: 65)
        let check = NSBezierPath()
        check.move(to: CGPoint(x: 34, y: 65))
        check.line(to: CGPoint(x: 55, y: 44))
        check.line(to: CGPoint(x: 94, y: 84))
        check.lineWidth = 9
        check.lineCapStyle = .round
        check.lineJoinStyle = .round
        NSColor.white.setStroke()
        check.stroke()
        for point in [CGPoint(x: 34, y: 65), CGPoint(x: 94, y: 84)] {
            let node = NSBezierPath(ovalIn: NSRect(x: point.x - 8, y: point.y - 8, width: 16, height: 16))
            NSColor(srgbRed: 0.68, green: 0.92, blue: 0.76, alpha: 1).setFill()
            node.fill()
        }
        NSGraphicsContext.restoreGraphicsState()
        let suffix = scale == 1 ? "" : "@2x"
        let file = directory.appendingPathComponent("icon_\(size)x\(size)\(suffix).png")
        try bitmap.representation(using: .png, properties: [:])!.write(to: file)
    }
}
