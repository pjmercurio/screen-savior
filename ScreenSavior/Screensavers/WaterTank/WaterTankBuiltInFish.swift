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
        /// How rounded the head is: 0 comes to a point, 1 is fully round.
        var snout: Float = 0.7
        /// Scale size, in model units.
        var scale: Float = 0.016
    }

    /// Where the body ends and the tail fin begins.
    static let tailStart: Float = -0.28

    private struct Kind {
        let name: String
        let shape: Shape
        let motion: WaterTankMeshSpecies.Motion
        /// The paired (pectoral and pelvic) fins' colour.
        let pairedFins: CGColor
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
             pairedFins: rgb(0.98, 0.5, 0.12),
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
             pairedFins: rgb(0.98, 0.82, 0.2),
             paint: { ctx, body in
                 body.fill(ctx, finColor: rgb(0.12, 0.25, 0.85), finEdge: rgb(0.02, 0.02, 0.08),
                           tailColor: rgb(0.98, 0.82, 0.12)) { ctx in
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
                 body.eye(ctx)
             }),
        Kind(name: "Yellow Disc",
             shape: Shape(height: 0.26, peduncle: 0.045, deepest: 0.55, thickness: 0.3,
                          dorsal: (0.2, 0.8, 0.1, 0.03), anal: (0.2, 0.6, 0.1, 0.03),
                          tailHeight: 0.15, fork: 0.025),
             motion: .init(length: 1.4, cruise: 0.85, turnRate: 0.85, beat: 2.0, sway: 0.06),
             pairedFins: rgb(1.0, 0.88, 0.25),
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
             pairedFins: rgb(0.85, 0.87, 0.85),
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
             pairedFins: rgb(0.8, 0.85, 0.88),
             paint: { ctx, body in
                 body.fill(ctx, finColor: rgb(0.75, 0.8, 0.82).copy(alpha: 0.75)!, finEdge: rgb(0.6, 0.65, 0.7)) { ctx in
                     body.gradient(ctx, top: rgb(0.35, 0.38, 0.28), bottom: rgb(0.88, 0.9, 0.92))
                     // Red along the lower back half, a glowing blue stripe above it.
                     body.stripe(ctx, from: -0.05, to: 0.58, low: -0.1, high: 0.47, color: rgb(0.88, 0.1, 0.12))
                     body.stripe(ctx, from: 0.02, to: 0.9, low: 0.48, high: 0.66, color: rgb(0.1, 0.85, 1.0), glow: true)
                 }
                 body.eye(ctx)
             }),
        Kind(name: "Two-Tone Gramma",
             shape: Shape(height: 0.15, peduncle: 0.05, deepest: 0.5, thickness: 0.5,
                          dorsal: (0.2, 0.75, 0.07, 0.03), anal: (0.2, 0.5, 0.07, 0.03),
                          tailHeight: 0.13, fork: 0.03),
             motion: .init(length: 0.9, cruise: 0.9, turnRate: 1.1, beat: 2.8, sway: 0.07),
             pairedFins: rgb(0.66, 0.3, 0.88),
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

    /// A fish's mesh and skins, before they go to the GPU: the body, the
    /// median fins (dorsal, anal, tail) sharing the body's skin, and the
    /// paired fins with their own skin, which flap.
    struct Built {
        struct Part {
            let name: String
            let indices: [UInt32]
            let skin: CGImage
            let flaps: Bool
        }
        let name: String
        let motion: WaterTankMeshSpecies.Motion
        let vertices: [WaterTankMeshVertex]
        let parts: [Part]
    }

    /// Every built-in fish, built (for exporting them; see `WaterTankFishExport`).
    static func builtAll() -> [Built] { kinds.compactMap(build) }

    private static func makeModel(_ kind: Kind, renderer: WaterTankMeshFishRenderer) -> WaterTankMeshModel? {
        guard let built = build(kind) else { return nil }
        var parts: [(indices: [UInt32], texture: MTLTexture?, color: SIMD4<Float>)] = []
        var flapping = Set<Int>()
        for part in built.parts {
            guard let texture = renderer.texture(from: part.skin) else { return nil }
            if part.flaps { flapping.insert(parts.count) }
            parts.append((part.indices, texture, SIMD4(1, 1, 1, 1)))
        }
        return WaterTankMeshModel(device: renderer.device, vertices: built.vertices, parts: parts, flapping: flapping)
    }

    private static func build(_ kind: Kind) -> Built? {
        let profile = Profile(shape: kind.shape)
        var vertices: [WaterTankMeshVertex] = []
        var body: [UInt32] = []
        var fins: [UInt32] = []
        var paired: [UInt32] = []

        // The body: rings along x, each a lens-like section (narrow at the
        // back and belly, fullest a little above the middle), with normals
        // from the faces around each vertex.
        let rings = 64, around = 36
        for i in 0...rings {
            // Rings bunch up toward the nose, where the head rounds off.
            let t = 1 - pow(1 - Float(i) / Float(rings), 1.35)
            for j in 0..<around {
                let a = Float(j) / Float(around) * 2 * .pi
                vertices.append(vertex(profile.surface(t, cos(a), side: sin(a) >= 0 ? 1 : -1), normal: .zero))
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
            let steps = 24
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
        // The tail: a fan from where the body narrows to the trailing edge,
        // cupped slightly so it isn't perfectly flat.
        let tailRows = 16, tailCols = 12
        let tailBase = UInt32(vertices.count)
        let baseX = tailStart + 0.03
        for r in 0...tailRows {
            let v = Float(r) / Float(tailRows) * 2 - 1
            let fork = kind.shape.fork
            let trailing: Float = fork >= 0 ? -0.5 + fork * (1 - abs(v)) : -0.5 - fork * v * v
            for c in 0...tailCols {
                let u = Float(c) / Float(tailCols)
                let half = kind.shape.peduncle + (kind.shape.tailHeight - kind.shape.peduncle) * pow(u, 0.7)
                let cup = 0.012 * u * u * (1 - v * v)
                vertices.append(vertex(SIMD3(baseX + (trailing - baseX) * u, profile.center(0) + v * half, cup),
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

        // Paired fins, one of each on both sides: pectorals just behind the
        // gill cover, angled back and out, and smaller pelvics on the belly.
        // Their u runs root (0) to tip (1), which the shader uses to flap them.
        func pairedFin(at t: Float, height s: Float, toward direction: SIMD3<Float>, length: Float,
                       rootWidth: Float, tipWidth: Float) {
            for side: Float in [1, -1] {
                let y = 2 * s - 1
                let root = profile.surface(t, y, side: side) * SIMD3(1, 1, 0.9)
                let along = simd_normalize(direction * SIMD3(1, 1, side))
                let up = SIMD3<Float>(0, 1, 0)
                let across = simd_normalize(up - along * simd_dot(up, along))
                let normal = simd_normalize(simd_cross(along, across))
                let rows = 6, cols = 8
                let start = UInt32(vertices.count)
                for r in 0...rows {
                    let v = Float(r) / Float(rows)
                    for c in 0...cols {
                        let u = Float(c) / Float(cols)
                        let width = rootWidth + (tipWidth - rootWidth) * u
                        let p = root + along * length * u + across * (v - 0.5) * width
                        vertices.append(WaterTankMeshVertex(position: p, normal: normal, uv: SIMD2(u, v)))
                    }
                }
                for r in 0..<UInt32(rows) {
                    for c in 0..<UInt32(cols) {
                        let a = start + r * UInt32(cols + 1) + c
                        let b = a + UInt32(cols + 1)
                        paired += [a, b, a + 1, a + 1, b, b + 1]
                    }
                }
            }
        }
        let h = kind.shape.height
        pairedFin(at: 0.7, height: 0.38, toward: SIMD3(-1, -0.25, 0.75), length: 0.06 + h * 0.35,
                  rootWidth: 0.02 + h * 0.08, tipWidth: 0.03 + h * 0.3)
        pairedFin(at: 0.58, height: 0.06, toward: SIMD3(-1, -0.8, 0.3), length: 0.04 + h * 0.25,
                  rootWidth: 0.01 + h * 0.06, tipWidth: 0.02 + h * 0.15)

        guard let skin = paint(kind, profile: profile), let finSkin = paintPairedFin(kind.pairedFins) else { return nil }
        return Built(name: kind.name, motion: kind.motion, vertices: vertices, parts: [
            .init(name: "Body", indices: body, skin: skin, flaps: false),
            .init(name: "Fins", indices: fins, skin: skin, flaps: false),
            .init(name: "PairedFins", indices: paired, skin: finSkin, flaps: true)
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
        let size = 1024
        guard let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        // Draw in model units: x right, y up, the fish centered.
        ctx.translateBy(x: CGFloat(size) / 2, y: CGFloat(size) / 2)
        ctx.scaleBy(x: CGFloat(size), y: CGFloat(size))
        kind.paint(ctx, profile)
        return ctx.makeImage()
    }

    /// A pectoral or pelvic fin's skin: u (x) root to tip, v (y) across. A
    /// rounded paddle, clear toward its tip, with fine rays fanning out.
    private static func paintPairedFin(_ color: CGColor) -> CGImage? {
        let width = 256, height = 128
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.scaleBy(x: CGFloat(width), y: CGFloat(height))
        let outline = CGMutablePath()
        outline.move(to: CGPoint(x: 0, y: 0.22))
        outline.addCurve(to: CGPoint(x: 0.97, y: 0.12), control1: CGPoint(x: 0.4, y: 0.0), control2: CGPoint(x: 0.8, y: 0.02))
        outline.addCurve(to: CGPoint(x: 0.97, y: 0.88), control1: CGPoint(x: 1.02, y: 0.35), control2: CGPoint(x: 1.02, y: 0.65))
        outline.addCurve(to: CGPoint(x: 0, y: 0.78), control1: CGPoint(x: 0.8, y: 0.98), control2: CGPoint(x: 0.4, y: 1.0))
        outline.closeSubpath()
        ctx.addPath(outline)
        ctx.clip()
        let colors = [color.copy(alpha: 0.8)!, color.copy(alpha: 0.5)!, color.copy(alpha: 0.25)!] as CFArray
        if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 0.55, 1]) {
            ctx.drawLinearGradient(g, start: .zero, end: CGPoint(x: 1, y: 0), options: [])
        }
        // Rays, darker and more distinct than the membrane between them.
        ctx.setStrokeColor(CGColor(gray: 0, alpha: 0.22))
        ctx.setLineWidth(0.012)
        for k in 0...11 {
            let v = 0.1 + 0.8 * CGFloat(k) / 11
            ctx.move(to: CGPoint(x: 0, y: 0.5 + (v - 0.5) * 0.5))
            ctx.addQuadCurve(to: CGPoint(x: 1, y: v), control: CGPoint(x: 0.5, y: 0.5 + (v - 0.5) * 0.85))
        }
        ctx.strokePath()
        return ctx.makeImage()
    }

    private static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGColor {
        CGColor(red: r, green: g, blue: b, alpha: 1)
    }

    /// The same pseudo-random sequence every time, so each kind always gets the same markings.
    private struct Random {
        var state: UInt64
        mutating func next() -> CGFloat {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return CGFloat(state >> 40) / CGFloat(1 << 24)
        }
    }

    // MARK: Profile

    /// The body's side-view outline, and drawing helpers that follow it.
    /// `t` runs from 0 where the tail joins to 1 at the nose.
    struct Profile {
        let shape: Shape

        func x(_ t: Float) -> Float { tailStart + (0.5 - tailStart) * t }

        func halfHeight(_ t: Float) -> Float {
            let a = log(0.5) / log(max(0.05, min(0.95, shape.deepest)))
            let arc = max(0, sin(.pi * pow(t, a)))
            // In front of the deepest point the head rounds off rather than
            // coming to a point: a smaller power makes a blunter nose.
            let front = max(0, min(1, (t - shape.deepest) / max(0.05, 1 - shape.deepest)))
            let power = 0.75 - 0.3 * shape.snout * front * front
            return shape.height * pow(arc, power) + shape.peduncle * pow(1 - t, 3)
        }

        /// The body's midline: the nose sits a little low, like most fish.
        func center(_ t: Float) -> Float { -0.012 * t * t }

        func thickness(_ t: Float) -> Float { shape.thickness * (0.55 + 0.45 * sin(.pi * min(1, t * 1.15))) }

        /// A point on the body's surface at `t`, at height `y` (−1 belly … 1
        /// back) on the given side (+1 or −1 in z). The section is a lens: it
        /// narrows to a ridge along the back and a keel along the belly, and
        /// is fullest a little above the middle.
        func surface(_ t: Float, _ y: Float, side: Float) -> SIMD3<Float> {
            let h = halfHeight(t), w = h * thickness(t)
            let c = max(-1, min(1, y))
            let s = (1 - c * c).squareRoot()
            let z = w * s * pow(s, 0.35) * (1 + 0.15 * c)
            return SIMD3(x(t), center(t) + h * c, side * z)
        }

        /// A point on the body: `t` along it, `s` from its bottom edge (0) to its top (1).
        func point(_ t: Float, _ s: Float) -> CGPoint {
            CGPoint(x: CGFloat(x(t)), y: CGFloat(center(t) + (2 * s - 1) * halfHeight(t)))
        }

        var outline: CGPath {
            let path = CGMutablePath()
            let steps = 90
            path.move(to: point(0, 0))
            for k in 0...steps { path.addLine(to: point(Float(k) / Float(steps), 1)) }
            for k in stride(from: steps, through: 0, by: -1) { path.addLine(to: point(Float(k) / Float(steps), 0)) }
            path.closeSubpath()
            return path
        }

        /// Paints the fins (everything outside the body) and then the body,
        /// drawn by `body` clipped to the outline, then finishes both: fin
        /// rays and clearer fin edges, scales, gill cover, lateral line,
        /// countershading and mouth.
        func fill(_ ctx: CGContext, finColor: CGColor?, finEdge: CGColor?, tailColor: CGColor? = nil,
                  body: (CGContext) -> Void) {
            if let finColor {
                ctx.setFillColor(finColor)
                ctx.fill(CGRect(x: -0.5, y: -0.5, width: 1, height: 1))
            }
            if let tailColor {
                ctx.setFillColor(tailColor)
                ctx.fill(CGRect(x: -0.5, y: -0.5, width: CGFloat(0.5 + tailStart + 0.03), height: 1))
            }
            if let finEdge {
                // Darker toward the fins' outer edges.
                let colors = [finEdge.copy(alpha: 0)!, finEdge.copy(alpha: 0.7)!] as CFArray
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
            ctx.restoreGState()

            finishFins(ctx)

            ctx.saveGState()
            ctx.addPath(outline)
            ctx.clip()
            finishBody(ctx)
            ctx.restoreGState()
        }

        /// Fin rays, and fins that turn clearer toward their edges. Only
        /// outside the body (so bands that reach into the fins get them too).
        private func finishFins(_ ctx: CGContext) {
            ctx.saveGState()
            ctx.addRect(CGRect(x: -0.5, y: -0.5, width: 1, height: 1))
            ctx.addPath(outline)
            ctx.clip(using: .evenOdd)

            ctx.setLineWidth(0.0028)
            ctx.setLineCap(.round)
            // Dorsal and anal rays fan out from inside the body…
            ctx.saveGState()
            ctx.clip(to: CGRect(x: CGFloat(tailStart + 0.02), y: -0.5, width: 1, height: 1))
            let hub = point(0.45, 0.5)
            ctx.setStrokeColor(CGColor(gray: 0, alpha: 0.2))
            for k in 0..<90 {
                let a = CGFloat(k) / 90 * 2 * .pi
                ctx.move(to: hub)
                ctx.addLine(to: CGPoint(x: hub.x + 0.7 * cos(a), y: hub.y + 0.7 * sin(a)))
            }
            ctx.strokePath()
            ctx.restoreGState()
            // …and the tail's from where it joins the body.
            ctx.saveGState()
            ctx.clip(to: CGRect(x: -0.5, y: -0.5, width: CGFloat(0.5 + tailStart + 0.04), height: 1))
            let root = CGPoint(x: CGFloat(tailStart + 0.06), y: CGFloat(center(0)))
            ctx.setStrokeColor(CGColor(gray: 0, alpha: 0.22))
            for k in 0...26 {
                let a = CGFloat.pi + (CGFloat(k) / 26 - 0.5) * 1.6
                ctx.move(to: root)
                ctx.addLine(to: CGPoint(x: root.x + 0.4 * cos(a), y: root.y + 0.4 * sin(a)))
            }
            ctx.strokePath()
            ctx.restoreGState()

            // Clearer toward the edges: take away some alpha farther out.
            ctx.setBlendMode(.destinationOut)
            let fade = [CGColor(gray: 0, alpha: 0.12), CGColor(gray: 0, alpha: 0.5)] as CFArray
            if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceGray(), colors: fade, locations: [0, 1]) {
                ctx.drawRadialGradient(g, startCenter: point(0.5, 0.5), startRadius: CGFloat(shape.height),
                                       endCenter: point(0.5, 0.5), endRadius: 0.75,
                                       options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            }
            ctx.restoreGState()
        }

        /// Everything painted over the body's own colours, clipped to it.
        private func finishBody(_ ctx: CGContext) {
            var random = Random(state: UInt64(bitPattern: Int64(shape.height * 1e6 + shape.thickness * 1e4)))

            // Soft mottling, so the colour isn't perfectly flat.
            for _ in 0..<70 {
                let t = Float(random.next()), s = Float(random.next())
                let c = point(t, s)
                let r = CGFloat(shape.height) * (0.15 + 0.3 * random.next())
                let blob = [CGColor(gray: random.next() < 0.5 ? 0 : 1, alpha: 0.06), CGColor(gray: 0.5, alpha: 0)] as CFArray
                if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceGray(), colors: blob, locations: [0, 1]) {
                    ctx.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: r, options: [])
                }
            }

            // Scales: staggered rows of arcs, open toward the tail, each with
            // a darker rim and a lighter centre. They fade out on the head.
            let size = CGFloat(shape.scale)
            let head = CGFloat(x(0.8))
            var row = 0
            var y = CGFloat(-shape.height - 0.02)
            while y < CGFloat(shape.height + 0.02) {
                var x = CGFloat(tailStart) + (row % 2 == 0 ? 0 : size / 2)
                while x < head {
                    let fadeIn = min(1, max(0, (head - x) / 0.08))
                    let r = size * 0.62
                    ctx.setStrokeColor(CGColor(gray: 0, alpha: 0.13 * fadeIn))
                    ctx.setLineWidth(size * 0.12)
                    ctx.addArc(center: CGPoint(x: x, y: y), radius: r, startAngle: -.pi / 2 * 0.95,
                               endAngle: .pi / 2 * 0.95, clockwise: false)
                    ctx.strokePath()
                    ctx.setFillColor(CGColor(gray: 1, alpha: 0.05 * fadeIn))
                    ctx.fillEllipse(in: CGRect(x: x - r * 0.55, y: y - r * 0.35, width: r * 0.7, height: r * 0.7))
                    x += size
                }
                y += size * 0.62
                row += 1
            }

            // The lateral line: a row of faint pale dots along the upper flank.
            ctx.setFillColor(CGColor(gray: 1, alpha: 0.16))
            for k in 0..<40 {
                let t = 0.05 + 0.68 * Float(k) / 40
                let p = point(t, 0.68 + 0.08 * t)
                ctx.fillEllipse(in: CGRect(x: p.x - 0.0025, y: p.y - 0.0018, width: 0.005, height: 0.0036))
            }

            // The gill cover: a curved edge behind the eye, shadowed behind,
            // with the head in front slightly smoother and lighter.
            let gill = CGMutablePath()
            gill.move(to: point(0.8, 1.02))
            gill.addCurve(to: point(0.77, -0.02), control1: point(0.74, 0.72), control2: point(0.72, 0.3))
            ctx.setStrokeColor(CGColor(gray: 0, alpha: 0.28))
            ctx.setLineWidth(0.005)
            ctx.addPath(gill)
            ctx.strokePath()
            ctx.saveGState()
            ctx.translateBy(x: 0.005, y: 0)
            ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.18))
            ctx.setLineWidth(0.003)
            ctx.addPath(gill)
            ctx.strokePath()
            ctx.restoreGState()

            // Darker back, paler belly.
            let shade = [CGColor(gray: 0, alpha: 0.2), CGColor(gray: 0, alpha: 0), CGColor(gray: 1, alpha: 0.2)] as CFArray
            if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceGray(), colors: shade, locations: [0, 0.48, 1]) {
                ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: CGFloat(shape.height)),
                                       end: CGPoint(x: 0, y: CGFloat(-shape.height)),
                                       options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            }

            // The mouth: a short dark line at the tip of the snout, just below the middle.
            ctx.setStrokeColor(CGColor(gray: 0.05, alpha: 0.7))
            ctx.setLineWidth(0.0045)
            ctx.setLineCap(.round)
            ctx.move(to: CGPoint(x: CGFloat(x(1)) + 0.01, y: CGFloat(center(0.985) - halfHeight(0.985) * 0.25)))
            ctx.addQuadCurve(to: point(0.955, 0.4), control: point(0.975, 0.34))
            ctx.strokePath()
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

        /// A stripe along the body from `from` to `to`, between heights `low`
        /// and `high` (0 belly … 1 back) that follow its outline, with
        /// tapered ends; `glow` gives it a soft halo, like an iridescent stripe.
        func stripe(_ ctx: CGContext, from: Float, to: Float, low: Float, high: Float, color: CGColor, glow: Bool = false) {
            let steps = 40
            let path = CGMutablePath()
            func taper(_ k: Int) -> Float {
                let s = Float(k) / Float(steps)
                return min(1, min(s, 1 - s) * 8)
            }
            let mid = (low + high) / 2, half = (high - low) / 2
            for k in 0...steps {
                let t = from + (to - from) * Float(k) / Float(steps)
                let p = point(t, mid + half * taper(k))
                k == 0 ? path.move(to: p) : path.addLine(to: p)
            }
            for k in stride(from: steps, through: 0, by: -1) {
                let t = from + (to - from) * Float(k) / Float(steps)
                path.addLine(to: point(t, mid - half * taper(k)))
            }
            path.closeSubpath()
            ctx.saveGState()
            if glow { ctx.setShadow(offset: .zero, blur: 12, color: color.copy(alpha: 0.9)) }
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

        /// The eye: a dark rim, a ringed iris, a big pupil and a wet highlight.
        func eye(_ ctx: CGContext, color: CGColor = CGColor(red: 0.85, green: 0.65, blue: 0.2, alpha: 1)) {
            let t: Float = 0.89
            let c = CGPoint(x: CGFloat(x(t)), y: CGFloat(center(t) + halfHeight(t) * 0.22))
            let r = CGFloat(max(0.017, shape.height * 0.14))
            func disc(_ radius: CGFloat, _ color: CGColor, dx: CGFloat = 0, dy: CGFloat = 0) {
                ctx.setFillColor(color)
                ctx.fillEllipse(in: CGRect(x: c.x + dx - radius, y: c.y + dy - radius, width: 2 * radius, height: 2 * radius))
            }
            // A soft shadow round the socket.
            let socket = [CGColor(gray: 0, alpha: 0.3), CGColor(gray: 0, alpha: 0)] as CFArray
            if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceGray(), colors: socket, locations: [0, 1]) {
                ctx.drawRadialGradient(g, startCenter: c, startRadius: r, endCenter: c, endRadius: r * 1.6, options: [])
            }
            disc(r * 1.08, CGColor(gray: 0.06, alpha: 1))
            disc(r, color)
            let iris = [CGColor(gray: 1, alpha: 0.25), CGColor(gray: 0, alpha: 0.35)] as CFArray
            if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceGray(), colors: iris, locations: [0, 1]) {
                ctx.saveGState()
                ctx.addEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
                ctx.clip()
                ctx.drawRadialGradient(g, startCenter: c, startRadius: r * 0.5, endCenter: c, endRadius: r, options: [])
                ctx.restoreGState()
            }
            disc(r * 0.62, CGColor(gray: 0.02, alpha: 1))
            disc(r * 0.24, CGColor(gray: 1, alpha: 0.95), dx: r * 0.22, dy: r * 0.25)
            disc(r * 0.1, CGColor(gray: 1, alpha: 0.6), dx: -r * 0.25, dy: -r * 0.22)
        }
    }
}
