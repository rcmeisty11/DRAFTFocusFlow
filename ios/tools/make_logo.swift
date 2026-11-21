import AppKit
import CoreGraphics

// FocusFlow logo: indigo squircle, white focus ring, a wave that drifts then settles flat (drift → focus).
func draw(size: Int, transparentCorners: Bool, path: String) {
    let s = CGFloat(size), k = s / 1024
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                        bitmapInfo: transparentCorners ? CGImageAlphaInfo.premultipliedLast.rawValue
                                                       : CGImageAlphaInfo.noneSkipLast.rawValue)!
    ctx.translateBy(x: 0, y: s); ctx.scaleBy(x: k, y: -k)   // 1024 design space, y down

    if transparentCorners {
        ctx.addPath(CGPath(roundedRect: CGRect(x: 0, y: 0, width: 1024, height: 1024), cornerWidth: 230, cornerHeight: 230, transform: nil))
        ctx.clip()
    }
    // Background gradient: ffIndigo → deeper violet
    let grad = CGGradient(colorsSpace: cs, colors: [
        CGColor(srgbRed: 0.40, green: 0.36, blue: 0.96, alpha: 1),
        CGColor(srgbRed: 0.310, green: 0.275, blue: 0.898, alpha: 1),
        CGColor(srgbRed: 0.22, green: 0.16, blue: 0.70, alpha: 1)] as CFArray, locations: [0, 0.45, 1])!
    ctx.drawLinearGradient(grad, start: CGPoint(x: 120, y: 0), end: CGPoint(x: 900, y: 1024), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])

    let c = CGPoint(x: 512, y: 512), r: CGFloat = 318
    // Focus ring
    ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
    ctx.setLineWidth(58)
    ctx.addEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
    ctx.strokePath()

    // Flowing "f": the stem rises and curls into the hook; the crossbar is the
    // drift-to-focus wave (wobbly on the left, settling flat on the right).
    let stemX: CGFloat = 478
    let f = CGMutablePath()
    f.move(to: CGPoint(x: stemX - 6, y: 735))
    f.addCurve(to: CGPoint(x: stemX, y: 420), control1: CGPoint(x: stemX + 4, y: 640), control2: CGPoint(x: stemX, y: 520))
    f.addCurve(to: CGPoint(x: 640, y: 318), control1: CGPoint(x: stemX, y: 330), control2: CGPoint(x: 570, y: 280))

    let x0: CGFloat = 310, x1: CGFloat = 660, barY: CGFloat = 505
    f.move(to: CGPoint(x: x0, y: barY))
    for i in 1...400 {
        let t = CGFloat(i) / 400
        let x = x0 + (x1 - x0) * t
        let amp = 62 * pow(max(0, 1 - t / 0.62), 1.2)
        f.addLine(to: CGPoint(x: x, y: barY - amp * sin(t * .pi * 3.0)))
    }
    ctx.setStrokeColor(CGColor(srgbRed: 0.37, green: 0.92, blue: 0.83, alpha: 1))   // light teal
    ctx.setLineWidth(54); ctx.setLineCap(.round); ctx.setLineJoin(.round)
    ctx.addPath(f); ctx.strokePath()

    let img = ctx.makeImage()!
    let rep = NSBitmapImageRep(cgImage: img)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

let out = CommandLine.arguments[1]
draw(size: 1024, transparentCorners: false, path: "\(out)/AppIcon.appiconset/AppIcon-1024.png")
for (scale, px) in [(1, 96), (2, 192), (3, 288)] {
    draw(size: px, transparentCorners: true, path: "\(out)/Logo.imageset/Logo@\(scale)x.png")
}

print("ok")
