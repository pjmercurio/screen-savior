import Cocoa

/// The built-in objects. Each is drawn in code (no image files), most in a
/// few color variants so a field of them isn't all identical.
enum FlyingObjectsKind: String, CaseIterable {
    case stars
    case bubbles
    case balloons
    case leaves

    var title: String {
        switch self {
        case .stars: return "Stars"
        case .bubbles: return "Bubbles"
        case .balloons: return "Balloons"
        case .leaves: return "Leaves"
        }
    }

    /// Every variant of this object, as square images.
    func images(size: Int = FlyingObjectsArt.cellSize) -> [CGImage] {
        FlyingObjectsArt.variants(of: self).compactMap { FlyingObjectsArt.render(size: size, draw: $0) }
    }

    /// Every variant, each with the picture it bursts into if it pops
    /// (bubbles do, just before they'd reach the camera).
    func sprites(size: Int = FlyingObjectsArt.cellSize) -> [FlyingObjectsSprite] {
        let bursts = FlyingObjectsArt.bursts(of: self).map { FlyingObjectsArt.render(size: size, draw: $0) }
        return images(size: size).enumerated().map { i, image in
            FlyingObjectsSprite(image: image, burst: i < bursts.count ? bursts[i] : nil)
        }
    }
}

/// Core Graphics drawings of the built-in objects. Every drawing works in a
/// unit square (0…1 both ways, y up) and leaves a little margin around the
/// edge so mipmapped copies don't bleed into each other in the atlas.
enum FlyingObjectsArt {

    static let cellSize = 256

    typealias Drawing = (CGContext) -> Void

    static func render(size: Int, draw: Drawing) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.scaleBy(x: CGFloat(size), y: CGFloat(size))
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        draw(ctx)
        return ctx.makeImage()
    }

    static func variants(of kind: FlyingObjectsKind) -> [Drawing] {
        switch kind {
        case .stars:
            return [{ star($0) }]
        case .bubbles:
            return bubbleTints.map { color in { bubble($0, tint: color) } }
        case .balloons:
            return [rgb(0.92, 0.15, 0.18), rgb(0.15, 0.5, 0.95), rgb(1.0, 0.8, 0.12), rgb(0.2, 0.75, 0.35),
                    rgb(0.65, 0.3, 0.9), rgb(1.0, 0.5, 0.15)]
                .map { color in { balloon($0, color: color) } }
        case .leaves:
            return [rgb(0.85, 0.25, 0.08), rgb(0.95, 0.55, 0.1), rgb(0.9, 0.75, 0.15), rgb(0.65, 0.1, 0.08),
                    rgb(0.4, 0.62, 0.18)]
                .enumerated().map { i, color in { leaf($0, color: color, angle: [35, -20, 60, -50, 10][i]) } }
        }
    }

    /// What each variant bursts into when it pops, in the same order as
    /// `variants(of:)`; empty for objects that don't pop.
    static func bursts(of kind: FlyingObjectsKind) -> [Drawing] {
        switch kind {
        case .bubbles:
            return bubbleTints.map { tint in { bubbleBurst($0, tint: tint) } }
        default:
            return []
        }
    }

    private static let bubbleTints = [rgb(0.5, 0.85, 1.0), rgb(1.0, 0.6, 0.9), rgb(0.7, 0.65, 1.0), rgb(0.6, 1.0, 0.8)]

    // MARK: Drawings

    /// A plain white point of light, like a classic starfield's. It's drawn
    /// small in its cell, so even the nearest stars stay little dots.
    private static func star(_ ctx: CGContext) {
        radialFill(ctx, center: CGPoint(x: 0.5, y: 0.5), radius: 0.07,
                   colors: [CGColor(gray: 1, alpha: 1), CGColor(gray: 1, alpha: 1), CGColor(gray: 1, alpha: 0)],
                   locations: [0, 0.55, 1])
    }

    private static func bubble(_ ctx: CGContext, tint: CGColor) {
        let circle = CGPath(ellipseIn: CGRect(x: 0.1, y: 0.1, width: 0.8, height: 0.8), transform: nil)
        fill(ctx, path: circle) {
            radialFill(ctx, center: CGPoint(x: 0.5, y: 0.5), radius: 0.4,
                       colors: [CGColor(gray: 1, alpha: 0.03), tint.withAlpha(0.12), tint.withAlpha(0.55)],
                       locations: [0, 0.75, 1])
        }
        ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.45))
        ctx.setLineWidth(0.012)
        ctx.addPath(circle)
        ctx.strokePath()
        // A curved window reflection and a small one opposite.
        ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.8))
        ctx.setLineWidth(0.045)
        ctx.addArc(center: CGPoint(x: 0.5, y: 0.5), radius: 0.3, startAngle: .pi * 0.6, endAngle: .pi * 0.85, clockwise: false)
        ctx.strokePath()
        ellipse(ctx, center: CGPoint(x: 0.68, y: 0.3), size: CGSize(width: 0.06, height: 0.06), angle: 0,
                color: CGColor(gray: 1, alpha: 0.4))
    }

    /// A popped bubble: the film torn into curling scraps of rim with a
    /// spray of droplets just outside it. The renderer grows and fades it.
    private static func bubbleBurst(_ ctx: CGContext, tint: CGColor) {
        let center = CGPoint(x: 0.5, y: 0.5)
        let scraps = 9
        for i in 0..<scraps {
            let start = CGFloat(i) / CGFloat(scraps) * 2 * .pi + 0.25 * sin(CGFloat(i) * 2.3)
            let length = 0.22 + 0.12 * (0.5 + 0.5 * sin(CGFloat(i) * 1.7))
            let radius = 0.37 + 0.03 * sin(CGFloat(i) * 3.1)
            ctx.setStrokeColor(i % 3 == 0 ? CGColor(gray: 1, alpha: 0.8) : tint.withAlpha(0.8))
            ctx.setLineWidth(0.018)
            ctx.addArc(center: center, radius: radius, startAngle: start, endAngle: start + length, clockwise: false)
            ctx.strokePath()
        }
        // Droplets, spread round by the golden angle.
        for i in 0..<16 {
            let angle = CGFloat(i) * 2.39996
            let r = 0.42 + 0.06 * (0.5 + 0.5 * sin(CGFloat(i) * 5.3))
            let d = 0.016 + 0.012 * (0.5 + 0.5 * cos(CGFloat(i) * 2.1))
            ellipse(ctx, center: CGPoint(x: center.x + r * cos(angle), y: center.y + r * sin(angle)),
                    size: CGSize(width: d, height: d), angle: 0,
                    color: i % 2 == 0 ? CGColor(gray: 1, alpha: 0.85) : mix(tint, white: 0.4).withAlpha(0.85))
        }
    }

    private static func balloon(_ ctx: CGContext, color: CGColor) {
        ctx.setStrokeColor(CGColor(gray: 0.85, alpha: 0.9))
        ctx.setLineWidth(0.01)
        ctx.move(to: CGPoint(x: 0.5, y: 0.22))
        ctx.addCurve(to: CGPoint(x: 0.47, y: 0.03), control1: CGPoint(x: 0.55, y: 0.15), control2: CGPoint(x: 0.43, y: 0.1))
        ctx.strokePath()

        let knot = CGMutablePath()
        knot.addLines(between: [CGPoint(x: 0.46, y: 0.21), CGPoint(x: 0.54, y: 0.21), CGPoint(x: 0.5, y: 0.28)])
        knot.closeSubpath()
        ctx.addPath(knot)
        ctx.setFillColor(mix(color, black: 0.2))
        ctx.fillPath()

        let body = CGMutablePath()
        body.move(to: CGPoint(x: 0.5, y: 0.92))
        body.addCurve(to: CGPoint(x: 0.78, y: 0.61), control1: CGPoint(x: 0.67, y: 0.92), control2: CGPoint(x: 0.78, y: 0.78))
        body.addCurve(to: CGPoint(x: 0.5, y: 0.26), control1: CGPoint(x: 0.78, y: 0.42), control2: CGPoint(x: 0.6, y: 0.29))
        body.addCurve(to: CGPoint(x: 0.22, y: 0.61), control1: CGPoint(x: 0.4, y: 0.29), control2: CGPoint(x: 0.22, y: 0.42))
        body.addCurve(to: CGPoint(x: 0.5, y: 0.92), control1: CGPoint(x: 0.22, y: 0.78), control2: CGPoint(x: 0.33, y: 0.92))
        body.closeSubpath()
        fill(ctx, path: body) {
            radialFill(ctx, center: CGPoint(x: 0.4, y: 0.72), radius: 0.55,
                       colors: [mix(color, white: 0.55), color, mix(color, black: 0.4)], locations: [0, 0.4, 1])
        }
        ellipse(ctx, center: CGPoint(x: 0.36, y: 0.72), size: CGSize(width: 0.07, height: 0.14), angle: 25,
                color: CGColor(gray: 1, alpha: 0.55))
    }

    private static func leaf(_ ctx: CGContext, color: CGColor, angle: CGFloat) {
        ctx.saveGState()
        ctx.translateBy(x: 0.5, y: 0.5)
        ctx.rotate(by: angle * .pi / 180)
        ctx.translateBy(x: -0.5, y: -0.5)

        let body = CGMutablePath()
        body.move(to: CGPoint(x: 0.5, y: 0.16))
        body.addCurve(to: CGPoint(x: 0.5, y: 0.93), control1: CGPoint(x: 0.86, y: 0.3), control2: CGPoint(x: 0.76, y: 0.76))
        body.addCurve(to: CGPoint(x: 0.5, y: 0.16), control1: CGPoint(x: 0.24, y: 0.76), control2: CGPoint(x: 0.14, y: 0.3))
        body.closeSubpath()

        let vein = mix(color, black: 0.35)
        ctx.setStrokeColor(vein)
        ctx.setLineWidth(0.025)
        ctx.move(to: CGPoint(x: 0.5, y: 0.06))
        ctx.addLine(to: CGPoint(x: 0.5, y: 0.2))
        ctx.strokePath()

        fill(ctx, path: body) {
            radialFill(ctx, center: CGPoint(x: 0.42, y: 0.6), radius: 0.5,
                       colors: [mix(color, white: 0.3), color, mix(color, black: 0.3)], locations: [0, 0.55, 1])
            ctx.setStrokeColor(vein.withAlpha(0.7))
            ctx.setLineWidth(0.014)
            ctx.move(to: CGPoint(x: 0.5, y: 0.16))
            ctx.addLine(to: CGPoint(x: 0.5, y: 0.9))
            for y in stride(from: 0.3, through: 0.75, by: 0.11) {
                ctx.move(to: CGPoint(x: 0.5, y: y))
                ctx.addLine(to: CGPoint(x: 0.68, y: y + 0.1))
                ctx.move(to: CGPoint(x: 0.5, y: y))
                ctx.addLine(to: CGPoint(x: 0.32, y: y + 0.1))
            }
            ctx.strokePath()
        }
        ctx.restoreGState()
    }

    // MARK: Helpers

    static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGColor {
        CGColor(srgbRed: r, green: g, blue: b, alpha: 1)
    }

    private static func mix(_ color: CGColor, white amount: CGFloat) -> CGColor {
        blend(color, CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1), amount)
    }

    private static func mix(_ color: CGColor, black amount: CGFloat) -> CGColor {
        blend(color, CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1), amount)
    }

    private static func blend(_ a: CGColor, _ b: CGColor, _ t: CGFloat) -> CGColor {
        let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
        let ca = a.converted(to: srgb, intent: .defaultIntent, options: nil)?.components ?? [0, 0, 0, 1]
        let cb = b.converted(to: srgb, intent: .defaultIntent, options: nil)?.components ?? [0, 0, 0, 1]
        return CGColor(srgbRed: ca[0] + (cb[0] - ca[0]) * t, green: ca[1] + (cb[1] - ca[1]) * t,
                       blue: ca[2] + (cb[2] - ca[2]) * t, alpha: a.alpha)
    }

    private static func fill(_ ctx: CGContext, path: CGPath, _ paint: () -> Void) {
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        paint()
        ctx.restoreGState()
    }

    private static func radialFill(_ ctx: CGContext, center: CGPoint, radius: CGFloat, colors: [CGColor], locations: [CGFloat]) {
        guard let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                                        colors: colors as CFArray, locations: locations) else { return }
        ctx.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius,
                               options: [.drawsAfterEndLocation])
    }

    private static func ellipse(_ ctx: CGContext, center: CGPoint, size: CGSize, angle: CGFloat, color: CGColor) {
        ctx.saveGState()
        ctx.translateBy(x: center.x, y: center.y)
        ctx.rotate(by: angle * .pi / 180)
        ctx.setFillColor(color)
        ctx.fillEllipse(in: CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height))
        ctx.restoreGState()
    }
}

private extension CGColor {
    func withAlpha(_ alpha: CGFloat) -> CGColor { copy(alpha: alpha) ?? self }
}
