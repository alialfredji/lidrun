// Draws the lidrun app icon: a laptop seen from the side, lid almost shut,
// with light still coming out of the gap (agents running inside), at night.
// Usage: swift scripts/make-icon.swift <out-dir>   -> writes icon_1024.png and AppIcon.iconset/
import AppKit
import CoreGraphics

let outDir = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Resources")

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}

/// Apple-style continuous-corner squircle (superellipse) inside rect.
func squircle(_ r: CGRect) -> CGPath {
    let p = CGMutablePath()
    let n: CGFloat = 5.0
    let cx = r.midX, cy = r.midY, a = r.width / 2, b = r.height / 2
    let steps = 720
    for i in 0...steps {
        let t = CGFloat(i) / CGFloat(steps) * 2 * .pi
        let c = cos(t), s = sin(t)
        let x = cx + a * (c < 0 ? -1 : 1) * pow(abs(c), 2 / n)
        let y = cy + b * (s < 0 ? -1 : 1) * pow(abs(s), 2 / n)
        i == 0 ? p.move(to: CGPoint(x: x, y: y)) : p.addLine(to: CGPoint(x: x, y: y))
    }
    p.closeSubpath()
    return p
}

func draw(size: Int) -> CGImage {
    let S = CGFloat(size)
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.scaleBy(x: S / 1024, y: S / 1024)
    let space = CGColorSpace(name: CGColorSpace.sRGB)!

    // Body with a soft drop shadow, like Apple's icon grid (824 pt body on 1024 canvas).
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 28, color: rgb(0x000000, 0.35))
    ctx.addPath(shape); ctx.setFillColor(rgb(0x0E0C26)); ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(shape); ctx.clip()
    // Night sky.
    let sky = CGGradient(colorsSpace: space, colors: [rgb(0x2E2A78), rgb(0x161340), rgb(0x0A0920)] as CFArray, locations: [0, 0.55, 1])!
    ctx.drawLinearGradient(sky, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])

    // Stars.
    let stars: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
        (250, 800, 6, 0.85), (360, 720, 3.5, 0.55), (470, 830, 4.5, 0.7), (560, 745, 3, 0.5), (215, 680, 3, 0.45),
    ]
    for (x, y, r, a) in stars {
        ctx.setFillColor(rgb(0xFFFFFF, a)); ctx.fillEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
    }
    // Crescent moon.
    ctx.saveGState()
    let moon = CGRect(x: 662, y: 700, width: 124, height: 124)
    ctx.setShadow(offset: .zero, blur: 40, color: rgb(0xFDE68A, 0.45))
    ctx.beginTransparencyLayer(auxiliaryInfo: nil)
    ctx.setFillColor(rgb(0xFDE7A0)); ctx.fillEllipse(in: moon)
    ctx.setBlendMode(.clear)
    ctx.fillEllipse(in: moon.offsetBy(dx: -44, dy: 26))
    ctx.endTransparencyLayer()
    ctx.restoreGState()

    // Light spilling onto the "desk" from the gap.
    let pool = CGGradient(colorsSpace: space, colors: [rgb(0x34D399, 0.40), rgb(0x34D399, 0.0)] as CFArray, locations: [0, 1])!
    ctx.saveGState()
    ctx.translateBy(x: 300, y: 360); ctx.scaleBy(x: 1.9, y: 0.32)
    ctx.drawRadialGradient(pool, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 230, options: [])
    ctx.restoreGState()
    ctx.restoreGState() // end clip

    ctx.saveGState()
    ctx.addPath(shape); ctx.clip()

    // Laptop geometry (side view). Hinge on the right, lid open a few degrees on the left.
    let baseRect = CGRect(x: 262, y: 360, width: 540, height: 46)
    let hinge = CGPoint(x: 790, y: 410)
    let angle: CGFloat = 15 * .pi / 180
    let lidLen: CGFloat = 530, lidThick: CGFloat = 24

    // Soft light spilling out of the opening.
    do {
        let ox = hinge.x - lidLen * cos(angle)
        let c = CGPoint(x: ox - 10, y: 470)
        let spill = CGGradient(colorsSpace: space, colors: [rgb(0x6EE7B7, 0.60), rgb(0x34D399, 0.18), rgb(0x34D399, 0.0)] as CFArray, locations: [0, 0.45, 1])!
        ctx.saveGState()
        ctx.translateBy(x: c.x, y: c.y); ctx.scaleBy(x: 1.25, y: 1.0)
        ctx.drawRadialGradient(spill, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 210, options: [])
        ctx.restoreGState()
    }

    // Glow wedge between base and lid.
    let tipBottom = CGPoint(x: hinge.x - lidLen, y: baseRect.maxY)
    let tipTop = CGPoint(x: hinge.x - lidLen * cos(angle), y: hinge.y + lidLen * sin(angle) - 2)
    let wedge = CGMutablePath()
    wedge.move(to: CGPoint(x: hinge.x - 10, y: baseRect.maxY + 2))
    wedge.addLine(to: tipTop)
    wedge.addLine(to: CGPoint(x: tipBottom.x - 4, y: tipBottom.y))
    wedge.closeSubpath()
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 60, color: rgb(0x34D399, 0.95))
    ctx.addPath(wedge); ctx.clip()
    let beam = CGGradient(colorsSpace: space, colors: [rgb(0xD1FAE5), rgb(0x6EE7B7), rgb(0x10B981)] as CFArray, locations: [0, 0.45, 1])!
    ctx.drawLinearGradient(beam, start: CGPoint(x: tipBottom.x, y: 0), end: CGPoint(x: hinge.x, y: 0), options: [])
    ctx.restoreGState()
    // Soft halo around the opening.
    let halo = CGGradient(colorsSpace: space, colors: [rgb(0x6EE7B7, 0.55), rgb(0x34D399, 0)] as CFArray, locations: [0, 1])!
    ctx.drawRadialGradient(halo, startCenter: CGPoint(x: tipBottom.x + 10, y: baseRect.maxY + 30), startRadius: 0,
                           endCenter: CGPoint(x: tipBottom.x + 10, y: baseRect.maxY + 30), endRadius: 150, options: [])

    // Base.
    let metal = CGGradient(colorsSpace: space, colors: [rgb(0xF3F4F6), rgb(0xC9CDD4), rgb(0x8E949E)] as CFArray, locations: [0, 0.5, 1])!
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 24, color: rgb(0x000000, 0.5))
    let basePath = CGPath(roundedRect: baseRect, cornerWidth: 20, cornerHeight: 20, transform: nil)
    ctx.addPath(basePath); ctx.setFillColor(rgb(0xB8BDC6)); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(basePath); ctx.clip()
    ctx.drawLinearGradient(metal, start: CGPoint(x: 0, y: baseRect.maxY), end: CGPoint(x: 0, y: baseRect.minY), options: [])
    ctx.restoreGState()

    // Lid.
    ctx.saveGState()
    ctx.translateBy(x: hinge.x, y: hinge.y)
    ctx.rotate(by: -angle + .pi) // point the lid to the left, raised
    let lidRect = CGRect(x: 0, y: -lidThick, width: lidLen, height: lidThick)
    let lidPath = CGPath(roundedRect: lidRect, cornerWidth: 11, cornerHeight: 11, transform: nil)
    ctx.setShadow(offset: CGSize(width: 0, height: 8), blur: 18, color: rgb(0x000000, 0.35))
    ctx.addPath(lidPath); ctx.setFillColor(rgb(0xC9CDD4)); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.translateBy(x: hinge.x, y: hinge.y)
    ctx.rotate(by: -angle + .pi)
    ctx.addPath(lidPath); ctx.clip()
    let lidMetal = CGGradient(colorsSpace: space, colors: [rgb(0x9097A1), rgb(0xD5D9DF), rgb(0xF5F6F8)] as CFArray, locations: [0, 0.6, 1])!
    ctx.drawLinearGradient(lidMetal, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: -lidThick), options: [])
    ctx.restoreGState()


    ctx.restoreGState() // end clip

    // Subtle inner rim light.
    ctx.saveGState()
    ctx.addPath(shape); ctx.setStrokeColor(rgb(0xFFFFFF, 0.10)); ctx.setLineWidth(3); ctx.strokePath()
    ctx.restoreGState()
    return ctx.makeImage()!
}

func writePNG(_ img: CGImage, _ url: URL) {
    let rep = NSBitmapImageRep(cgImage: img)
    try! rep.representation(using: .png, properties: [:])!.write(to: url)
}

let iconset = outDir.appendingPathComponent("AppIcon.iconset")
try? FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
writePNG(draw(size: 1024), outDir.appendingPathComponent("icon_1024.png"))
for base in [16, 32, 128, 256, 512] {
    writePNG(draw(size: base), iconset.appendingPathComponent("icon_\(base)x\(base).png"))
    writePNG(draw(size: base * 2), iconset.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
print("wrote \(outDir.path)/icon_1024.png and \(iconset.path)")
