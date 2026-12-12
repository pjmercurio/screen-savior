import Foundation
import CoreGraphics
import ImageIO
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
        /// Where the body ends and the tail fin begins, and where the nose is.
        var tailStart: Float = -0.28
        var nose: Float = 0.5
        /// The body's side-view outline traced from a photo, if there is one:
        /// (x, top, bottom) in model units, tail to nose. Replaces the
        /// outline from `height`, `deepest` and so on.
        var traced: [SIMD3<Float>]? = nil
        /// The eye's place, if not the usual: along the body (0 tail … 1 nose),
        /// its height (−1 belly … 1 back) and its radius.
        var eye: SIMD3<Float>? = nil
        /// Pectoral and pelvic fins as separate flapping fins (off when the
        /// skin already shows them).
        var pectoral = true
        var pelvic = true
        /// The median fins as one flat sheet behind the body, cut to shape by
        /// the skin's transparency (for a skin cut out of a photo), instead of
        /// separate dorsal, anal and tail fins.
        var finsFromSkin = false
        /// Painted details (mottling, gill line, lateral line, shading, mouth,
        /// fin rays), left off a photo skin, which has its own.
        var paintedDetails = true
        /// How much the median fins' edges ripple.
        var ripple: Float = 1
        /// A bony fish, with overlapping scales, a gill cover and lateral-line
        /// pores in its relief; off for a shark, whose skin is smooth to the
        /// eye and whose gills are open slits.
        var bony = true
        /// How much clearer the fins turn toward their edges (0: not at all,
        /// for solid fins). Unset, painted fins clear fully and a photo skin's
        /// fins half as much.
        var finClearing: Float? = nil
        /// How strongly the scales and other relief stand out.
        var relief: Float = 9
    }

    private struct Kind {
        let name: String
        let shape: Shape
        let motion: WaterTankMeshSpecies.Motion
        /// The paired (pectoral and pelvic) fins' colour.
        let pairedFins: CGColor
        let paint: (CGContext, Profile) -> Void
        /// The iris.
        var eyeColor: CGColor = CGColor(red: 0.85, green: 0.65, blue: 0.2, alpha: 1)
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
                          tailHeight: 0.13, fork: -0.05, snout: 0.9, scale: 0.014),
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
                          tailHeight: 0.16, fork: 0.07, snout: 0.35, scale: 0.012),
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
             shape: Shape(height: 0.27, peduncle: 0.04, deepest: 0.55, thickness: 0.26,
                          dorsal: (0.15, 0.8, 0.12, 0.04), anal: (0.15, 0.6, 0.11, 0.04),
                          tailHeight: 0.15, fork: 0.03, snout: 0.25, scale: 0.012),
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
             shape: Shape(height: 0.25, peduncle: 0.035, deepest: 0.6, thickness: 0.22,
                          dorsal: (0.2, 0.7, 0.3, 0.32), anal: (0.2, 0.64, 0.28, 0.3),
                          tailHeight: 0.15, fork: -0.03, snout: 0.4, scale: 0.013),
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
             },
             eyeColor: rgb(0.75, 0.16, 0.1)),
        Kind(name: "Neon",
             shape: Shape(height: 0.1, peduncle: 0.035, deepest: 0.55, thickness: 0.55,
                          dorsal: (0.45, 0.6, 0.06, 0.03), anal: (0.2, 0.45, 0.04, 0.02),
                          tailHeight: 0.1, fork: 0.09, snout: 0.6, scale: 0.011),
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
                          tailHeight: 0.13, fork: 0.03, snout: 0.75, scale: 0.013),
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
             }),
        // Melvin, a real betta: traced from a video of him, and wearing his
        // own photo (cut out of a side-on frame, fins and all) as his skin.
        Kind(name: "Melvin",
             shape: Shape(height: 0.085, peduncle: 0.035, deepest: 0.6, thickness: 0.55, scale: 0.011,
                          tailStart: -0.07, nose: 0.474,
                          traced: [SIMD3(-0.07, 0.135, 0.06), SIMD3(-0.05, 0.139, 0.04), SIMD3(0, 0.148, 0.022),
                                   SIMD3(0.05, 0.153, 0.012), SIMD3(0.1, 0.16, 0.005), SIMD3(0.15, 0.166, 0),
                                   SIMD3(0.2, 0.165, -0.008), SIMD3(0.25, 0.158, -0.012), SIMD3(0.3, 0.15, 0),
                                   SIMD3(0.35, 0.141, 0.005), SIMD3(0.4, 0.126, 0.02), SIMD3(0.45, 0.107, 0.051),
                                   SIMD3(0.474, 0.082, 0.072)],
                          eye: SIMD3(0.88, 0.02, 0.022), pelvic: false, finsFromSkin: true,
                          paintedDetails: false, ripple: 2.2),
             motion: .init(length: 1.25, cruise: 0.5, turnRate: 1.0, beat: 1.6, sway: 0.05),
             pairedFins: rgb(0.86, 0.74, 0.78).copy(alpha: 0.22)!,
             paint: { ctx, body in
                 let square = CGRect(x: -0.5, y: -0.5, width: 1, height: 1)
                 guard let skin = photo("watertank_melvin") else {
                     body.fill(ctx, finColor: rgb(0.85, 0.6, 0.3), finEdge: nil) { ctx in
                         ctx.setFillColor(rgb(0.85, 0.75, 0.8)); ctx.fill(square)
                     }
                     return
                 }
                 ctx.draw(skin, in: square)
                 body.fill(ctx, finColor: nil, finEdge: nil) { ctx in ctx.draw(skin, in: square) }
             },
             eyeColor: rgb(0.32, 0.26, 0.18)),
        // A real clownfish, made the same way from a video of him. Plants
        // in front of his tail hid most of its edge, so the tail is painted
        // in behind the photo, in his own orange with a black band and a
        // white rim.
        Kind(name: "Clownfish",
             shape: Shape(height: 0.15, peduncle: 0.05, deepest: 0.5, thickness: 0.78, scale: 0.012,
                          tailStart: -0.33, nose: 0.47,
                          traced: [SIMD3(-0.33, 0.05, -0.065), SIMD3(-0.28, 0.075, -0.09), SIMD3(-0.2, 0.12, -0.145),
                                   SIMD3(-0.1, 0.16, -0.175), SIMD3(0, 0.175, -0.185), SIMD3(0.1, 0.18, -0.175),
                                   SIMD3(0.2, 0.17, -0.155), SIMD3(0.3, 0.144, -0.125), SIMD3(0.4, 0.105, -0.085),
                                   SIMD3(0.47, 0.055, -0.005)],
                          eye: SIMD3(0.886, 0.5, 0.017), pelvic: false, finsFromSkin: true,
                          paintedDetails: false),
             motion: .init(length: 0.85, cruise: 0.6, turnRate: 1.6, beat: 3.2, sway: 0.07),
             pairedFins: rgb(0.9, 0.48, 0.12).copy(alpha: 0.5)!,
             paint: { ctx, body in
                 let square = CGRect(x: -0.5, y: -0.5, width: 1, height: 1)
                 // The tail: a rounded fan from the peduncle, drawn first so
                 // the photo's own glimpse of it lies on top.
                 func fan(_ inset: CGFloat) -> CGPath {
                     let path = CGMutablePath()
                     path.move(to: CGPoint(x: -0.31, y: 0.045 - inset * 0.3))
                     path.addCurve(to: CGPoint(x: -0.485 + inset, y: 0.0),
                                   control1: CGPoint(x: -0.39, y: 0.21 - inset), control2: CGPoint(x: -0.495 + inset, y: 0.16 - inset))
                     path.addCurve(to: CGPoint(x: -0.31, y: -0.055 + inset * 0.3),
                                   control1: CGPoint(x: -0.495 + inset, y: -0.17 + inset), control2: CGPoint(x: -0.39, y: -0.22 + inset))
                     path.closeSubpath()
                     return path
                 }
                 for (inset, color) in [(CGFloat(0), rgb(0.95, 0.95, 0.93)), (0.008, rgb(0.06, 0.04, 0.03)),
                                        (0.026, rgb(0.82, 0.4, 0.1))] {
                     ctx.addPath(fan(inset))
                     ctx.setFillColor(color)
                     ctx.fillPath()
                 }
                 if let skin = photo("watertank_clownfish") {
                     ctx.draw(skin, in: square)
                     body.fill(ctx, finColor: nil, finEdge: nil) { ctx in ctx.draw(skin, in: square) }
                 } else {
                     body.fill(ctx, finColor: rgb(0.82, 0.4, 0.1), finEdge: nil) { ctx in
                         ctx.setFillColor(rgb(0.82, 0.4, 0.1)); ctx.fill(square)
                     }
                 }
             },
             eyeColor: rgb(0.3, 0.23, 0.22)),
        // A leopard shark, from two videos of one swimming over sand: his
        // outline is traced from his skin, which is a side-on frame of his
        // head and body from the closer, sunlit video, joined to his tail
        // from the other (the only one that shows it whole), both cut out
        // leaving his shadow behind. The water had taken out
        // the red, so his colours are rebuilt from the frame's brightness on
        // a leopard shark's own: black saddles and spots on bronze-grey,
        // and a pale belly.
        Kind(name: "Leopard Shark",
             shape: Shape(height: 0.06, peduncle: 0.02, deepest: 0.55, thickness: 1.05, scale: 0.006,
                          tailStart: -0.3, nose: 0.48,
                          traced: [SIMD3(-0.3, -0.01, -0.038), SIMD3(-0.25, -0.014, -0.043), SIMD3(-0.22, -0.014, -0.046),
                                   SIMD3(-0.19, -0.01, -0.048), SIMD3(-0.16, -0.002, -0.05), SIMD3(-0.13, 0.004, -0.052),
                                   SIMD3(-0.1, 0.007, -0.053), SIMD3(-0.07, 0.007, -0.055), SIMD3(-0.04, 0.005, -0.057),
                                   SIMD3(-0.01, 0.006, -0.059), SIMD3(0.02, 0.009, -0.061), SIMD3(0.05, 0.012, -0.061),
                                   SIMD3(0.08, 0.015, -0.062), SIMD3(0.11, 0.02, -0.062), SIMD3(0.14, 0.028, -0.061),
                                   SIMD3(0.17, 0.034, -0.061), SIMD3(0.2, 0.04, -0.061), SIMD3(0.23, 0.043, -0.06),
                                   SIMD3(0.26, 0.043, -0.058), SIMD3(0.29, 0.043, -0.056), SIMD3(0.32, 0.042, -0.053),
                                   SIMD3(0.35, 0.04, -0.048), SIMD3(0.38, 0.035, -0.044), SIMD3(0.41, 0.03, -0.037),
                                   SIMD3(0.44, 0.024, -0.026), SIMD3(0.47, 0.016, -0.01), SIMD3(0.48, 0.008, -0.003)],
                          eye: SIMD3(0.942, 0.45, 0.0065), pectoral: false, pelvic: false, finsFromSkin: true,
                          paintedDetails: false, ripple: 0.4, bony: false),
             motion: .init(length: 2.6, cruise: 0.55, turnRate: 0.5, beat: 0.9, sway: 0.09, waves: 1.15),
             pairedFins: rgb(0.4, 0.36, 0.3),
             paint: { ctx, body in
                 let square = CGRect(x: -0.5, y: -0.5, width: 1, height: 1)
                 guard let skin = photo("watertank_leopardshark") else {
                     body.fill(ctx, finColor: rgb(0.45, 0.4, 0.34), finEdge: nil) { ctx in
                         ctx.setFillColor(rgb(0.45, 0.4, 0.34)); ctx.fill(square)
                     }
                     return
                 }
                 ctx.draw(skin, in: square)
                 body.fill(ctx, finColor: nil, finEdge: nil) { ctx in ctx.draw(skin, in: square) }
             },
             eyeColor: rgb(0.24, 0.27, 0.17)),
        // A garibaldi, from a video of one in the kelp off La Jolla: his
        // outline is traced from a side-on frame, and the frame, cut out,
        // is his skin; the scales, gill cover and eye are built on top.
        Kind(name: "Garibaldi",
             shape: Shape(height: 0.17, peduncle: 0.06, deepest: 0.55, thickness: 0.45, scale: 0.015,
                          tailStart: -0.3, nose: 0.47,
                          traced: [SIMD3(-0.3, 0.075, -0.058), SIMD3(-0.26, 0.07, -0.05), SIMD3(-0.22, 0.105, -0.06),
                                   SIMD3(-0.18, 0.148, -0.088), SIMD3(-0.14, 0.17, -0.108), SIMD3(-0.1, 0.182, -0.122),
                                   SIMD3(-0.06, 0.188, -0.132), SIMD3(-0.02, 0.192, -0.137), SIMD3(0.02, 0.194, -0.143),
                                   SIMD3(0.06, 0.194, -0.148), SIMD3(0.1, 0.192, -0.153), SIMD3(0.14, 0.187, -0.157),
                                   SIMD3(0.18, 0.18, -0.159), SIMD3(0.22, 0.171, -0.158), SIMD3(0.26, 0.16, -0.155),
                                   SIMD3(0.3, 0.142, -0.148), SIMD3(0.34, 0.11, -0.13), SIMD3(0.38, 0.06, -0.108),
                                   SIMD3(0.42, 0.014, -0.085), SIMD3(0.46, -0.026, -0.05), SIMD3(0.47, -0.035, -0.043)],
                          eye: SIMD3(0.844, 0.08, 0.02), pelvic: false, finsFromSkin: true,
                          paintedDetails: false, finClearing: 0, relief: 4),
             motion: .init(length: 1.2, cruise: 0.7, turnRate: 1.4, beat: 2.6, sway: 0.07),
             pairedFins: rgb(1, 0.55, 0.1).copy(alpha: 0.45)!,
             paint: { ctx, body in
                 let square = CGRect(x: -0.5, y: -0.5, width: 1, height: 1)
                 guard let skin = photo("watertank_garibaldi") else {
                     body.fill(ctx, finColor: rgb(1, 0.55, 0.08), finEdge: nil) { ctx in
                         ctx.setFillColor(rgb(1, 0.55, 0.08)); ctx.fill(square)
                     }
                     return
                 }
                 ctx.draw(skin, in: square)
                 body.fill(ctx, finColor: nil, finEdge: nil) { ctx in ctx.draw(skin, in: square) }
             },
             eyeColor: rgb(0.3, 0.38, 0.52))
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
            /// Surface relief (scales, fin rays): x and y along the model's x and y.
            var normalMap: CGImage? = nil
            /// Paired fins flap; median fins ripple along their edges.
            var flaps = false
            var ripples: Float = 0
            /// How shiny: 1 for skin, more for the eyes' corneas, less for fins.
            var gloss: Float = 1
            /// Lit through from either side (a photo skin's solid fin sheet).
            var twoSided = false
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
        var finishes: [Int: WaterTankMeshModel.Finish] = [:]
        for part in built.parts {
            guard let texture = renderer.texture(from: part.skin) else { return nil }
            finishes[parts.count] = .init(flaps: part.flaps, ripples: part.ripples, gloss: part.gloss,
                                          twoSided: part.twoSided, normalMap: part.normalMap.flatMap(renderer.texture(from:)))
            parts.append((part.indices, texture, SIMD4(1, 1, 1, 1)))
        }
        return WaterTankMeshModel(device: renderer.device, vertices: built.vertices, parts: parts, finishes: finishes)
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
        if kind.shape.finsFromSkin {
            // One sheet over the whole square: the skin's transparency cuts it to the fins' shape.
            let n = 64
            let start = UInt32(vertices.count)
            for r in 0...n {
                for c in 0...n {
                    let p = SIMD3<Float>(Float(c) / Float(n) - 0.5, 0.5 - Float(r) / Float(n), 0)
                    vertices.append(vertex(p, normal: SIMD3(0, 0, 1)))
                }
            }
            for r in 0..<UInt32(n) {
                for c in 0..<UInt32(n) {
                    let a = start + r * UInt32(n + 1) + c
                    let b = a + UInt32(n + 1)
                    fins += [a, b, a + 1, a + 1, b, b + 1]
                }
            }
        }
        for (fin, up) in kind.shape.finsFromSkin ? [] : [(kind.shape.dorsal, Float(1)), (kind.shape.anal, Float(-1))] {
            let steps = 72
            strip((0...steps).map { k in
                let s = Float(k) / Float(steps)
                let t = fin.from + (fin.to - fin.from) * s
                let edge = profile.center(t) + up * profile.halfHeight(t)
                // The membrane dips a little between the rays' tips.
                let notch = 1 - 0.06 * pow(abs(sin(s * .pi * 11)), 0.5)
                let rise = fin.height * pow(sin(.pi * s), 0.6) * notch
                let swept = fin.sweep * pow(sin(.pi * s), 0.6) * (1 - s * 0.4)
                return (SIMD3(profile.x(t), edge - up * profile.halfHeight(t) * 0.15, 0),
                        SIMD3(profile.x(t) - swept, edge + up * rise, 0))
            })
        }
        // The tail: a fan from where the body narrows to the trailing edge,
        // cupped slightly so it isn't perfectly flat.
        let tailRows = kind.shape.finsFromSkin ? -1 : 44, tailCols = 12
        let tailBase = UInt32(vertices.count)
        let baseX = profile.tailStart + 0.03
        for r in 0...max(0, tailRows) where tailRows > 0 {
            let v = Float(r) / Float(tailRows) * 2 - 1
            let fork = kind.shape.fork
            var trailing: Float = fork >= 0 ? -0.5 + fork * (1 - abs(v)) : -0.5 - fork * v * v
            // Ray tips along the trailing edge, the membrane scalloped between them.
            trailing += 0.012 * pow(abs(sin(v * .pi * 6.5)), 0.6)
            for c in 0...tailCols {
                let u = Float(c) / Float(tailCols)
                let half = kind.shape.peduncle + (kind.shape.tailHeight - kind.shape.peduncle) * pow(u, 0.7)
                let cup = 0.012 * u * u * (1 - v * v)
                vertices.append(vertex(SIMD3(baseX + (trailing - baseX) * u, profile.center(0) + v * half, cup),
                                       normal: SIMD3(0, 0, 1)))
            }
        }
        for r in 0..<UInt32(max(0, tailRows)) {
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
        if kind.shape.pectoral {
        pairedFin(at: 0.7, height: 0.38, toward: SIMD3(-1, -0.25, 0.75), length: 0.06 + h * 0.35,
                  rootWidth: 0.012 + h * 0.06, tipWidth: 0.025 + h * 0.22)
        }
        if kind.shape.pelvic {
        pairedFin(at: 0.58, height: 0.06, toward: SIMD3(-1, -0.8, 0.3), length: 0.04 + h * 0.25,
                  rootWidth: 0.01 + h * 0.06, tipWidth: 0.02 + h * 0.15)
        }

        // The eyes: a shallow glossy dome on each side, standing slightly
        // proud of the head, with the iris and pupil under the cornea.
        var eyes: [UInt32] = []
        let eye = profile.eyePlacement
        for side: Float in [1, -1] {
            let surface = profile.surface(eye.t, eye.y, side: side)
            let n = simd_normalize(SIMD3<Float>(0.18, 0.06, side))
            let u = simd_normalize(SIMD3<Float>(1, 0, 0) - n * n.x)
            let w = simd_cross(n, u) * side   // model +y on both sides
            let cap: Float = 1.05                         // half-angle of the dome, radians
            let radius = eye.radius / sin(cap)
            let center = surface - n * radius * cos(cap) * 0.55
            let rings = 10, around = 28
            let start = UInt32(vertices.count)
            for i in 0...rings {
                let a = cap * Float(i) / Float(rings)
                for j in 0...around {
                    let phi = Float(j) / Float(around) * 2 * .pi
                    let dir = u * sin(a) * cos(phi) + w * sin(a) * sin(phi) + n * cos(a) * 0.55
                    let p = center + dir * radius
                    let normal = simd_normalize(u * sin(a) * cos(phi) + w * sin(a) * sin(phi) + n * cos(a))
                    let reach = sin(a) / sin(cap)
                    vertices.append(WaterTankMeshVertex(position: p, normal: normal,
                                                        uv: SIMD2(0.5 + 0.5 * reach * cos(phi), 0.5 - 0.5 * reach * sin(phi))))
                }
            }
            for i in 0..<UInt32(rings) {
                for j in 0..<UInt32(around) {
                    let a = start + i * UInt32(around + 1) + j
                    let b = a + UInt32(around + 1)
                    eyes += side > 0 ? [a, b, a + 1, a + 1, b, b + 1] : [a, a + 1, b, a + 1, b + 1, b]
                }
            }
        }

        guard let skin = paint(kind, profile: profile), let finSkin = paintPairedFin(kind.pairedFins),
              let eyeSkin = paintEye(kind.eyeColor) else { return nil }
        let relief = normalMap(size: 1024, strength: kind.shape.relief) { profile.relief($0) }
        let finRelief = pairedFinRelief()
        return Built(name: kind.name, motion: kind.motion, vertices: vertices, parts: [
            .init(name: "Body", indices: body, skin: skin, normalMap: relief),
            .init(name: "Fins", indices: fins, skin: skin, normalMap: relief, ripples: kind.shape.ripple, gloss: 0.5,
                  twoSided: kind.shape.finsFromSkin),
            .init(name: "PairedFins", indices: paired, skin: finSkin, normalMap: finRelief, flaps: true, gloss: 0.5),
            .init(name: "Eyes", indices: eyes, skin: eyeSkin, gloss: 3)
        ].filter { !$0.indices.isEmpty })  // e.g. no paired fins when the skin shows them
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
        let a = color.alpha
        let colors = [color.copy(alpha: 0.7 * a)!, color.copy(alpha: 0.4 * a)!, color.copy(alpha: 0.18 * a)!] as CFArray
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

    /// The eye under its cornea: a fibrous iris ringed in dark, a big
    /// slightly oval pupil. u, v run across the dome, (0.5, 0.5) its centre.
    private static func paintEye(_ iris: CGColor) -> CGImage? {
        let size = 256
        guard let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.scaleBy(x: CGFloat(size), y: CGFloat(size))
        let c = CGPoint(x: 0.5, y: 0.5)
        ctx.setFillColor(CGColor(gray: 0.05, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
        // Iris: its colour, darker toward the rim, with fine radial fibres.
        let rgb = iris.components ?? [0.8, 0.6, 0.2, 1]
        let dark = CGColor(red: rgb[0] * 0.35, green: rgb[1] * 0.35, blue: rgb[2] * 0.35, alpha: 1)
        let light = CGColor(red: min(1, rgb[0] * 1.15 + 0.08), green: min(1, rgb[1] * 1.15 + 0.08),
                            blue: min(1, rgb[2] * 1.15 + 0.05), alpha: 1)
        if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [light, iris, dark] as CFArray,
                              locations: [0, 0.6, 1]) {
            ctx.saveGState()
            ctx.addEllipse(in: CGRect(x: 0.06, y: 0.06, width: 0.88, height: 0.88))
            ctx.clip()
            ctx.drawRadialGradient(g, startCenter: c, startRadius: 0.18, endCenter: c, endRadius: 0.44, options: [])
            var random = Random(state: 7)
            for k in 0..<140 {
                let a = CGFloat(k) / 140 * 2 * .pi + random.next() * 0.03
                let r0 = 0.2 + random.next() * 0.05, r1 = 0.32 + random.next() * 0.1
                ctx.setStrokeColor(CGColor(gray: random.next() < 0.5 ? 0 : 1, alpha: 0.12 + random.next() * 0.12))
                ctx.setLineWidth(0.004 + random.next() * 0.004)
                ctx.move(to: CGPoint(x: c.x + r0 * cos(a), y: c.y + r0 * sin(a)))
                ctx.addLine(to: CGPoint(x: c.x + r1 * cos(a), y: c.y + r1 * sin(a)))
                ctx.strokePath()
            }
            ctx.restoreGState()
        }
        // A dark limbal ring, then the pupil with a faint blue-black depth.
        ctx.setStrokeColor(CGColor(gray: 0, alpha: 0.6))
        ctx.setLineWidth(0.04)
        ctx.strokeEllipse(in: CGRect(x: 0.08, y: 0.08, width: 0.84, height: 0.84))
        if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                              colors: [CGColor(red: 0.04, green: 0.06, blue: 0.1, alpha: 1),
                                       CGColor(red: 0, green: 0, blue: 0, alpha: 1)] as CFArray, locations: [0, 1]) {
            ctx.saveGState()
            ctx.addEllipse(in: CGRect(x: 0.5 - 0.21, y: 0.5 - 0.19, width: 0.42, height: 0.38))
            ctx.clip()
            ctx.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: 0.21, options: [])
            ctx.restoreGState()
        }
        return ctx.makeImage()
    }

    /// Fine ridges along a paired fin's rays, as a normal map.
    private static func pairedFinRelief() -> CGImage? {
        normalMap(width: 256, height: 128, strength: 6) { ctx in
            ctx.scaleBy(x: 256, y: 128)
            ctx.setStrokeColor(CGColor(gray: 0.75, alpha: 1))
            ctx.setLineWidth(0.02)
            for k in 0...11 {
                let v = 0.1 + 0.8 * CGFloat(k) / 11
                ctx.move(to: CGPoint(x: 0, y: 0.5 + (v - 0.5) * 0.5))
                ctx.addQuadCurve(to: CGPoint(x: 1, y: v), control: CGPoint(x: 0.5, y: 0.5 + (v - 0.5) * 0.85))
            }
            ctx.strokePath()
        }
    }

    /// Paints a height map (grey, 0.5 = flat; `draw` gets a context in model
    /// units for the square ones) and turns it into a normal map: x along the
    /// image's width, y up it, z out of the surface.
    private static func normalMap(size: Int, strength: Float, draw: (CGContext) -> Void) -> CGImage? {
        normalMap(width: size, height: size, strength: strength) { ctx in
            ctx.translateBy(x: CGFloat(size) / 2, y: CGFloat(size) / 2)
            ctx.scaleBy(x: CGFloat(size), y: CGFloat(size))
            draw(ctx)
        }
    }

    private static func normalMap(width: Int, height: Int, strength: Float, draw: (CGContext) -> Void) -> CGImage? {
        guard let gray = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                   space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue),
              let out = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        gray.setFillColor(CGColor(gray: 0.5, alpha: 1))
        gray.fill(CGRect(x: 0, y: 0, width: width, height: height))
        gray.saveGState()
        draw(gray)
        gray.restoreGState()
        guard let h = gray.data?.assumingMemoryBound(to: UInt8.self),
              let n = out.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        // Memory rows run top to bottom, so "up" is toward the previous row.
        func at(_ x: Int, _ y: Int) -> Float {
            Float(h[min(height - 1, max(0, y)) * width + min(width - 1, max(0, x))]) / 255
        }
        for y in 0..<height {
            for x in 0..<width {
                let dx = (at(x + 1, y) - at(x - 1, y)) * 0.5
                let dy = (at(x, y - 1) - at(x, y + 1)) * 0.5
                let v = simd_normalize(SIMD3(-dx * strength, -dy * strength, 1))
                let i = (y * width + x) * 4
                n[i] = UInt8((v.x * 0.5 + 0.5) * 255)
                n[i + 1] = UInt8((v.y * 0.5 + 0.5) * 255)
                n[i + 2] = UInt8((v.z * 0.5 + 0.5) * 255)
                n[i + 3] = 255
            }
        }
        return out.makeImage()
    }

    /// A skin image from the app's resources, drawn to fill the model's
    /// square (as the skin is projected: nose at the right edge).
    private static func photo(_ name: String) -> CGImage? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "png"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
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

        var tailStart: Float { shape.tailStart }

        func x(_ t: Float) -> Float { tailStart + (shape.nose - tailStart) * t }

        /// The traced outline's top and bottom at `t`, if there is one.
        private func traced(_ t: Float) -> (top: Float, bottom: Float)? {
            guard let points = shape.traced, let first = points.first, let last = points.last else { return nil }
            let px = x(t)
            if px <= first.x { return (first.y, first.z) }
            if px >= last.x { return (last.y, last.z) }
            let i = points.firstIndex { $0.x >= px } ?? points.count - 1
            let a = points[i - 1], b = points[i]
            // Smoothstep between the traced points, so the outline has no corners.
            var f = (px - a.x) / max(1e-5, b.x - a.x)
            f = f * f * (3 - 2 * f)
            return (a.y + (b.y - a.y) * f, a.z + (b.z - a.z) * f)
        }

        func halfHeight(_ t: Float) -> Float {
            if let edge = traced(t) {
                // Round the very tip of the snout off.
                let tip = min(1, (1 - t) * 14).squareRoot()
                return max(0.004, (edge.top - edge.bottom) / 2 * max(0.15, tip))
            }
            let a = log(0.5) / log(max(0.05, min(0.95, shape.deepest)))
            let arc = max(0, sin(.pi * pow(t, a)))
            // In front of the deepest point the head rounds off rather than
            // coming to a point: a smaller power makes a blunter nose.
            let front = max(0, min(1, (t - shape.deepest) / max(0.05, 1 - shape.deepest)))
            let power = 0.75 - 0.3 * shape.snout * front * front
            return shape.height * pow(arc, power) + shape.peduncle * pow(1 - t, 3)
        }

        /// The body's midline: the nose sits a little low, like most fish.
        func center(_ t: Float) -> Float {
            if let edge = traced(t) { return (edge.top + edge.bottom) / 2 }
            return -0.012 * t * t
        }

        func thickness(_ t: Float) -> Float {
            let w = shape.thickness * (0.55 + 0.45 * sin(.pi * min(1, t * 1.15)))
            guard shape.traced != nil else { return w }
            // A traced body thins to almost nothing where it meets its flat
            // tail, so there's no step between the two.
            let f = min(1, t / 0.16)
            return w * (0.12 + 0.88 * f * f * (3 - 2 * f))
        }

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

        /// The scales, tail first, so drawing them in order overlaps them as
        /// on a fish: each covers the front of the one behind it, leaving
        /// its rounded back edge showing. Rows follow the body's outline, so
        /// the scales shrink toward the tail, back and belly; `strength`
        /// fades them out over the head, which has none.
        func scales() -> [(center: CGPoint, radius: CGFloat, strength: CGFloat)] {
            let rows = max(6, Int((2 * shape.height / (shape.scale * 0.62)).rounded()))
            let length = shape.nose - tailStart
            var result: [(CGPoint, CGFloat, CGFloat)] = []
            var columns: [[(CGPoint, CGFloat, CGFloat)]] = []
            for row in 0..<rows {
                let s = (Float(row) + 0.5) / Float(rows)
                var column: [(CGPoint, CGFloat, CGFloat)] = []
                var random = Random(state: UInt64(row * 7919 + 17))
                var t: Float = row % 2 == 0 ? 0.005 : 0.005 + shape.scale * 0.5 / length
                while t < 0.82 {
                    let jitter = Float(random.next() - 0.5) * 0.25
                    let local = 0.5 + 0.5 * halfHeight(t) / shape.height
                    let step = shape.scale * local
                    let across = 2 * halfHeight(t) / Float(rows)
                    let radius = CGFloat(0.7 * max(step, across))
                    let strength = CGFloat(max(0, min(1, (0.8 - t) / 0.08)))
                    let sJitter = Float(random.next() - 0.5) * 0.15 / Float(rows)
                    column.append((point(t + jitter * step / length, s + sJitter), radius, strength))
                    t += step / length
                }
                columns.append(column)
            }
            // Tail to head across all the rows at once.
            for column in columns { result += column }
            return result.sorted { $0.0.x < $1.0.x }
        }

        /// Where the eye sits: along the body, its height (−1 belly … 1 back), and its radius.
        var eyePlacement: (t: Float, y: Float, radius: Float) {
            if let eye = shape.eye { return (eye.x, eye.y, eye.z) }
            return (0.89, 0.22, max(0.017, shape.height * 0.14))
        }

        /// The body's height map, for its normal map: overlapping scales,
        /// the gill cover's edge, the lateral line's pores and the fins' rays.
        func relief(_ ctx: CGContext) {
            ctx.saveGState()
            ctx.addPath(outline)
            ctx.clip()
            for scale in scales() where scale.strength > 0 && shape.bony {
                // Like shingles: each scale rises gently toward its exposed
                // back edge, which then steps down onto the next one.
                let c = scale.center, r = scale.radius
                let k = scale.strength
                let colors = [CGColor(gray: 0.5 - 0.06 * k, alpha: 1), CGColor(gray: 0.5 + 0.08 * k, alpha: 1)] as CFArray
                if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceGray(), colors: colors, locations: [0, 1]) {
                    ctx.saveGState()
                    ctx.addEllipse(in: CGRect(x: c.x - r, y: c.y - r * 0.9, width: 2 * r, height: 1.8 * r))
                    ctx.clip()
                    ctx.drawLinearGradient(g, start: CGPoint(x: c.x + r, y: c.y), end: CGPoint(x: c.x - r * 0.9, y: c.y),
                                           options: [.drawsAfterEndLocation])
                    ctx.restoreGState()
                }
            }
            // The head is smooth.
            let smooth = [CGColor(gray: 0.5, alpha: 0), CGColor(gray: 0.5, alpha: 1)] as CFArray
            if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceGray(), colors: smooth, locations: [0, 1]) {
                ctx.drawLinearGradient(g, start: CGPoint(x: CGFloat(x(0.74)), y: 0), end: CGPoint(x: CGFloat(x(0.8)), y: 0),
                                       options: [.drawsAfterEndLocation])
            }
            if shape.bony {
            // The gill cover: a raised edge with a groove behind it.
            let gill = CGMutablePath()
            gill.move(to: point(0.8, 1.02))
            gill.addCurve(to: point(0.77, -0.02), control1: point(0.74, 0.72), control2: point(0.72, 0.3))
            ctx.setLineCap(.round)
            ctx.setStrokeColor(CGColor(gray: 0.3, alpha: 1))
            ctx.setLineWidth(0.006)
            ctx.addPath(gill)
            ctx.strokePath()
            ctx.translateBy(x: 0.005, y: 0)
            ctx.setStrokeColor(CGColor(gray: 0.68, alpha: 1))
            ctx.setLineWidth(0.004)
            ctx.addPath(gill)
            ctx.strokePath()
            ctx.translateBy(x: -0.005, y: 0)
            // The lateral line's pores.
            ctx.setFillColor(CGColor(gray: 0.3, alpha: 1))
            for k in 0..<40 {
                let t = 0.05 + 0.68 * Float(k) / 40
                let p = point(t, 0.68 + 0.08 * t)
                ctx.fillEllipse(in: CGRect(x: p.x - 0.0028, y: p.y - 0.002, width: 0.0056, height: 0.004))
            }
            }
            ctx.restoreGState()

            // Fin rays stand out from the membrane between them (a photo
            // skin's fins don't follow the painted rays, so not on one).
            guard shape.paintedDetails else { return }
            ctx.saveGState()
            ctx.addRect(CGRect(x: -0.5, y: -0.5, width: 1, height: 1))
            ctx.addPath(outline)
            ctx.clip(using: .evenOdd)
            strokeRays(ctx, color: CGColor(gray: 0.72, alpha: 1), width: 0.004)
            ctx.restoreGState()
        }

        /// The median fins' rays: the dorsal and anal fins' fanning out from
        /// inside the body, the tail's from where it joins.
        func strokeRays(_ ctx: CGContext, color: CGColor, width: CGFloat) {
            ctx.setLineWidth(width)
            ctx.setLineCap(.round)
            ctx.setStrokeColor(color)
            ctx.saveGState()
            ctx.clip(to: CGRect(x: CGFloat(tailStart + 0.02), y: -0.5, width: 1, height: 1))
            let hub = point(0.45, 0.5)
            for k in 0..<90 {
                let a = CGFloat(k) / 90 * 2 * .pi
                ctx.move(to: hub)
                ctx.addLine(to: CGPoint(x: hub.x + 0.7 * cos(a), y: hub.y + 0.7 * sin(a)))
            }
            ctx.strokePath()
            ctx.restoreGState()
            ctx.saveGState()
            ctx.clip(to: CGRect(x: -0.5, y: -0.5, width: CGFloat(0.5 + tailStart + 0.04), height: 1))
            let root = CGPoint(x: CGFloat(tailStart + 0.06), y: CGFloat(center(0)))
            for k in 0...26 {
                let a = CGFloat.pi + (CGFloat(k) / 26 - 0.5) * 1.6
                ctx.move(to: root)
                ctx.addLine(to: CGPoint(x: root.x + 0.4 * cos(a), y: root.y + 0.4 * sin(a)))
            }
            ctx.strokePath()
            ctx.restoreGState()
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

            if shape.paintedDetails {
                strokeRays(ctx, color: CGColor(gray: 0, alpha: 0.2), width: 0.0028)
            }

            // Clearer toward the edges: take away some alpha farther out.
            ctx.setBlendMode(.destinationOut)
            let clearing = CGFloat(shape.finClearing ?? (shape.paintedDetails ? 1 : 0.5))
            let fade = [CGColor(gray: 0, alpha: 0.12 * clearing), CGColor(gray: 0, alpha: 0.5 * clearing)] as CFArray
            if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceGray(), colors: fade, locations: [0, 1]) {
                ctx.drawRadialGradient(g, startCenter: point(0.5, 0.5), startRadius: CGFloat(shape.height),
                                       endCenter: point(0.5, 0.5), endRadius: 0.75,
                                       options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            }
            ctx.restoreGState()
        }

        /// Everything painted over the body's own colours, clipped to it.
        private func finishBody(_ ctx: CGContext) {
            // Only over what's painted: where the body's outline reaches past
            // a photo skin's edge, the tints must not show on the empty texture.
            ctx.setBlendMode(.sourceAtop)
            var random = Random(state: UInt64(bitPattern: Int64(shape.height * 1e6 + shape.thickness * 1e4)))

            // Soft mottling, so the colour isn't perfectly flat.
            for _ in 0..<(shape.paintedDetails ? 70 : 0) {
                let t = Float(random.next()), s = Float(random.next())
                let c = point(t, s)
                let r = CGFloat(shape.height) * (0.15 + 0.3 * random.next())
                let blob = [CGColor(gray: random.next() < 0.5 ? 0 : 1, alpha: 0.06), CGColor(gray: 0.5, alpha: 0)] as CFArray
                if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceGray(), colors: blob, locations: [0, 1]) {
                    ctx.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: r, options: [])
                }
            }

            // Scales: each one's exposed back edge a little darker, its
            // middle a touch lighter (the relief map does the rest).
            for scale in shape.bony ? scales() : [] {
                let c = scale.center, r = scale.radius
                let k = scale.strength * CGFloat(shape.relief / 9)
                ctx.setStrokeColor(CGColor(gray: 0, alpha: 0.1 * k))
                ctx.setLineWidth(r * 0.16)
                ctx.addArc(center: c, radius: r * 0.92, startAngle: .pi * 0.6, endAngle: .pi * 1.4, clockwise: false)
                ctx.strokePath()
                ctx.setFillColor(CGColor(gray: 1, alpha: 0.035 * k))
                ctx.fillEllipse(in: CGRect(x: c.x - r * 0.6, y: c.y - r * 0.35, width: r * 0.8, height: r * 0.7))
            }

            // A photo skin has its own markings and shading.
            guard shape.paintedDetails else { return }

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
            let place = eyePlacement
            let c = CGPoint(x: CGFloat(x(place.t)), y: CGFloat(center(place.t) + halfHeight(place.t) * place.y))
            let r = CGFloat(place.radius)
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
