// Draws PanterraRosa's original artwork with CoreGraphics: the app icon and the 1990s-style banner.
// Usage: swift app/art/make_art.swift <out_dir>
// Writes icon_1024.png, banner.png (900x120) and banner@2x.png (1800x240).
import AppKit
import CoreGraphics
import Foundation

let outDir = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".", isDirectory: true)
try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}

func canvas(_ w: Int, _ h: Int, _ draw: (CGContext) -> Void) -> CGImage {
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    // Flip so y grows downwards, like most drawing tools.
    ctx.translateBy(x: 0, y: CGFloat(h))
    ctx.scaleBy(x: 1, y: -1)
    draw(ctx)
    return ctx.makeImage()!
}

func save(_ image: CGImage, _ name: String) {
    let rep = NSBitmapImageRep(cgImage: image)
    try! rep.representation(using: .png, properties: [:])!.write(to: outDir.appendingPathComponent(name))
    print(outDir.appendingPathComponent(name).path)
}

func linear(_ ctx: CGContext, _ colors: [CGColor], from: CGPoint, to: CGPoint) {
    let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: nil)!
    ctx.drawLinearGradient(g, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
}

func radial(_ ctx: CGContext, _ colors: [CGColor], center: CGPoint, radius: CGFloat) {
    let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: nil)!
    ctx.drawRadialGradient(g, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
}

/// The helmeted panther head, drawn around (cx, cy) at scale s (s = 1 → about 560 px wide).
/// silhouette = true draws it as a single dark shape (for the banner).
func panther(_ ctx: CGContext, cx: CGFloat, cy: CGFloat, s: CGFloat, silhouette: Bool) {
    func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: cx + x * s, y: cy + y * s) }
    let dark = rgb(0x0B0507)
    let pink = silhouette ? dark : rgb(0xE8589A)
    let pinkLight = silhouette ? dark : rgb(0xF6A9CB)
    let pinkDeep = silhouette ? dark : rgb(0xB8336F)

    // Ears (poking out through the helmet).
    for side: CGFloat in [-1, 1] {
        let ear = CGMutablePath()
        ear.move(to: p(side * 150, -150))
        ear.addLine(to: p(side * 255, -300))
        ear.addLine(to: p(side * 255, -95))
        ear.closeSubpath()
        ctx.addPath(ear); ctx.setFillColor(pink); ctx.fillPath()
        if !silhouette {
            let inner = CGMutablePath()
            inner.move(to: p(side * 175, -150))
            inner.addLine(to: p(side * 240, -255))
            inner.addLine(to: p(side * 240, -125))
            inner.closeSubpath()
            ctx.addPath(inner); ctx.setFillColor(pinkLight); ctx.fillPath()
        }
    }

    // Face and cheeks.
    ctx.setFillColor(pink)
    ctx.fillEllipse(in: CGRect(x: cx - 270 * s, y: cy - 170 * s, width: 540 * s, height: 420 * s))
    for side: CGFloat in [-1, 1] { // cheek tufts
        let tuft = CGMutablePath()
        tuft.move(to: p(side * 230, 40))
        tuft.addLine(to: p(side * 300, 110))
        tuft.addLine(to: p(side * 235, 120))
        tuft.addLine(to: p(side * 285, 170))
        tuft.addLine(to: p(side * 200, 160))
        tuft.closeSubpath()
        ctx.addPath(tuft); ctx.fillPath()
    }

    if !silhouette {
        // Muzzle, nose, mouth, whiskers.
        ctx.setFillColor(pinkLight)
        ctx.fillEllipse(in: CGRect(x: cx - 150 * s, y: cy + 60 * s, width: 300 * s, height: 175 * s))
        let nose = CGMutablePath()
        nose.move(to: p(-45, 80)); nose.addLine(to: p(45, 80)); nose.addLine(to: p(0, 125)); nose.closeSubpath()
        ctx.addPath(nose); ctx.setFillColor(pinkDeep); ctx.fillPath()
        ctx.setStrokeColor(pinkDeep); ctx.setLineWidth(9 * s); ctx.setLineCap(.round)
        ctx.move(to: p(0, 125)); ctx.addLine(to: p(0, 160))
        ctx.move(to: p(0, 160)); ctx.addQuadCurve(to: p(-60, 170), control: p(-30, 190))
        ctx.move(to: p(0, 160)); ctx.addQuadCurve(to: p(60, 170), control: p(30, 190))
        ctx.strokePath()
        ctx.setStrokeColor(rgb(0xFFFFFF, 0.85)); ctx.setLineWidth(5 * s)
        for side: CGFloat in [-1, 1] {
            for (i, dy) in [CGFloat(-10), 15, 40].enumerated() {
                ctx.move(to: p(side * 95, 120 + dy))
                ctx.addQuadCurve(to: p(side * (330 + CGFloat(i) * 15), 95 + dy * 1.6), control: p(side * 220, 100 + dy))
            }
        }
        ctx.strokePath()
    }

    // The helmet: a battered steel dome over the top of the head, with a horizontal visor slit.
    let helmet = CGMutablePath()
    helmet.move(to: p(-285, 40))
    helmet.addCurve(to: p(0, -300), control1: p(-300, -170), control2: p(-170, -300))
    helmet.addCurve(to: p(285, 40), control1: p(170, -300), control2: p(300, -170))
    helmet.addLine(to: p(240, 45))
    helmet.addLine(to: p(-240, 45))
    helmet.closeSubpath()
    ctx.saveGState()
    ctx.addPath(helmet); ctx.clip()
    if silhouette {
        ctx.setFillColor(dark); ctx.fill(CGRect(x: cx - 320 * s, y: cy - 320 * s, width: 640 * s, height: 400 * s))
    } else {
        linear(ctx, [rgb(0xD9DEE3), rgb(0x8C949C), rgb(0x4A5157)], from: p(-200, -300), to: p(220, 60))
        // Pink racing stripe front to back.
        ctx.setFillColor(rgb(0xE8589A, 0.9)); ctx.fill(CGRect(x: cx - 34 * s, y: cy - 320 * s, width: 68 * s, height: 250 * s))
        // A dent and scratches.
        ctx.setFillColor(rgb(0x2E3338, 0.35)); ctx.fillEllipse(in: CGRect(x: cx + 110 * s, y: cy - 205 * s, width: 70 * s, height: 46 * s))
        ctx.setStrokeColor(rgb(0xFFFFFF, 0.55)); ctx.setLineWidth(4 * s)
        ctx.move(to: p(-190, -150)); ctx.addLine(to: p(-120, -195))
        ctx.move(to: p(-175, -125)); ctx.addLine(to: p(-130, -150))
        ctx.strokePath()
        // Highlight.
        ctx.setFillColor(rgb(0xFFFFFF, 0.25)); ctx.fillEllipse(in: CGRect(x: cx - 200 * s, y: cy - 270 * s, width: 150 * s, height: 70 * s))
    }
    ctx.restoreGState()
    if !silhouette {
        ctx.addPath(helmet); ctx.setStrokeColor(rgb(0x1E2226)); ctx.setLineWidth(10 * s); ctx.strokePath()
        // Rivets along the rim.
        ctx.setFillColor(rgb(0x2B3035))
        for x in stride(from: CGFloat(-230), through: 230, by: 46) {
            ctx.fillEllipse(in: CGRect(x: cx + x * s - 7 * s, y: cy + 20 * s, width: 14 * s, height: 14 * s))
        }
    }
    // Visor: a dark horizontal slit with glowing eyes.
    let visor = CGPath(roundedRect: CGRect(x: cx - 215 * s, y: cy - 95 * s, width: 430 * s, height: 70 * s),
                       cornerWidth: 26 * s, cornerHeight: 26 * s, transform: nil)
    ctx.addPath(visor); ctx.setFillColor(rgb(0x050304)); ctx.fillPath()
    for side: CGFloat in [-1, 1] {
        let eye = CGRect(x: cx + side * 105 * s - 52 * s, y: cy - 82 * s, width: 104 * s, height: 44 * s)
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: 24 * s, color: rgb(0xFFE14D, 0.9))
        ctx.setFillColor(rgb(0xFFE14D)); ctx.fillEllipse(in: eye)
        ctx.restoreGState()
        if !silhouette {
            ctx.setFillColor(rgb(0x120808))
            ctx.fillEllipse(in: CGRect(x: eye.midX - 9 * s, y: eye.minY + 3 * s, width: 18 * s, height: eye.height - 6 * s))
        }
    }
}

// MARK: - Icon (1024 px, macOS rounded-square style with margin)

let icon = canvas(1024, 1024) { ctx in
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: 14), blur: 28, color: rgb(0x000000, 0.45))
    ctx.addPath(shape); ctx.setFillColor(rgb(0x1A0508)); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(shape); ctx.clip()
    linear(ctx, [rgb(0x24060C), rgb(0x6E1015), rgb(0xD2451F)], from: CGPoint(x: 512, y: 100), to: CGPoint(x: 512, y: 924))
    radial(ctx, [rgb(0xFFB347, 0.95), rgb(0xFF6A2B, 0.5), rgb(0xFF6A2B, 0)], center: CGPoint(x: 512, y: 640), radius: 360)
    // Faint horizon glow behind the head.
    radial(ctx, [rgb(0xFFD27A, 0.35), rgb(0xFFD27A, 0)], center: CGPoint(x: 512, y: 860), radius: 420)
    panther(ctx, cx: 512, cy: 560, s: 1.0, silhouette: false)
    ctx.restoreGState()
}
save(icon, "icon_1024.png")

// MARK: - Banner (homage to the 1997 trainer banner layout, all original)

func banner(scale k: CGFloat) -> CGImage {
    let w = 900 * k, h = 120 * k
    return canvas(Int(w), Int(h)) { ctx in
        linear(ctx, [rgb(0x050203), rgb(0x2A0709), rgb(0x050203)], from: CGPoint(x: 0, y: 0), to: CGPoint(x: w, y: 0))
        // Sunset on the left.
        radial(ctx, [rgb(0xFFB347), rgb(0xE0521F, 0.8), rgb(0x7A1414, 0.0)], center: CGPoint(x: 150 * k, y: 92 * k), radius: 150 * k)
        // Ground along the whole banner, fading into the dark on the right.
        ctx.saveGState()
        ctx.clip(to: CGRect(x: 0, y: 100 * k, width: w, height: 20 * k))
        linear(ctx, [rgb(0x050203), rgb(0x050203), rgb(0x050203, 0)], from: CGPoint(x: 0, y: 0), to: CGPoint(x: w, y: 0))
        ctx.restoreGState()
        // A faint gothic tower and the panther silhouette.
        ctx.setFillColor(rgb(0x050203))
        ctx.fill(CGRect(x: 40 * k, y: 52 * k, width: 16 * k, height: 50 * k))
        let roof = CGMutablePath(); roof.move(to: CGPoint(x: 36 * k, y: 52 * k)); roof.addLine(to: CGPoint(x: 48 * k, y: 30 * k)); roof.addLine(to: CGPoint(x: 60 * k, y: 52 * k)); roof.closeSubpath()
        ctx.addPath(roof); ctx.fillPath()
        panther(ctx, cx: 180 * k, cy: 72 * k, s: 0.17 * k, silhouette: true)

        func text(_ s: String, size: CGFloat, y: CGFloat, color: NSColor, glow: NSColor) {
            let font = NSFont(name: "Copperplate-Bold", size: size * k) ?? NSFont.boldSystemFont(ofSize: size * k)
            let shadow = NSShadow(); shadow.shadowColor = glow; shadow.shadowBlurRadius = 8 * k; shadow.shadowOffset = .zero
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .shadow: shadow,
                                                        .strokeColor: NSColor(calibratedRed: 0.15, green: 0, blue: 0, alpha: 1), .strokeWidth: -2.0]
            let str = NSAttributedString(string: s, attributes: attrs)
            let size = str.size()
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
            str.draw(at: CGPoint(x: 600 * k - size.width / 2, y: y * k))
            NSGraphicsContext.restoreGraphicsState()
        }
        text("PanterraRosa's", size: 40, y: 6, color: NSColor(calibratedRed: 0.86, green: 0.12, blue: 0.16, alpha: 1),
             glow: NSColor(calibratedRed: 1, green: 0.3, blue: 0.4, alpha: 0.9))
        text("ULTIMATE", size: 17, y: 56, color: NSColor(calibratedRed: 0.93, green: 0.55, blue: 0.62, alpha: 1), glow: .black)
        text("— Game Trainer —", size: 20, y: 80, color: NSColor(calibratedRed: 0.9, green: 0.3, blue: 0.35, alpha: 1), glow: .black)
    }
}
save(banner(scale: 1), "banner.png")
save(banner(scale: 2), "banner@2x.png")
