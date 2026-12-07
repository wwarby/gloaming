// Renders the app icon (dusk gradient, crescent moon, fading horizon) into
// App/Assets.xcassets/AppIcon.appiconset. Run: swift scripts/make-icon.swift
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "App/Assets.xcassets/AppIcon.appiconset")

func render(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px)
    let ctx = NSGraphicsContext.current!.cgContext
    // macOS icon grid: 824/1024 rounded square, centred.
    let inset = s * 100 / 1024, side = s - 2 * inset
    let rect = CGRect(x: inset, y: inset, width: side, height: side)
    let path = CGPath(roundedRect: rect, cornerWidth: side * 0.2237, cornerHeight: side * 0.2237, transform: nil)
    ctx.addPath(path); ctx.clip()
    let colors = [NSColor(srgbRed: 0.02, green: 0.02, blue: 0.07, alpha: 1).cgColor,
                  NSColor(srgbRed: 0.13, green: 0.10, blue: 0.30, alpha: 1).cgColor,
                  NSColor(srgbRed: 0.55, green: 0.27, blue: 0.38, alpha: 1).cgColor,
                  NSColor(srgbRed: 0.95, green: 0.55, blue: 0.35, alpha: 1).cgColor] as CFArray
    let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 0.45, 0.78, 1])!
    ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: rect.maxY), end: CGPoint(x: 0, y: rect.minY), options: [])
    // Horizon hills
    ctx.setFillColor(NSColor(srgbRed: 0.04, green: 0.03, blue: 0.08, alpha: 1).cgColor)
    ctx.move(to: CGPoint(x: rect.minX, y: rect.minY + side * 0.22))
    ctx.addCurve(to: CGPoint(x: rect.maxX, y: rect.minY + side * 0.17),
                 control1: CGPoint(x: rect.minX + side * 0.35, y: rect.minY + side * 0.34),
                 control2: CGPoint(x: rect.minX + side * 0.6, y: rect.minY + side * 0.08))
    ctx.addLine(to: CGPoint(x: rect.maxX, y: rect.minY)); ctx.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
    ctx.closePath(); ctx.fillPath()
    // Crescent moon: a disc minus an offset disc.
    let c = CGPoint(x: rect.midX + side * 0.06, y: rect.midY + side * 0.12), r = side * 0.24
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: side * 0.08, color: NSColor(srgbRed: 1, green: 0.93, blue: 0.75, alpha: 0.6).cgColor)
    ctx.beginTransparencyLayer(auxiliaryInfo: nil)
    ctx.setFillColor(NSColor(srgbRed: 1, green: 0.95, blue: 0.82, alpha: 1).cgColor)
    ctx.fillEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
    ctx.setBlendMode(.clear)
    let o = CGPoint(x: c.x + r * 0.45, y: c.y + r * 0.3)
    ctx.fillEllipse(in: CGRect(x: o.x - r * 0.92, y: o.y - r * 0.92, width: 1.84 * r, height: 1.84 * r))
    ctx.endTransparencyLayer()
    ctx.restoreGState()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

var images: [[String: String]] = []
for pt in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(pt)x\(pt)\(scale == 2 ? "@2x" : "").png"
        try! render(pt * scale).write(to: out.appendingPathComponent(name))
        images.append(["idiom": "mac", "size": "\(pt)x\(pt)", "scale": "\(scale)x", "filename": name])
    }
}
let json: [String: Any] = ["images": images, "info": ["version": 1, "author": "xcode"]]
try! JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys]).write(to: out.appendingPathComponent("Contents.json"))
print("wrote icons to \(out.path)")
