// Draws the app icon: swift scripts/icon.swift <out.iconset>
import AppKit
let out = CommandLine.arguments[1]
try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
for (size, scale) in [(16,1),(16,2),(32,1),(32,2),(128,1),(128,2),(256,1),(256,2),(512,1),(512,2)] {
    let px = size * scale, s = CGFloat(px)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let box = NSRect(x: s * 0.1, y: s * 0.1, width: s * 0.8, height: s * 0.8)
    NSColor(red: 0.09, green: 0.09, blue: 0.11, alpha: 1).setFill()
    NSBezierPath(roundedRect: box, xRadius: s * 0.18, yRadius: s * 0.18).fill()
    let ocean = NSGradient(starting: NSColor(red: 0.24, green: 0.42, blue: 1, alpha: 1), ending: NSColor(red: 0.35, green: 0.84, blue: 1, alpha: 1))!
    for (i, h) in [0.14, 0.30, 0.46, 0.24, 0.36, 0.16].enumerated() {
        let w = s * 0.05, x = s * (0.255 + 0.088 * CGFloat(i)), bar = s * CGFloat(h)
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: NSRect(x: x, y: (s - bar) / 2, width: w, height: bar), xRadius: w / 2, yRadius: w / 2).addClip()
        ocean.draw(in: NSRect(x: 0, y: s * 0.27, width: s, height: s * 0.46), angle: 90)
        NSGraphicsContext.restoreGraphicsState()
    }
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"))
}
