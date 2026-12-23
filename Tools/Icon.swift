// Draw the app's own two-ring mark directly at each AppKit resolution.
import AppKit

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: a)
}

func paint() {
    let rect = NSRect(x: 9, y: 9, width: 110, height: 110)
    let plate = NSBezierPath(roundedRect: rect, xRadius: 26, yRadius: 26)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = color(9, 20, 35, 0.32)
    shadow.shadowOffset = NSSize(width: 0, height: -2.8)
    shadow.shadowBlurRadius = 4.2
    shadow.set()
    color(18, 28, 45).setFill()
    plate.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(starting: color(46, 63, 83), ending: color(13, 20, 34))!.draw(in: plate, angle: -80)
    plate.lineWidth = 0.85
    color(255, 255, 255, 0.33).setStroke()
    plate.stroke()
    func ring(_ radius: CGFloat, _ amount: CGFloat, _ a: NSColor, _ b: NSColor) {
        let path = NSBezierPath()
        path.lineCapStyle = .round
        path.lineWidth = 10
        path.appendArc(withCenter: NSPoint(x: 64, y: 64), radius: radius, startAngle: 90, endAngle: -270, clockwise: true)
        b.withAlphaComponent(0.18).setStroke()
        path.stroke()
        let fill = NSBezierPath()
        fill.appendArc(withCenter: NSPoint(x: 64, y: 64), radius: radius, startAngle: 90, endAngle: 90 - amount * 360, clockwise: true)
        NSGraphicsContext.saveGraphicsState()
        let stroke = fill.cgPath.copy(strokingWithWidth: 10, lineCap: .round, lineJoin: .round, miterLimit: 1)
        let cg = NSGraphicsContext.current!.cgContext
        cg.addPath(stroke)
        cg.clip()
        NSGradient(starting: a, ending: b)!.draw(in: rect, angle: -90)
        NSGraphicsContext.restoreGraphicsState()
    }
    ring(36, 0.824, color(118, 255, 224), color(11, 181, 150))
    ring(21.5, 0.585, color(150, 205, 255), color(57, 122, 252))
}

let output = URL(fileURLWithPath: CommandLine.arguments[1])
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = points * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px,
             bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
             colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        bitmap.size = NSSize(width: 128, height: 128)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        paint()
        NSGraphicsContext.restoreGraphicsState()
        let filename = "icon_\(points)x\(points)" + (scale == 2 ? "@2x.png" : ".png")
        try bitmap.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent(filename))
    }
}
