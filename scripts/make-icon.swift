// Draws the original CleanWithDivz app icon and writes the AppIcon asset catalog.
// Usage: swift scripts/make-icon.swift   (run from the repository root)
import AppKit

let size: CGFloat = 1024
let image = NSImage(size: NSSize(width: size, height: size))
image.lockFocus()

// Rounded-square base with a cyan → blue → purple gradient.
let inset: CGFloat = 100
let base = NSRect(x: inset, y: inset, width: size - 2 * inset, height: size - 2 * inset)
let basePath = NSBezierPath(roundedRect: base, xRadius: 190, yRadius: 190)
NSGraphicsContext.saveGraphicsState()
let shadow = NSShadow()
shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
shadow.shadowBlurRadius = 28
shadow.shadowOffset = NSSize(width: 0, height: -12)
shadow.set()
NSGradient(colors: [
    NSColor(calibratedRed: 0.12, green: 0.74, blue: 0.92, alpha: 1),
    NSColor(calibratedRed: 0.23, green: 0.45, blue: 0.97, alpha: 1),
    NSColor(calibratedRed: 0.56, green: 0.36, blue: 0.95, alpha: 1),
])!.draw(in: basePath, angle: -50)
NSGraphicsContext.restoreGraphicsState()

// Soft top gloss.
NSGraphicsContext.saveGraphicsState()
basePath.addClip()
NSGradient(colors: [NSColor.white.withAlphaComponent(0.28), NSColor.white.withAlphaComponent(0)])!
    .draw(in: NSRect(x: inset, y: size / 2, width: size - 2 * inset, height: size / 2 - inset), angle: -90)
NSGraphicsContext.restoreGraphicsState()

// Four-point sparkle.
func sparkle(center: NSPoint, radius: CGFloat, waist: CGFloat) -> NSBezierPath {
    let path = NSBezierPath()
    let points = 4
    for i in 0..<(points * 2) {
        let angle = CGFloat(i) * .pi / CGFloat(points) + .pi / 2
        let r = i % 2 == 0 ? radius : waist
        let p = NSPoint(x: center.x + cos(angle) * r, y: center.y + sin(angle) * r)
        i == 0 ? path.move(to: p) : path.line(to: p)
    }
    path.close()
    return path
}
NSColor.white.setFill()
sparkle(center: NSPoint(x: 470, y: 470), radius: 250, waist: 62).fill()
NSColor.white.withAlphaComponent(0.85).setFill()
sparkle(center: NSPoint(x: 720, y: 720), radius: 95, waist: 26).fill()
NSColor.white.withAlphaComponent(0.7).setFill()
NSBezierPath(ovalIn: NSRect(x: 690, y: 300, width: 56, height: 56)).fill()
image.unlockFocus()

let dir = URL(fileURLWithPath: "CleanWithDivz/Resources/Assets.xcassets/AppIcon.appiconset", isDirectory: true)
try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
var images: [[String: String]] = []
for pt in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = pt * scale
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                   bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.imageInterpolation = .high
        image.draw(in: NSRect(x: 0, y: 0, width: px, height: px))
        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(pt)x\(pt)\(scale == 2 ? "@2x" : "").png"
        try rep.representation(using: .png, properties: [:])!.write(to: dir.appendingPathComponent(name))
        images.append(["size": "\(pt)x\(pt)", "idiom": "mac", "filename": name, "scale": "\(scale)x"])
    }
}
let contents: [String: Any] = ["images": images, "info": ["version": 1, "author": "xcode"]]
try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
    .write(to: dir.appendingPathComponent("Contents.json"))
try #"{"info":{"version":1,"author":"xcode"}}"#.data(using: .utf8)!
    .write(to: URL(fileURLWithPath: "CleanWithDivz/Resources/Assets.xcassets/Contents.json"))
print("Wrote \(dir.path)")
