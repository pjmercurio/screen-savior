import CoreGraphics
import Foundation

/// The maze's textures, all drawn in code with Core Graphics: brick, stone
/// and hedge walls (each tiles side to side across one cell of wall), floor
/// tiles, a plaster ceiling and the smiley's face (a sphere map).
enum MazeArt {

    static func wall(_ style: MazeSettings.WallStyle) -> CGImage? {
        switch style {
        case .brick: return brick()
        case .stone: return stone()
        case .hedge: return hedge()
        }
    }

    // MARK: Walls

    private static func brick() -> CGImage? {
        draw(width: 512, height: 512, seed: 11) { ctx, rng in
            fill(ctx, CGRect(x: 0, y: 0, width: 512, height: 512), rgb(0.7, 0.67, 0.62))
            speckle(ctx, rng: &rng, count: 2500, size: 2, rect: CGRect(x: 0, y: 0, width: 512, height: 512), alpha: 0.12)
            let rows = 6, perRow = 3
            let rowHeight = 512.0 / CGFloat(rows), brickWidth = 512.0 / CGFloat(perRow)
            let mortar: CGFloat = 5
            for row in 0..<rows {
                let offset = row % 2 == 0 ? 0 : brickWidth / 2
                for i in 0...perRow {
                    let shade = CGFloat(rng.next()) * 0.18 - 0.09
                    let hue = CGFloat(rng.next()) * 0.06
                    let color = rgb(0.56 + shade + hue, 0.24 + shade * 0.7, 0.16 + shade * 0.5)
                    let rect = CGRect(x: CGFloat(i) * brickWidth - offset + mortar / 2, y: CGFloat(row) * rowHeight + mortar / 2,
                                      width: brickWidth - mortar, height: rowHeight - mortar)
                    for dx in [-512.0, 0, 512.0] {
                        brickFace(ctx, rect.offsetBy(dx: dx, dy: 0), color: color, rng: &rng)
                    }
                }
            }
        }
    }

    private static func brickFace(_ ctx: CGContext, _ rect: CGRect, color: CGColor, rng: inout MazeRandom) {
        let path = CGPath(roundedRect: rect, cornerWidth: 3, cornerHeight: 3, transform: nil)
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        fill(ctx, rect, color)
        speckle(ctx, rng: &rng, count: 220, size: 3, rect: rect, alpha: 0.18)
        // Lit from above: a lighter top edge, a darker bottom one.
        fill(ctx, CGRect(x: rect.minX, y: rect.maxY - 4, width: rect.width, height: 4), CGColor(gray: 1, alpha: 0.12))
        fill(ctx, CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: 5), CGColor(gray: 0, alpha: 0.18))
        ctx.restoreGState()
    }

    private static func stone() -> CGImage? {
        draw(width: 512, height: 512, seed: 23) { ctx, rng in
            fill(ctx, CGRect(x: 0, y: 0, width: 512, height: 512), rgb(0.22, 0.21, 0.2))
            let rows = 4
            let rowHeight = 512.0 / CGFloat(rows)
            for row in 0..<rows {
                // Stones of random widths that fill the row exactly, so it tiles.
                let start = -CGFloat(rng.next()) * 120
                var x = start
                while x < start + 511 {
                    var width = 90 + CGFloat(rng.next()) * 130
                    if start + 512 - (x + width) < 70 { width = start + 512 - x }
                    let rect = CGRect(x: x + 4, y: CGFloat(row) * rowHeight + 4, width: width - 8, height: rowHeight - 8)
                    let g = 0.45 + CGFloat(rng.next()) * 0.2
                    let color = rgb(g, g * 0.98, g * 0.93)
                    for dx in [-512.0, 0, 512.0] {
                        let r = rect.offsetBy(dx: dx, dy: 0)
                        ctx.saveGState()
                        ctx.addPath(CGPath(roundedRect: r, cornerWidth: 14, cornerHeight: 14, transform: nil))
                        ctx.clip()
                        fill(ctx, r, color)
                        fill(ctx, CGRect(x: r.minX, y: r.maxY - 6, width: r.width, height: 6), CGColor(gray: 1, alpha: 0.1))
                        fill(ctx, CGRect(x: r.minX, y: r.minY, width: r.width, height: 8), CGColor(gray: 0, alpha: 0.2))
                        ctx.restoreGState()
                    }
                    x += width
                }
            }
            speckle(ctx, rng: &rng, count: 5000, size: 2.5, rect: CGRect(x: 0, y: 0, width: 512, height: 512), alpha: 0.1)
        }
    }

    private static func hedge() -> CGImage? {
        draw(width: 512, height: 512, seed: 37) { ctx, rng in
            fill(ctx, CGRect(x: 0, y: 0, width: 512, height: 512), rgb(0.06, 0.16, 0.05))
            // Darker leaves first, lighter ones on top, so it reads as depth.
            for layer in 0..<3 {
                for _ in 0..<2200 {
                    let x = CGFloat(rng.next()) * 512, y = CGFloat(rng.next()) * 512
                    let g = 0.2 + CGFloat(layer) * 0.12 + CGFloat(rng.next()) * 0.12
                    let color = rgb(g * 0.45, g, g * 0.3)
                    let angle = CGFloat(rng.next()) * .pi
                    let length = 9 + CGFloat(rng.next()) * 7
                    for dx in [-512.0, 0, 512.0] {
                        for dy in [-512.0, 0, 512.0] where abs(x + dx - 256) < 280 && abs(y + dy - 256) < 280 {
                            ctx.saveGState()
                            ctx.translateBy(x: x + dx, y: y + dy)
                            ctx.rotate(by: angle)
                            ctx.setFillColor(color)
                            ctx.fillEllipse(in: CGRect(x: -length / 2, y: -length / 4.5, width: length, height: length / 2.25))
                            ctx.restoreGState()
                        }
                    }
                }
            }
        }
    }

    // MARK: Floor, ceiling, smiley

    /// One cell of floor: four stone tiles.
    static func floor() -> CGImage? {
        draw(width: 512, height: 512, seed: 51) { ctx, rng in
            fill(ctx, CGRect(x: 0, y: 0, width: 512, height: 512), rgb(0.2, 0.19, 0.18))
            for ty in 0..<2 {
                for tx in 0..<2 {
                    let g = 0.42 + CGFloat(rng.next()) * 0.1
                    let rect = CGRect(x: CGFloat(tx) * 256 + 4, y: CGFloat(ty) * 256 + 4, width: 248, height: 248)
                    fill(ctx, rect, rgb(g, g * 0.95, g * 0.88))
                    speckle(ctx, rng: &rng, count: 900, size: 3, rect: rect, alpha: 0.12)
                }
            }
        }
    }

    /// One cell of ceiling: plaster, with a faint seam at the edges.
    static func ceiling() -> CGImage? {
        draw(width: 256, height: 256, seed: 63) { ctx, rng in
            fill(ctx, CGRect(x: 0, y: 0, width: 256, height: 256), rgb(0.62, 0.62, 0.6))
            speckle(ctx, rng: &rng, count: 1500, size: 2, rect: CGRect(x: 0, y: 0, width: 256, height: 256), alpha: 0.1)
            ctx.setStrokeColor(CGColor(gray: 0, alpha: 0.25))
            ctx.setLineWidth(3)
            ctx.stroke(CGRect(x: 0, y: 0, width: 256, height: 256))
        }
    }

    /// A yellow sphere map with a face on the front (around u = 0.5).
    static func smiley() -> CGImage? {
        draw(width: 1024, height: 512, seed: 0) { ctx, _ in
            fill(ctx, CGRect(x: 0, y: 0, width: 1024, height: 512), rgb(1.0, 0.82, 0.1))
            let black = CGColor(gray: 0.05, alpha: 1)
            ctx.setFillColor(black)
            for side in [-1.0, 1.0] {
                ctx.fillEllipse(in: CGRect(x: 512 + side * 62 - 20, y: 256 + 40, width: 40, height: 66))
            }
            ctx.setStrokeColor(black)
            ctx.setLineWidth(22)
            ctx.setLineCap(.round)
            ctx.addArc(center: CGPoint(x: 512, y: 266), radius: 118, startAngle: .pi * 1.18, endAngle: .pi * 1.82,
                       clockwise: false)
            ctx.strokePath()
        }
    }

    /// A 1×1 white texture, for plain colored objects.
    static func white() -> CGImage? {
        draw(width: 4, height: 4, seed: 0) { ctx, _ in fill(ctx, CGRect(x: 0, y: 0, width: 4, height: 4), rgb(1, 1, 1)) }
    }

    // MARK: Helpers

    private static func draw(width: Int, height: Int, seed: UInt64, _ body: (CGContext, inout MazeRandom) -> Void) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        var rng = MazeRandom(seed: seed)
        body(ctx, &rng)
        return ctx.makeImage()
    }

    private static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGColor {
        CGColor(srgbRed: max(0, min(1, r)), green: max(0, min(1, g)), blue: max(0, min(1, b)), alpha: 1)
    }

    private static func fill(_ ctx: CGContext, _ rect: CGRect, _ color: CGColor) {
        ctx.setFillColor(color)
        ctx.fill(rect)
    }

    /// Small light and dark flecks, for a weathered surface.
    private static func speckle(_ ctx: CGContext, rng: inout MazeRandom, count: Int, size: CGFloat, rect: CGRect, alpha: CGFloat) {
        for _ in 0..<count {
            let x = rect.minX + CGFloat(rng.next()) * rect.width
            let y = rect.minY + CGFloat(rng.next()) * rect.height
            let s = size * (0.5 + CGFloat(rng.next()))
            ctx.setFillColor(CGColor(gray: rng.next() < 0.5 ? 0 : 1, alpha: alpha * CGFloat(rng.next())))
            ctx.fillEllipse(in: CGRect(x: x, y: y, width: s, height: s))
        }
    }
}

/// A small repeatable random source, so the textures look the same every run.
struct MazeRandom {
    private var state: UInt64
    init(seed: UInt64) { state = seed &* 0x9E3779B97F4A7C15 | 1 }
    mutating func next() -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Double(state >> 11) / Double(1 << 53)
    }
}
