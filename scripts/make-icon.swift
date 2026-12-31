// Draws Resources/AppIcon.icns: an amber chat bubble on graphite (omp's
// graphite-amber theme). Run: swift scripts/make-icon.swift
import AppKit

func color(_ hex: UInt32) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}

func draw(size: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let scale = CGFloat(size) / 1024
    NSGraphicsContext.current!.cgContext.scaleBy(x: scale, y: scale)

    // macOS icon grid: 824pt tile centred in 1024, corner radius ~185.
    let tile = NSRect(x: 100, y: 100, width: 824, height: 824)
    let tilePath = NSBezierPath(roundedRect: tile, xRadius: 185, yRadius: 185)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
    shadow.shadowOffset = NSSize(width: 0, height: -12)
    shadow.shadowBlurRadius = 28
    shadow.set()
    NSGradient(starting: color(0x2D3036), ending: color(0x18191C))!.draw(in: tilePath, angle: -90)
    NSGraphicsContext.restoreGraphicsState()
    color(0x404550).setStroke()
    tilePath.lineWidth = 3
    tilePath.stroke()

    // The bubble, with its tail at the bottom left.
    let bubble = NSBezierPath(roundedRect: NSRect(x: 232, y: 330, width: 560, height: 420), xRadius: 200, yRadius: 200)
    let tail = NSBezierPath()
    tail.move(to: NSPoint(x: 300, y: 420))
    tail.curve(to: NSPoint(x: 236, y: 262), controlPoint1: NSPoint(x: 300, y: 340), controlPoint2: NSPoint(x: 276, y: 290))
    tail.curve(to: NSPoint(x: 420, y: 352), controlPoint1: NSPoint(x: 320, y: 270), controlPoint2: NSPoint(x: 380, y: 300))
    tail.close()
    bubble.append(tail)
    NSGradient(starting: color(0xF6C79A), ending: color(0xE89E5E))!.draw(in: bubble, angle: -90)

    // Three dots in graphite.
    color(0x1C1E22).setFill()
    for x in [392, 512, 632] {
        NSBezierPath(ovalIn: NSRect(x: CGFloat(x) - 38, y: 502, width: 76, height: 76)).fill()
    }

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let iconset = FileManager.default.temporaryDirectory.appending(path: "AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    try draw(size: points).write(to: iconset.appending(path: "icon_\(points)x\(points).png"))
    try draw(size: points * 2).write(to: iconset.appending(path: "icon_\(points)x\(points)@2x.png"))
}
let output = root.appending(path: "Resources/AppIcon.icns")
try FileManager.default.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
let iconutil = Process()
iconutil.executableURL = URL(filePath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", output.path]
try iconutil.run()
iconutil.waitUntilExit()
try draw(size: 512).write(to: root.appending(path: "Resources/AppIcon-preview.png"))
print(iconutil.terminationStatus == 0 ? "Wrote \(output.path)" : "iconutil failed")
