// Draws Resources/AppIcon.icns. Run: swift scripts/make-icon.swift
import AppKit

func draw(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let t = NSAffineTransform(); t.scale(by: CGFloat(px) / 1024); t.concat()
    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
    NSGradient(starting: NSColor(srgbRed: 0.05, green: 0.36, blue: 0.42, alpha: 1), ending: NSColor(srgbRed: 0.13, green: 0.68, blue: 0.62, alpha: 1))!.draw(in: tile, angle: 90)
    // A phone, with one arrow going in and one coming out.
    let phone = NSBezierPath(roundedRect: NSRect(x: 342, y: 212, width: 340, height: 600), xRadius: 62, yRadius: 62)
    NSColor.white.setFill(); phone.fill()
    NSColor(srgbRed: 0.05, green: 0.36, blue: 0.42, alpha: 1).setFill()
    NSBezierPath(roundedRect: NSRect(x: 462, y: 246, width: 100, height: 14), xRadius: 7, yRadius: 7).fill()
    func arrow(y: CGFloat, right: Bool, _ color: NSColor) {
        let p = NSBezierPath()
        p.move(to: NSPoint(x: -240, y: -30)); p.line(to: NSPoint(x: 90, y: -30)); p.line(to: NSPoint(x: 90, y: -95)); p.line(to: NSPoint(x: 240, y: 0))
        p.line(to: NSPoint(x: 90, y: 95)); p.line(to: NSPoint(x: 90, y: 30)); p.line(to: NSPoint(x: -240, y: 30)); p.close()
        let m = NSAffineTransform(); m.translateX(by: 512, yBy: y); if !right { m.scaleX(by: -1, yBy: 1) }
        p.transform(using: m as AffineTransform)
        p.lineJoinStyle = .round; p.lineWidth = 34
        NSColor.white.setStroke(); p.stroke(); color.setFill(); p.fill()
    }
    arrow(y: 632, right: true, NSColor(srgbRed: 0.98, green: 0.58, blue: 0.24, alpha: 1))
    arrow(y: 418, right: false, NSColor(srgbRed: 0.07, green: 0.47, blue: 0.50, alpha: 1))
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let set = FileManager.default.temporaryDirectory.appendingPathComponent("AppIcon-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for s in [16, 32, 128, 256, 512] {
    try draw(s).write(to: set.appendingPathComponent("icon_\(s)x\(s).png"))
    try draw(s * 2).write(to: set.appendingPathComponent("icon_\(s)x\(s)@2x.png"))
}
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", set.path, "-o", "Resources/AppIcon.icns"]
try p.run(); p.waitUntilExit()
try FileManager.default.removeItem(at: set)
exit(p.terminationStatus)
