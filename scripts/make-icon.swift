// Draws the app icon and writes Resources/AppIcon.icns.
// Run: swift scripts/make-icon.swift   (from the repo root)
import AppKit

func draw(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px)
    // macOS icon grid: the tile is ~80% of the canvas, corner radius ~22% of the tile.
    let tile = NSRect(x: s * 0.1, y: s * 0.1, width: s * 0.8, height: s * 0.8)
    let path = NSBezierPath(roundedRect: tile, xRadius: s * 0.18, yRadius: s * 0.18)
    NSGradient(starting: NSColor(calibratedRed: 0.16, green: 0.36, blue: 0.86, alpha: 1),
               ending: NSColor(calibratedRed: 0.42, green: 0.20, blue: 0.78, alpha: 1))!
        .draw(in: path, angle: -60)

    func text(_ t: String, _ size: CGFloat, _ center: NSPoint, _ alpha: CGFloat) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: size, weight: .bold),
            .foregroundColor: NSColor.white.withAlphaComponent(alpha),
        ]
        let str = NSAttributedString(string: t, attributes: attrs)
        let b = str.size()
        str.draw(at: NSPoint(x: center.x - b.width / 2, y: center.y - b.height / 2))
    }
    text("Ая", s * 0.25, NSPoint(x: s * 0.38, y: s * 0.60), 1)
    text("Az", s * 0.25, NSPoint(x: s * 0.62, y: s * 0.38), 0.75)
    // A small swap arrow between the two.
    let arrow = NSBezierPath()
    arrow.lineWidth = s * 0.025
    arrow.lineCapStyle = .round
    arrow.move(to: NSPoint(x: s * 0.62, y: s * 0.62))
    arrow.curve(to: NSPoint(x: s * 0.70, y: s * 0.52),
                controlPoint1: NSPoint(x: s * 0.68, y: s * 0.62), controlPoint2: NSPoint(x: s * 0.70, y: s * 0.58))
    arrow.move(to: NSPoint(x: s * 0.665, y: s * 0.55))
    arrow.line(to: NSPoint(x: s * 0.70, y: s * 0.51))
    arrow.line(to: NSPoint(x: s * 0.735, y: s * 0.55))
    NSColor.white.withAlphaComponent(0.9).setStroke()
    arrow.stroke()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let fm = FileManager.default
let set = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("AppIcon.iconset")
try? fm.removeItem(at: set)
try! fm.createDirectory(at: set, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try! draw(base).write(to: set.appendingPathComponent("icon_\(base)x\(base).png"))
    try! draw(base * 2).write(to: set.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", set.path, "-o", "Resources/AppIcon.icns"]
try! p.run()
p.waitUntilExit()
try! draw(512).write(to: URL(fileURLWithPath: "Resources/AppIcon-preview.png"))
print(p.terminationStatus == 0 ? "wrote Resources/AppIcon.icns" : "iconutil failed")
