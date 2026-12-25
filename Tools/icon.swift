import AppKit

// Draws the app icon: a dark trackpad with its right edge lit. Usage: icon <folder.iconset>
let out = CommandLine.arguments[1]
try! FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
let glow = NSColor(red: 0.30, green: 0.90, blue: 0.86, alpha: 1)

func draw(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let t = NSAffineTransform(); t.scale(by: CGFloat(px) / 1024); t.concat()
    func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> NSBezierPath {
        NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: r, yRadius: r)
    }
    NSGradient(starting: NSColor(white: 0.24, alpha: 1), ending: NSColor(white: 0.10, alpha: 1))!.draw(in: box(100, 100, 824, 824, 185), angle: -90)
    NSColor(white: 0.05, alpha: 1).setFill(); box(210, 300, 604, 424, 56).fill()
    NSColor(white: 1, alpha: 0.18).setFill()
    for i in 0..<3 { box(240 + CGFloat(i) * 152, 632, 136, 62, 20).fill() }
    box(240, 330, 62, 278, 20).fill()
    NSGraphicsContext.saveGraphicsState()
    let s = NSShadow(); s.shadowColor = glow; s.shadowBlurRadius = 60 * CGFloat(px) / 1024; s.set()
    glow.setFill(); box(712, 330, 72, 364, 24).fill()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}
for size in [16, 32, 128, 256, 512] {
    try! draw(size).write(to: URL(fileURLWithPath: "\(out)/icon_\(size)x\(size).png"))
    try! draw(size * 2).write(to: URL(fileURLWithPath: "\(out)/icon_\(size)x\(size)@2x.png"))
}
