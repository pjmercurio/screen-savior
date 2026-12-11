import Cocoa

/// The built-in objects. Each is drawn in code (no image files), in a few
/// color variants so a field of them isn't all identical.
enum FlyingObjectsKind: String, CaseIterable {
    case stars
    case apples
    case hearts
    case bubbles
    case balloons
    case leaves
    case paperPlanes
    case donuts

    var title: String {
        switch self {
        case .stars: return "Stars"
        case .apples: return "Apples"
        case .hearts: return "Hearts"
        case .bubbles: return "Bubbles"
        case .balloons: return "Balloons"
        case .leaves: return "Leaves"
        case .paperPlanes: return "Paper Planes"
        case .donuts: return "Donuts"
        }
    }

    /// Every variant of this object, as square images.
    func images(size: Int = FlyingObjectsArt.cellSize) -> [CGImage] {
        FlyingObjectsArt.variants(of: self).compactMap { FlyingObjectsArt.render(size: size, draw: $0) }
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
            return [rgb(1.0, 0.86, 0.35), rgb(0.95, 0.95, 1.0), rgb(0.62, 0.8, 1.0), rgb(1.0, 0.7, 0.45)]
                .map { color in { star($0, color: color) } }
        case .apples:
            return [rgb(0.86, 0.1, 0.12), rgb(0.55, 0.82, 0.2), rgb(0.95, 0.78, 0.2), rgb(0.72, 0.08, 0.16)]
                .map { color in { apple($0, color: color) } }
        case .hearts:
            return [rgb(0.92, 0.12, 0.22), rgb(1.0, 0.45, 0.65), rgb(0.7, 0.35, 0.95)]
                .map { color in { heart($0, color: color) } }
        case .bubbles:
            return [rgb(0.5, 0.85, 1.0), rgb(1.0, 0.6, 0.9), rgb(0.7, 0.65, 1.0), rgb(0.6, 1.0, 0.8)]
                .map { color in { bubble($0, tint: color) } }
        case .balloons:
            return [rgb(0.92, 0.15, 0.18), rgb(0.15, 0.5, 0.95), rgb(1.0, 0.8, 0.12), rgb(0.2, 0.75, 0.35),
                    rgb(0.65, 0.3, 0.9), rgb(1.0, 0.5, 0.15)]
                .map { color in { balloon($0, color: color) } }
        case .leaves:
            return [rgb(0.85, 0.25, 0.08), rgb(0.95, 0.55, 0.1), rgb(0.9, 0.75, 0.15), rgb(0.65, 0.1, 0.08),
                    rgb(0.4, 0.62, 0.18)]
                .enumerated().map { i, color in { leaf($0, color: color, angle: [35, -20, 60, -50, 10][i]) } }
        case .paperPlanes:
            return [rgb(0.97, 0.97, 0.95), rgb(0.75, 0.87, 1.0), rgb(1.0, 0.93, 0.65)]
                .map { color in { paperPlane($0, color: color) } }
        case .donuts:
            return [rgb(1.0, 0.55, 0.72), rgb(0.42, 0.24, 0.14), rgb(0.97, 0.95, 0.9), rgb(0.55, 0.85, 1.0)]
                .enumerated().map { i, color in { donut($0, icing: color, seed: UInt64(i + 1)) } }
        }
    }

    // MARK: Drawings

    private static func star(_ ctx: CGContext, color: CGColor) {
        // Soft glow behind.
        radialFill(ctx, center: CGPoint(x: 0.5, y: 0.5), radius: 0.48,
                   colors: [color.withAlpha(0.55), color.withAlpha(0)], locations: [0, 1])
        let path = CGMutablePath()
        for i in 0..<10 {
            let angle = CGFloat.pi / 2 + CGFloat(i) * .pi / 5
            let r: CGFloat = i % 2 == 0 ? 0.4 : 0.17
            let p = CGPoint(x: 0.5 + r * cos(angle), y: 0.5 + r * sin(angle))
            i == 0 ? path.move(to: p) : path.addLine(to: p)
        }
        path.closeSubpath()
        // A stroke in the same color rounds the points off.
        ctx.addPath(path)
        ctx.setStrokeColor(mix(color, black: 0.1))
        ctx.setLineWidth(0.035)
        ctx.strokePath()
        fill(ctx, path: path) {
            radialFill(ctx, center: CGPoint(x: 0.45, y: 0.58), radius: 0.4,
                       colors: [mix(color, white: 0.85), color, mix(color, black: 0.1)], locations: [0, 0.55, 1])
        }
    }

    private static func apple(_ ctx: CGContext, color: CGColor) {
        let body = CGMutablePath()
        body.move(to: CGPoint(x: 0.5, y: 0.72))
        body.addCurve(to: CGPoint(x: 0.88, y: 0.52), control1: CGPoint(x: 0.62, y: 0.8), control2: CGPoint(x: 0.88, y: 0.78))
        body.addCurve(to: CGPoint(x: 0.62, y: 0.1), control1: CGPoint(x: 0.88, y: 0.28), control2: CGPoint(x: 0.74, y: 0.1))
        body.addCurve(to: CGPoint(x: 0.5, y: 0.14), control1: CGPoint(x: 0.57, y: 0.1), control2: CGPoint(x: 0.54, y: 0.13))
        body.addCurve(to: CGPoint(x: 0.38, y: 0.1), control1: CGPoint(x: 0.46, y: 0.13), control2: CGPoint(x: 0.43, y: 0.1))
        body.addCurve(to: CGPoint(x: 0.12, y: 0.52), control1: CGPoint(x: 0.26, y: 0.1), control2: CGPoint(x: 0.12, y: 0.28))
        body.addCurve(to: CGPoint(x: 0.5, y: 0.72), control1: CGPoint(x: 0.12, y: 0.78), control2: CGPoint(x: 0.38, y: 0.8))
        body.closeSubpath()

        // Stem and leaf first, so the body overlaps the stem's foot.
        ctx.setStrokeColor(rgb(0.4, 0.25, 0.12))
        ctx.setLineWidth(0.035)
        ctx.move(to: CGPoint(x: 0.5, y: 0.66))
        ctx.addQuadCurve(to: CGPoint(x: 0.55, y: 0.9), control: CGPoint(x: 0.5, y: 0.82))
        ctx.strokePath()
        ellipse(ctx, center: CGPoint(x: 0.66, y: 0.84), size: CGSize(width: 0.2, height: 0.09), angle: 25,
                color: rgb(0.3, 0.65, 0.2))

        fill(ctx, path: body) {
            radialFill(ctx, center: CGPoint(x: 0.36, y: 0.58), radius: 0.6,
                       colors: [mix(color, white: 0.45), color, mix(color, black: 0.45)], locations: [0, 0.45, 1])
        }
        ellipse(ctx, center: CGPoint(x: 0.3, y: 0.5), size: CGSize(width: 0.07, height: 0.16), angle: 20,
                color: CGColor(gray: 1, alpha: 0.35))
    }

    private static func heart(_ ctx: CGContext, color: CGColor) {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 0.5, y: 0.13))
        path.addCurve(to: CGPoint(x: 0.08, y: 0.58), control1: CGPoint(x: 0.32, y: 0.3), control2: CGPoint(x: 0.08, y: 0.42))
        path.addCurve(to: CGPoint(x: 0.29, y: 0.85), control1: CGPoint(x: 0.08, y: 0.75), control2: CGPoint(x: 0.18, y: 0.85))
        path.addCurve(to: CGPoint(x: 0.5, y: 0.7), control1: CGPoint(x: 0.4, y: 0.85), control2: CGPoint(x: 0.48, y: 0.77))
        path.addCurve(to: CGPoint(x: 0.71, y: 0.85), control1: CGPoint(x: 0.52, y: 0.77), control2: CGPoint(x: 0.6, y: 0.85))
        path.addCurve(to: CGPoint(x: 0.92, y: 0.58), control1: CGPoint(x: 0.82, y: 0.85), control2: CGPoint(x: 0.92, y: 0.75))
        path.addCurve(to: CGPoint(x: 0.5, y: 0.13), control1: CGPoint(x: 0.92, y: 0.42), control2: CGPoint(x: 0.68, y: 0.3))
        path.closeSubpath()
        fill(ctx, path: path) {
            radialFill(ctx, center: CGPoint(x: 0.34, y: 0.66), radius: 0.65,
                       colors: [mix(color, white: 0.5), color, mix(color, black: 0.35)], locations: [0, 0.4, 1])
        }
        ellipse(ctx, center: CGPoint(x: 0.27, y: 0.67), size: CGSize(width: 0.12, height: 0.07), angle: -35,
                color: CGColor(gray: 1, alpha: 0.45))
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

    private static func paperPlane(_ ctx: CGContext, color: CGColor) {
        let nose = CGPoint(x: 0.5, y: 0.92)
        let left = CGPoint(x: 0.12, y: 0.16), right = CGPoint(x: 0.88, y: 0.16)
        let tail = CGPoint(x: 0.5, y: 0.3)

        let leftWing = CGMutablePath()
        leftWing.addLines(between: [nose, left, tail])
        leftWing.closeSubpath()
        ctx.addPath(leftWing)
        ctx.setFillColor(color)
        ctx.fillPath()

        let rightWing = CGMutablePath()
        rightWing.addLines(between: [nose, tail, right])
        rightWing.closeSubpath()
        ctx.addPath(rightWing)
        ctx.setFillColor(mix(color, black: 0.18))
        ctx.fillPath()

        // The keel, folded down beneath the centre line.
        let keel = CGMutablePath()
        keel.addLines(between: [nose, CGPoint(x: 0.47, y: 0.12), CGPoint(x: 0.53, y: 0.12)])
        keel.closeSubpath()
        ctx.addPath(keel)
        ctx.setFillColor(mix(color, black: 0.35))
        ctx.fillPath()

        ctx.setStrokeColor(mix(color, black: 0.45))
        ctx.setLineWidth(0.008)
        ctx.addLines(between: [nose, tail])
        ctx.strokePath()
    }

    private static func donut(_ ctx: CGContext, icing: CGColor, seed: UInt64) {
        let center = CGPoint(x: 0.5, y: 0.5)
        let hole = CGPath(ellipseIn: CGRect(x: 0.39, y: 0.39, width: 0.22, height: 0.22), transform: nil)

        let ring = CGMutablePath()
        ring.addEllipse(in: CGRect(x: 0.1, y: 0.1, width: 0.8, height: 0.8))
        ring.addPath(hole)
        ctx.saveGState()
        ctx.addPath(ring)
        ctx.clip(using: .evenOdd)
        radialFill(ctx, center: CGPoint(x: 0.42, y: 0.58), radius: 0.5,
                   colors: [rgb(0.95, 0.75, 0.45), rgb(0.82, 0.55, 0.28), rgb(0.55, 0.32, 0.14)], locations: [0, 0.6, 1])
        ctx.restoreGState()

        // Icing: a wavy ring a little inside the dough.
        let icingPath = CGMutablePath()
        let lobes = 9
        for i in 0...72 {
            let a = CGFloat(i) / 72 * 2 * .pi
            let r = 0.34 + 0.025 * sin(a * CGFloat(lobes) + CGFloat(seed))
            let p = CGPoint(x: center.x + r * cos(a), y: center.y + r * sin(a))
            i == 0 ? icingPath.move(to: p) : icingPath.addLine(to: p)
        }
        icingPath.closeSubpath()
        let innerIcing = CGPath(ellipseIn: CGRect(x: 0.36, y: 0.36, width: 0.28, height: 0.28), transform: nil)
        icingPath.addPath(innerIcing)
        ctx.saveGState()
        ctx.addPath(icingPath)
        ctx.clip(using: .evenOdd)
        radialFill(ctx, center: CGPoint(x: 0.4, y: 0.62), radius: 0.45,
                   colors: [mix(icing, white: 0.4), icing, mix(icing, black: 0.2)], locations: [0, 0.5, 1])

        // Sprinkles.
        var rng = SeededRandom(seed: seed)
        let sprinkleColors = [rgb(1, 0.2, 0.3), rgb(0.2, 0.6, 1), rgb(1, 0.85, 0.2), rgb(0.3, 0.85, 0.4), rgb(1, 1, 1)]
        ctx.setLineWidth(0.02)
        for _ in 0..<34 {
            let a = rng.next() * 2 * .pi
            let r = 0.2 + rng.next() * 0.12
            let p = CGPoint(x: center.x + r * cos(a), y: center.y + r * sin(a))
            let t = rng.next() * .pi
            ctx.setStrokeColor(sprinkleColors[Int(rng.next() * CGFloat(sprinkleColors.count)) % sprinkleColors.count])
            ctx.move(to: CGPoint(x: p.x - 0.018 * cos(t), y: p.y - 0.018 * sin(t)))
            ctx.addLine(to: CGPoint(x: p.x + 0.018 * cos(t), y: p.y + 0.018 * sin(t)))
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

/// A small repeatable random source, so each donut's sprinkles come out
/// the same every time.
private struct SeededRandom {
    private var state: UInt64
    init(seed: UInt64) { state = seed &* 0x9E3779B97F4A7C15 | 1 }
    mutating func next() -> CGFloat {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return CGFloat(state >> 11) / CGFloat(1 << 53)
    }
}
