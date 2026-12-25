// Draws AppIcon.icns. Run from the project folder: swift scripts/icon.swift
import AppKit

let space = CGColorSpace(name: CGColorSpace.sRGB)!
func rgb(_ h: Int, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [CGFloat(h >> 16 & 255) / 255, CGFloat(h >> 8 & 255) / 255, CGFloat(h & 255) / 255, a])!
}

func draw(_ g: CGContext) {   // 1024 x 1024, origin bottom left
    g.addPath(CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 185, cornerHeight: 185, transform: nil))
    g.setFillColor(rgb(0x1C1C1E)); g.fillPath()
    // A page with a turned corner and one highlighted line.
    let page = CGMutablePath()
    page.addLines(between: [CGPoint(x: 594, y: 772), CGPoint(x: 312, y: 772), CGPoint(x: 312, y: 252), CGPoint(x: 712, y: 252), CGPoint(x: 712, y: 654)])
    page.closeSubpath()
    g.addPath(page); g.setFillColor(rgb(0xF5F5F7)); g.setStrokeColor(rgb(0xF5F5F7))
    g.setLineWidth(36); g.setLineJoin(.round); g.drawPath(using: .fillStroke)
    let fold = CGMutablePath()
    fold.addLines(between: [CGPoint(x: 594, y: 772), CGPoint(x: 594, y: 654), CGPoint(x: 712, y: 654)])
    fold.closeSubpath()
    g.addPath(fold); g.setFillColor(rgb(0xB9B9C0)); g.setStrokeColor(rgb(0xB9B9C0)); g.drawPath(using: .fillStroke)
    g.setLineCap(.round); g.setLineWidth(68); g.setStrokeColor(rgb(0xFFB340))
    g.strokeLineSegments(between: [CGPoint(x: 392, y: 466), CGPoint(x: 632, y: 466)])
    g.setLineWidth(30); g.setStrokeColor(rgb(0x1C1C1E))
    g.strokeLineSegments(between: [CGPoint(x: 380, y: 574), CGPoint(x: 520, y: 574), CGPoint(x: 380, y: 358), CGPoint(x: 576, y: 358)])
}

let set = FileManager.default.temporaryDirectory.appendingPathComponent("Folio-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for pt in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = pt * scale
        let g = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        g.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)
        draw(g)
        let png = NSBitmapImageRep(cgImage: g.makeImage()!).representation(using: .png, properties: [:])!
        try png.write(to: set.appendingPathComponent("icon_\(pt)x\(pt)\(scale == 2 ? "@2x" : "").png"))
    }
}
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", set.path, "-o", "AppIcon.icns"]
try p.run(); p.waitUntilExit()
try FileManager.default.removeItem(at: set)
exit(p.terminationStatus)
