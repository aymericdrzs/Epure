import AppKit
// Un anneau de disque et la part qu'on en retire : deux formes, deux teintes, aucun effet.
func rgb(_ h: Int) -> NSColor {
    NSColor(srgbRed: CGFloat(h >> 16 & 255)/255, green: CGFloat(h >> 8 & 255)/255, blue: CGFloat(h & 255)/255, alpha: 1)
}
func draw(_ c: CGContext) {   // repère 1024 × 1024
    rgb(0xDDF7EA).setFill()
    NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186).fill()
    let green = rgb(0x12A874).cgColor
    c.setStrokeColor(green); c.setLineWidth(104); c.setLineCap(.round)
    c.addArc(center: CGPoint(x: 512, y: 512), radius: 206, startAngle: .pi/2, endAngle: 0, clockwise: false)
    c.strokePath()
    c.setFillColor(green); c.fillEllipse(in: CGRect(x: 600, y: 600, width: 116, height: 116))
}
let dir = CommandLine.arguments[1]
for (pt, k) in [(16,1),(16,2),(32,1),(32,2),(128,1),(128,2),(256,1),(256,2),(512,1),(512,2)] {
    let px = pt * k
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let g = NSGraphicsContext(bitmapImageRep: rep)!; NSGraphicsContext.current = g
    g.cgContext.scaleBy(x: CGFloat(px)/1024, y: CGFloat(px)/1024)
    draw(g.cgContext)
    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(dir)/icon_\(pt)x\(pt)\(k == 2 ? "@2x" : "").png"))
}
