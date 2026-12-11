import Foundation
import CoreGraphics
import Metal
import simd

/// Water Tank's own fish, built entirely in code so the tank always has
/// fish: a lofted body, flat fins and a tail, skinned with a side-view
/// painting (projected straight through, so both sides match).
///
/// Model space: nose toward +x, the whole fish within x, y ∈ −0.5…0.5.
/// The skin's u, v are x + 0.5 and 0.5 − y.
enum WaterTankBuiltInFish {

    /// The body's outline and fins, in model units.
    struct Shape {
        /// Half the body's height at its deepest.
        var height: Float = 0.16
        /// Half-height where the tail joins.
        var peduncle: Float = 0.045
        /// Where along the body (0 tail … 1 nose) it's deepest.
        var deepest: Float = 0.55
        /// Thickness as a fraction of height.
        var thickness: Float = 0.45
        /// Dorsal and anal fins: where they run (0 tail … 1 nose), how tall, how far swept back.
        var dorsal: (from: Float, to: Float, height: Float, sweep: Float) = (0.3, 0.8, 0.08, 0.05)
        var anal: (from: Float, to: Float, height: Float, sweep: Float) = (0.25, 0.5, 0.06, 0.04)
        /// Tail fin half-height at its trailing edge; fork > 0 forks it, < 0 rounds it.
        var tailHeight: Float = 0.14
        var fork: Float = 0.04
    }

    /// Where the body ends and the tail fin begins.
    static let tailStart: Float = -0.28

    private struct Kind {
        let name: String
        let shape: Shape
        let motion: WaterTankMeshSpecies.Motion
        let paint: (CGContext, Profile) -> Void
    }

    static func species(renderer: WaterTankMeshFishRenderer) -> [WaterTankFishSpecies] {
        kinds.map { kind in
            WaterTankMeshSpecies(name: kind.name, motion: kind.motion, renderer: renderer) {
                makeModel(kind, renderer: renderer)
            }
        }
    }

    // MARK: The fish

    private static let kinds: [Kind] = [
        Kind(name: "Orange Banded",
             shape: Shape(height: 0.17, peduncle: 0.05, deepest: 0.5, thickness: 0.5,
                          dorsal: (0.3, 0.85, 0.085, 0.03), anal: (0.28, 0.55, 0.07, 0.03),
                          tailHeight: 0.13, fork: -0.05),
             motion: .init(length: 1.0, cruise: 0.9, turnRate: 1.1, beat: 3.0, sway: 0.07),
             paint: { ctx, body in
                 body.fill(ctx, finColor: rgb(0.98, 0.45, 0.08), finEdge: rgb(0.08, 0.05, 0.05)) { ctx in
                     ctx.setFillColor(rgb(0.99, 0.5, 0.1)); ctx.fill(CGRect(x: -0.5, y: -0.5, width: 1, height: 1))
                     for (t, w) in [(0.82, 0.07), (0.5, 0.075), (0.1, 0.05)] as [(Float, Float)] {
                         body.band(ctx, at: t, width: w + 0.03, color: rgb(0.06, 0.04, 0.04))
                         body.band(ctx, at: t, width: w, color: rgb(0.99, 0.99, 0.97))
                     }
                 }
                 body.eye(ctx)
             }),
        Kind(name: "Blue Surgeon",
             shape: Shape(height: 0.21, peduncle: 0.04, deepest: 0.55, thickness: 0.38,
                          dorsal: (0.15, 0.85, 0.05, 0.02), anal: (0.15, 0.6, 0.05, 0.02),
                          tailHeight: 0.16, fork: 0.07),
             motion: .init(length: 1.5, cruise: 0.95, turnRate: 0.9, beat: 2.0, sway: 0.06),
             paint: { ctx, body in
                 body.fill(ctx, finColor: rgb(0.12, 0.25, 0.85), finEdge: rgb(0.02, 0.02, 0.08)) { ctx in
                     ctx.setFillColor(rgb(0.13, 0.32, 0.92)); ctx.fill(CGRect(x: -0.5, y: -0.5, width: 1, height: 1))
                     // A dark sweep from behind the eye back along the upper body.
                     ctx.setFillColor(rgb(0.03, 0.04, 0.12))
                     ctx.beginPath()
                     ctx.move(to: body.point(0.82, 0.62))
                     ctx.addCurve(to: body.point(0.06, 0.55), control1: body.point(0.6, 0.98), control2: body.point(0.25, 0.95))
                     ctx.addCurve(to: body.point(0.45, 0.55), control1: body.point(0.2, 0.45), control2: body.point(0.3, 0.4))
                     ctx.addCurve(to: body.point(0.82, 0.62), control1: body.point(0.6, 0.7), control2: body.point(0.72, 0.55))
                     ctx.fillPath()
                 }
                 // A yellow tail.
                 ctx.setFillColor(rgb(0.98, 0.82, 0.12))
                 ctx.fill(CGRect(x: -0.5, y: -0.5, width: CGFloat(0.5 + tailStart + 0.02), height: 1))
                 body.eye(ctx)
             }),
        Kind(name: "Yellow Disc",
             shape: Shape(height: 0.26, peduncle: 0.045, deepest: 0.55, thickness: 0.3,
                          dorsal: (0.2, 0.8, 0.1, 0.03), anal: (0.2, 0.6, 0.1, 0.03),
                          tailHeight: 0.15, fork: 0.025),
             motion: .init(length: 1.4, cruise: 0.85, turnRate: 0.85, beat: 2.0, sway: 0.06),
             paint: { ctx, body in
                 body.fill(ctx, finColor: rgb(1.0, 0.86, 0.1), finEdge: rgb(0.95, 0.75, 0.05)) { ctx in
                     body.gradient(ctx, top: rgb(1.0, 0.88, 0.15), bottom: rgb(1.0, 0.8, 0.05))
                     // The pale spine by the tail.
                     ctx.setFillColor(rgb(1, 1, 0.92))
                     let p = body.point(0.08, 0.5)
                     ctx.fillEllipse(in: CGRect(x: p.x - 0.012, y: p.y - 0.008, width: 0.03, height: 0.016))
                 }
                 body.eye(ctx)
             }),
        Kind(name: "Striped Angel",
             shape: Shape(height: 0.2, peduncle: 0.04, deepest: 0.55, thickness: 0.28,
                          dorsal: (0.2, 0.72, 0.3, 0.3), anal: (0.2, 0.66, 0.27, 0.27),
                          tailHeight: 0.15, fork: -0.03),
             motion: .init(length: 1.5, cruise: 0.6, turnRate: 0.75, beat: 1.5, sway: 0.045),
             paint: { ctx, body in
                 body.fill(ctx, finColor: rgb(0.82, 0.84, 0.82), finEdge: rgb(0.3, 0.3, 0.3)) { ctx in
                     body.gradient(ctx, top: rgb(0.78, 0.8, 0.74), bottom: rgb(0.96, 0.96, 0.94))
                     for (t, w) in [(0.84, 0.035), (0.58, 0.06), (0.3, 0.045), (0.08, 0.03)] as [(Float, Float)] {
                         body.band(ctx, at: t, width: w, color: rgb(0.08, 0.08, 0.08), reachingFins: true)
                     }
                 }
                 body.eye(ctx, color: rgb(0.7, 0.15, 0.1))
             }),
        Kind(name: "Neon",
             shape: Shape(height: 0.1, peduncle: 0.035, deepest: 0.55, thickness: 0.55,
                          dorsal: (0.45, 0.6, 0.06, 0.03), anal: (0.2, 0.45, 0.04, 0.02),
                          tailHeight: 0.1, fork: 0.09),
             motion: .init(length: 0.7, cruise: 1.1, turnRate: 1.3, beat: 3.5, sway: 0.08),
             paint: { ctx, body in
                 body.fill(ctx, finColor: rgb(0.75, 0.8, 0.82).copy(alpha: 0.75)!, finEdge: rgb(0.6, 0.65, 0.7)) { ctx in
                     body.gradient(ctx, top: rgb(0.35, 0.38, 0.28), bottom: rgb(0.88, 0.9, 0.92))
                     // Red along the lower back half, a glowing blue stripe above it.
                     ctx.setFillColor(rgb(0.9, 0.1, 0.12))
                     ctx.fill(body.strip(from: 0.0, to: 0.55, low: -1, high: -0.05))
                     ctx.setFillColor(rgb(0.15, 0.85, 1.0))
                     ctx.fill(body.strip(from: 0.0, to: 0.92, low: 0.0, high: 0.3))
                 }
                 body.eye(ctx)
             }),
        Kind(name: "Two-Tone Gramma",
             shape: Shape(height: 0.15, peduncle: 0.05, deepest: 0.5, thickness: 0.5,
                          dorsal: (0.2, 0.75, 0.07, 0.03), anal: (0.2, 0.5, 0.07, 0.03),
                          tailHeight: 0.13, fork: 0.03),
             motion: .init(length: 0.9, cruise: 0.9, turnRate: 1.1, beat: 2.8, sway: 0.07),
             paint: { ctx, body in
                 ctx.setFillColor(rgb(0.98, 0.8, 0.1)); ctx.fill(CGRect(x: -0.5, y: -0.5, width: 1, height: 1))
                 ctx.setFillColor(rgb(0.62, 0.22, 0.85))
                 ctx.fill(CGRect(x: CGFloat(body.x(0.5)), y: -0.5, width: 1, height: 1))
                 body.fill(ctx, finColor: nil, finEdge: nil) { ctx in
                     ctx.setFillColor(rgb(0.64, 0.24, 0.88)); ctx.fill(CGRect(x: -0.5, y: -0.5, width: 1, height: 1))
                     // Fading from purple to yellow halfway along.
                     let colors = [rgb(0.98, 0.8, 0.1), rgb(0.98, 0.8, 0.1).copy(alpha: 0)!] as CFArray
                     if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
                         ctx.drawLinearGradient(g, start: CGPoint(x: CGFloat(body.x(0.4)), y: 0),
                                                end: CGPoint(x: CGFloat(body.x(0.56)), y: 0),
                                                options: [.drawsBeforeStartLocation])
                     }
                     // A dark line through the eye.
                     ctx.setStrokeColor(rgb(0.1, 0.05, 0.15)); ctx.setLineWidth(0.008)
                     ctx.move(to: body.point(1.0, 0.62)); ctx.addLine(to: body.point(0.82, 0.72)); ctx.strokePath()
                 }
                 body.eye(ctx)
             })
    ]

    // MARK: Building

    private static func makeModel(_ kind: Kind, renderer: WaterTankMeshFishRenderer) -> WaterTankMeshModel? {
        let profile = Profile(shape: kind.shape)
        var vertices: [WaterTankMeshVertex] = []
        var body: [UInt32] = []
        var fins: [UInt32] = []

        // The body: elliptical rings along x, normals from the faces around each vertex.
        let rings = 48, around = 28
        for i in 0...rings {
            let t = Float(i) / Float(rings)
            let x = profile.x(t), h = profile.halfHeight(t), w = h * profile.thickness(t), c = profile.center(t)
            for j in 0..<around {
                let a = Float(j) / Float(around) * 2 * .pi
                vertices.append(vertex(SIMD3(x, c + h * cos(a), w * sin(a)), normal: .zero))
            }
        }
        for i in 0..<rings {
            for j in 0..<around {
                let a = UInt32(i * around + j), b = UInt32(i * around + (j + 1) % around)
                let c = a + UInt32(around), d = b + UInt32(around)
                body += [a, c, b, b, c, d]
            }
        }
        smoothNormals(&vertices, indices: body)

        // Flat fins, lit from whichever side faces the camera.
        func strip(_ edges: [(SIMD3<Float>, SIMD3<Float>)]) {
            let start = UInt32(vertices.count)
            for (inner, outer) in edges {
                vertices.append(vertex(inner, normal: SIMD3(0, 0, 1)))
                vertices.append(vertex(outer, normal: SIMD3(0, 0, 1)))
            }
            for k in 0..<UInt32(edges.count - 1) {
                let a = start + 2 * k
                fins += [a, a + 1, a + 2, a + 2, a + 1, a + 3]
            }
        }
        for (fin, up) in [(kind.shape.dorsal, Float(1)), (kind.shape.anal, Float(-1))] {
            let steps = 16
            strip((0...steps).map { k in
                let s = Float(k) / Float(steps)
                let t = fin.from + (fin.to - fin.from) * s
                let edge = profile.center(t) + up * profile.halfHeight(t)
                let rise = fin.height * pow(sin(.pi * s), 0.6)
                let swept = fin.sweep * pow(sin(.pi * s), 0.6) * (1 - s * 0.4)
                return (SIMD3(profile.x(t), edge - up * profile.halfHeight(t) * 0.15, 0),
                        SIMD3(profile.x(t) - swept, edge + up * rise, 0))
            })
        }
        // The tail: a fan from where the body narrows to the trailing edge.
        let tailRows = 12, tailCols = 10
        let tailBase = UInt32(vertices.count)
        let baseX = tailStart + 0.03
        for r in 0...tailRows {
            let v = Float(r) / Float(tailRows) * 2 - 1
            let fork = kind.shape.fork
            let trailing: Float = fork >= 0 ? -0.5 + fork * (1 - abs(v)) : -0.5 - fork * v * v
            for c in 0...tailCols {
                let u = Float(c) / Float(tailCols)
                let half = kind.shape.peduncle + (kind.shape.tailHeight - kind.shape.peduncle) * pow(u, 0.7)
                vertices.append(vertex(SIMD3(baseX + (trailing - baseX) * u, profile.center(0) + v * half, 0),
                                       normal: SIMD3(0, 0, 1)))
            }
        }
        for r in 0..<UInt32(tailRows) {
            for c in 0..<UInt32(tailCols) {
                let a = tailBase + r * UInt32(tailCols + 1) + c
                let b = a + UInt32(tailCols + 1)
                fins += [a, b, a + 1, a + 1, b, b + 1]
            }
        }

        guard let skin = paint(kind, profile: profile).flatMap(renderer.texture(from:)) else { return nil }
        return WaterTankMeshModel(device: renderer.device, vertices: vertices, parts: [
            (fins, skin, SIMD4(1, 1, 1, 1)),
            (body, skin, SIMD4(1, 1, 1, 1))
        ])
    }

    private static func vertex(_ p: SIMD3<Float>, normal: SIMD3<Float>) -> WaterTankMeshVertex {
        WaterTankMeshVertex(position: p, normal: normal, uv: SIMD2(p.x + 0.5, 0.5 - p.y))
    }

    /// Area-weighted vertex normals from the triangles in `indices`.
    static func smoothNormals(_ vertices: inout [WaterTankMeshVertex], indices: [UInt32]) {
        var sums = [SIMD3<Float>](repeating: .zero, count: vertices.count)
        for k in stride(from: 0, to: indices.count - 2, by: 3) {
            let a = Int(indices[k]), b = Int(indices[k + 1]), c = Int(indices[k + 2])
            let n = simd_cross(vertices[b].position - vertices[a].position, vertices[c].position - vertices[a].position)
            sums[a] += n; sums[b] += n; sums[c] += n
        }
        for i in vertices.indices where simd_length(sums[i]) > 1e-9 {
            vertices[i].normal = simd_normalize(sums[i])
        }
    }

    private static func paint(_ kind: Kind, profile: Profile) -> CGImage? {
        let size = 512
        guard let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        // Draw in model units: x right, y up, the fish centered.
        ctx.translateBy(x: CGFloat(size) / 2, y: CGFloat(size) / 2)
        ctx.scaleBy(x: CGFloat(size), y: CGFloat(size))
        kind.paint(ctx, profile)
        return ctx.makeImage()
    }

    private static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGColor {
        CGColor(red: r, green: g, blue: b, alpha: 1)
    }

    // MARK: Profile

    /// The body's side-view outline, and drawing helpers that follow it.
    /// `t` runs from 0 where the tail joins to 1 at the nose.
    struct Profile {
        let shape: Shape

        func x(_ t: Float) -> Float { tailStart + (0.5 - tailStart) * t }

        func halfHeight(_ t: Float) -> Float {
            let a = log(0.5) / log(max(0.05, min(0.95, shape.deepest)))
            let bulge = pow(max(0, sin(.pi * pow(t, a))), 0.75)
            return shape.height * bulge + shape.peduncle * pow(1 - t, 3)
        }

        /// The body's midline: the nose sits a little low, like most fish.
        func center(_ t: Float) -> Float { -0.012 * t * t }

        func thickness(_ t: Float) -> Float { shape.thickness * (0.55 + 0.45 * sin(.pi * min(1, t * 1.15))) }

        /// A point on the body: `t` along it, `s` from its bottom edge (0) to its top (1).
        func point(_ t: Float, _ s: Float) -> CGPoint {
            CGPoint(x: CGFloat(x(t)), y: CGFloat(center(t) + (2 * s - 1) * halfHeight(t)))
        }

        var outline: CGPath {
            let path = CGMutablePath()
            let steps = 60
            path.move(to: point(0, 0))
            for k in 0...steps { path.addLine(to: point(Float(k) / Float(steps), 1)) }
            for k in stride(from: steps, through: 0, by: -1) { path.addLine(to: point(Float(k) / Float(steps), 0)) }
            path.closeSubpath()
            return path
        }

        /// Paints the fins (everything outside the body) and then the body,
        /// drawn by `body` clipped to the outline.
        func fill(_ ctx: CGContext, finColor: CGColor?, finEdge: CGColor?, body: (CGContext) -> Void) {
            if let finColor {
                ctx.setFillColor(finColor)
                ctx.fill(CGRect(x: -0.5, y: -0.5, width: 1, height: 1))
            }
            if let finEdge {
                // Darker toward the fins' outer edges.
                let colors = [finEdge.copy(alpha: 0)!, finEdge.copy(alpha: 0.85)!] as CFArray
                if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
                    ctx.saveGState()
                    ctx.drawRadialGradient(g, startCenter: point(0.5, 0.5), startRadius: CGFloat(shape.height * 1.1),
                                           endCenter: point(0.5, 0.5), endRadius: 0.78, options: [.drawsAfterEndLocation])
                    ctx.restoreGState()
                }
            }
            ctx.saveGState()
            ctx.addPath(outline)
            ctx.clip()
            body(ctx)
            // Darker back, paler belly.
            let shade = [CGColor(gray: 0, alpha: 0.18), CGColor(gray: 0, alpha: 0), CGColor(gray: 1, alpha: 0.12)] as CFArray
            if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceGray(), colors: shade, locations: [0, 0.5, 1]) {
                ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: CGFloat(shape.height)),
                                       end: CGPoint(x: 0, y: CGFloat(-shape.height)), options: [])
            }
            ctx.restoreGState()
        }

        func gradient(_ ctx: CGContext, top: CGColor, bottom: CGColor) {
            let colors = [top, bottom] as CFArray
            guard let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) else { return }
            ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: CGFloat(shape.height)), end: CGPoint(x: 0, y: CGFloat(-shape.height)),
                                   options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }

        /// A vertical band across the body at `t`, slightly curved like a real fish's.
        func band(_ ctx: CGContext, at t: Float, width: Float, color: CGColor, reachingFins: Bool = false) {
            let reach: Float = reachingFins ? 0.5 : shape.height * 1.2
            let mid = CGFloat(x(t)), half = CGFloat(width / 2), bow = CGFloat(width * 0.6)
            let top = CGFloat(reach), bottom = CGFloat(-reach)
            let path = CGMutablePath()
            path.move(to: CGPoint(x: mid - half, y: top))
            path.addQuadCurve(to: CGPoint(x: mid - half, y: bottom), control: CGPoint(x: mid - half - bow, y: 0))
            path.addLine(to: CGPoint(x: mid + half, y: bottom))
            path.addQuadCurve(to: CGPoint(x: mid + half, y: top), control: CGPoint(x: mid + half - bow, y: 0))
            path.closeSubpath()
            ctx.saveGState()
            if reachingFins { ctx.resetClip() }
            ctx.setFillColor(color)
            ctx.addPath(path)
            ctx.fillPath()
            ctx.restoreGState()
        }

        /// A rectangle along the body from `from` to `to`, between heights `low`
        /// and `high` (−1 bottom edge … 1 top edge at the deepest point).
        func strip(from: Float, to: Float, low: Float, high: Float) -> CGRect {
            let x0 = CGFloat(x(from)), x1 = CGFloat(x(to))
            return CGRect(x: x0, y: CGFloat(low * shape.height), width: x1 - x0, height: CGFloat((high - low) * shape.height))
        }

        func eye(_ ctx: CGContext, color: CGColor = CGColor(red: 0.85, green: 0.65, blue: 0.2, alpha: 1)) {
            let t: Float = 0.9
            let c = CGPoint(x: CGFloat(x(t)), y: CGFloat(center(t) + halfHeight(t) * 0.25))
            let r = CGFloat(max(0.018, shape.height * 0.13))
            ctx.setFillColor(color)
            ctx.fillEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
            ctx.setFillColor(CGColor(gray: 0.02, alpha: 1))
            ctx.fillEllipse(in: CGRect(x: c.x - r * 0.6, y: c.y - r * 0.6, width: 1.2 * r, height: 1.2 * r))
            ctx.setFillColor(CGColor(gray: 1, alpha: 0.9))
            ctx.fillEllipse(in: CGRect(x: c.x + r * 0.05, y: c.y + r * 0.15, width: 0.45 * r, height: 0.45 * r))
        }
    }
}
