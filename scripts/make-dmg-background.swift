// Renders the DMG window background (dusk sky, stars, hills, drag arrow) at 1x
// and 2x into Packaging/dmg-background.tiff, the same 660x400 layout as
// Spectra Space's installer. scripts/make-dmg.sh places the app at (180, 200)
// and Applications at (480, 200); the arrow sits between them.
// Run: swift scripts/make-dmg-background.swift
import AppKit

let W: CGFloat = 660, H: CGFloat = 400
let root = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
let outDir = root.appendingPathComponent("Packaging")
let scratch = root.appendingPathComponent("scratch/dmg-background")
try! FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
try! FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    NSColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: a).cgColor
}

// Deterministic stars, so the image only changes when this script does.
var seed: UInt64 = 0x6C6F_616D
func rand() -> CGFloat {
    seed = seed &* 6364136223846793005 &+ 1442695040888963407
    return CGFloat(seed >> 33) / CGFloat(UInt64(1) << 31)
}
let stars: [(CGFloat, CGFloat, CGFloat, CGFloat)] = (0..<70).map { _ in
    (rand() * W, rand() * H * 0.55, 0.4 + rand() * 0.9, 0.15 + rand() * 0.5)
}

func render(scale: CGFloat) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(W * scale), pixelsHigh: Int(H * scale),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: W, height: H)  // 72 dpi at 1x, 144 dpi at 2x
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    // Draw in Finder's top-down points.
    // rep.size makes the context already scale points to pixels.
    ctx.translateBy(x: 0, y: H); ctx.scaleBy(x: 1, y: -1)
    let space = CGColorSpace(name: CGColorSpace.sRGB)!

    // Sky: night overhead, fading through violet to a low amber glow.
    // Finder draws icon labels in black over a background picture, so the band
    // behind them (about y 255-285) is the light afterglow.
    let sky = CGGradient(colorsSpace: space,
                         colors: [rgb(8, 7, 22), rgb(26, 20, 60), rgb(92, 50, 104), rgb(196, 112, 120), rgb(246, 178, 132), rgb(252, 214, 166)] as CFArray,
                         locations: [0, 0.3, 0.48, 0.6, 0.7, 0.8])!
    ctx.drawLinearGradient(sky, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: H), options: [])
    // A soft warm bloom low on the horizon, off-centre like the last light.
    let bloom = CGGradient(colorsSpace: space, colors: [rgb(255, 226, 180, 0.45), rgb(255, 226, 180, 0)] as CFArray, locations: [0, 1])!
    ctx.drawRadialGradient(bloom, startCenter: CGPoint(x: 430, y: 380), startRadius: 0,
                           endCenter: CGPoint(x: 430, y: 380), endRadius: 320, options: [])

    for (x, y, r, a) in stars {
        ctx.setFillColor(rgb(255, 244, 220, a * (1 - y / (H * 0.6))))
        ctx.fillEllipse(in: CGRect(x: x - r / 2, y: y - r / 2, width: r, height: r))
    }

    // Small crescent moon, top right.
    let mc = CGPoint(x: 588, y: 62), mr: CGFloat = 15
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 18, color: rgb(255, 236, 190, 0.55))
    ctx.beginTransparencyLayer(auxiliaryInfo: nil)
    ctx.setFillColor(rgb(255, 242, 210))
    ctx.fillEllipse(in: CGRect(x: mc.x - mr, y: mc.y - mr, width: 2 * mr, height: 2 * mr))
    ctx.setBlendMode(.clear)
    ctx.fillEllipse(in: CGRect(x: mc.x - mr * 0.45, y: mc.y - mr * 1.25, width: 1.84 * mr, height: 1.84 * mr))
    ctx.endTransparencyLayer()
    ctx.restoreGState()

    // Two layers of hills along the bottom.
    func hill(_ color: CGColor, _ pts: [(CGFloat, CGFloat)]) {
        ctx.setFillColor(color)
        ctx.move(to: CGPoint(x: 0, y: H)); ctx.addLine(to: CGPoint(x: 0, y: pts[0].1))
        var prev = CGPoint(x: 0, y: pts[0].1)
        for (x, y) in pts.dropFirst() {
            let mid = (prev.x + x) / 2
            ctx.addCurve(to: CGPoint(x: x, y: y), control1: CGPoint(x: mid, y: prev.y), control2: CGPoint(x: mid, y: y))
            prev = CGPoint(x: x, y: y)
        }
        ctx.addLine(to: CGPoint(x: W, y: H)); ctx.closePath(); ctx.fillPath()
    }
    hill(rgb(40, 24, 52), [(0, 352), (150, 336), (330, 358), (500, 330), (660, 346)])
    hill(rgb(12, 9, 22), [(0, 372), (120, 360), (290, 382), (470, 364), (660, 378)])

    // Drag arrow between the two icons.
    ctx.setStrokeColor(rgb(255, 241, 208, 0.62))
    ctx.setLineWidth(2); ctx.setLineCap(.round); ctx.setLineJoin(.round)
    ctx.move(to: CGPoint(x: 290, y: 194)); ctx.addLine(to: CGPoint(x: 370, y: 194))
    ctx.move(to: CGPoint(x: 356, y: 180)); ctx.addLine(to: CGPoint(x: 371, y: 194)); ctx.addLine(to: CGPoint(x: 356, y: 208))
    ctx.strokePath()

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

var paths: [String] = []
for scale: CGFloat in [1, 2] {
    let url = scratch.appendingPathComponent("background@\(Int(scale))x.tiff")
    try! render(scale: scale).tiffRepresentation(using: .lzw, factor: 0)!.write(to: url)
    paths.append(url.path)
}
let tiff = outDir.appendingPathComponent("dmg-background.tiff").path
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/tiffutil")
p.arguments = ["-cathidpicheck"] + paths + ["-out", tiff]
try! p.run(); p.waitUntilExit()
guard p.terminationStatus == 0 else {
    FileHandle.standardError.write("tiffutil failed (\(p.terminationStatus)); \(tiff) not written\n".data(using: .utf8)!)
    exit(1)
}
print("wrote \(tiff)")
