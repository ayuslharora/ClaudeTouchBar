import AppKit

// Draws the app icon and writes Resources/AppIcon.icns: `make icon`.
let full: CGFloat = 1024, tile = CGRect(x: 100, y: 100, width: 824, height: 824)

func color(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha)
}
func round(_ r: CGRect, _ radius: CGFloat) -> CGPath { CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil) }
func fill(_ c: CGContext, _ path: CGPath, from top: CGColor, to bottom: CGColor) {
    let box = path.boundingBox
    c.saveGState(); c.addPath(path); c.clip()
    c.drawLinearGradient(CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [top, bottom] as CFArray, locations: nil)!,
                         start: CGPoint(x: box.midX, y: box.maxY), end: CGPoint(x: box.midX, y: box.minY), options: [])
    c.restoreGState()
}
func edge(_ c: CGContext, _ r: CGRect, _ radius: CGFloat, _ width: CGFloat, _ colour: CGColor) {
    c.addPath(round(r.insetBy(dx: width / 2, dy: width / 2), radius - width / 2))
    c.setStrokeColor(colour); c.setLineWidth(width); c.strokePath()
}
/// The rounded tile every Mac icon sits on, with its soft shadow.
func background(_ c: CGContext, from top: CGColor, to bottom: CGColor) {
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -10 * c.ctm.a), blur: 24 * c.ctm.a, color: color(0, 0.3))
    c.addPath(round(tile, 185)); c.setFillColor(bottom); c.fillPath()
    c.restoreGState()
    fill(c, round(tile, 185), from: top, to: bottom)
}

func shadowed(_ c: CGContext, _ path: CGPath, _ colour: CGColor, blur: CGFloat, drop: CGFloat, _ shade: CGColor) {
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -drop * c.ctm.a), blur: blur * c.ctm.a, color: shade)
    c.addPath(path); c.setFillColor(colour); c.fillPath()
    c.restoreGState()
}
/// What is left of your plan: a ring, open where it has been used.
func ring(_ c: CGContext, at middle: CGPoint, radius: CGFloat, width: CGFloat, track: CGColor, from top: CGColor, to bottom: CGColor) {
    let whole = CGMutablePath(); whole.addArc(center: middle, radius: radius, startAngle: 0, endAngle: 2 * .pi, clockwise: false)
    c.addPath(whole); c.setLineWidth(width); c.setStrokeColor(track); c.strokePath()
    let left = CGMutablePath(); left.addArc(center: middle, radius: radius, startAngle: .pi / 2, endAngle: -.pi * 0.98, clockwise: true)
    fill(c, left.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 1), from: top, to: bottom)
}

/// A keyboard seen up close: dark keys running off the edges, and the Touch Bar glowing above them.
func draw(_ c: CGContext) {
    background(c, from: color(0x1F1F21), to: color(0x000000))
    c.saveGState(); c.addPath(round(tile, 185)); c.clip()
    let key: CGFloat = 216, gap: CGFloat = 30
    for (row, shift) in [(0, CGFloat(-64)), (1, CGFloat(-154))] {
        for column in 0..<5 {
            let r = CGRect(x: 100 + shift + CGFloat(column) * (key + gap), y: 268 - CGFloat(row) * (key + gap), width: key, height: key)
            fill(c, round(r, 46), from: color(0x424246), to: color(0x232326)); edge(c, r, 46, 6, color(0xFFFFFF, 0.15))
        }
    }
    c.restoreGState()
    let bar = CGRect(x: 168, y: 540, width: 688, height: 236)
    shadowed(c, round(bar, 118), color(0xFF7A29), blur: 90, drop: 10, color(0xFF7A29, 0.6))
    fill(c, round(bar, 118), from: color(0xFF9A4D), to: color(0xFF6F1F)); edge(c, bar, 118, 6, color(0xFFFFFF, 0.3))
    ring(c, at: CGPoint(x: 292, y: 658), radius: 56, width: 32, track: color(0xFFFFFF, 0.32), from: color(0xFFFFFF), to: color(0xFFF1E6))
    fill(c, round(CGRect(x: 412, y: 610, width: 372, height: 96), 48), from: color(0xFFFFFF), to: color(0xFFF1E6))
}

func png(_ pixels: Int) -> Data {
    let c = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.scaleBy(x: CGFloat(pixels) / full, y: CGFloat(pixels) / full)
    draw(c)
    return NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!
}

let set = FileManager.default.temporaryDirectory.appendingPathComponent("AppIcon-\(getpid()).iconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    try png(size).write(to: set.appendingPathComponent("icon_\(size)x\(size).png"))
    try png(size * 2).write(to: set.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
let pack = Process()
pack.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
pack.arguments = ["-c", "icns", set.path, "-o", CommandLine.arguments.dropFirst().first ?? "Resources/AppIcon.icns"]
try pack.run(); pack.waitUntilExit()
try? FileManager.default.removeItem(at: set)
exit(pack.terminationStatus)
