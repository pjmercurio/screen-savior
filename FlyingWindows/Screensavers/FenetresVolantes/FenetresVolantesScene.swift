import Foundation
import simd

/// The pure math of Fenêtres Volantes: given the time, the pull-back
/// amount and the settings, produce exactly what the original Quartz
/// Composer composition (FenetresVolantes.qtz) drew that frame, in the
/// same order — no Metal here, so it can be reasoned about (and tested)
/// on its own.
///
/// Every formula is transcribed from the composition's patch graph
/// (evaluated symbolically from its Math / LFO / Interpolation patches),
/// and the Quartz Composer primitives were measured to pin down their
/// exact behaviour:
/// - LFO (sine): `offset + amplitude·sin(2π·t/period + phase°)`; period 0 → offset.
/// - Interpolation 3 = quadratic in-out, 7 = exponential in `2^(10(x−1))`.
/// - Coordinates: x spans −1…1 across the width, y spans ±1/aspect;
///   the camera sits at z = √3 (60° horizontal field of view).
/// - Sprites rotate X then Y about their centre, are depth-sorted only by
///   draw order (read-only depth), and are lit GL-style with the sprite
///   colour as the material.
enum FenetresVolantesScene {

    enum Blend { case replace, over, add }

    enum Source: Equatable {
        case desktop
        case window(Int)     // index into `Input.windows`
        case sheen
    }

    /// One textured, possibly lit, rectangle in the 3D scene.
    struct Sprite {
        var source: Source
        var center: SIMD3<Float>
        var size: SIMD2<Float>
        var rotationX: Float     // degrees
        var rotationY: Float     // degrees
        var color: SIMD4<Float>  // straight (not premultiplied)
        var blend: Blend
        var lit: Bool
    }

    /// A screen-space vertical gradient (top → middle → bottom) covering
    /// y from `topY` to `bottomY` in normalized device coordinates.
    struct Gradient {
        var top: SIMD4<Float>
        var middle: SIMD4<Float>
        var bottom: SIMD4<Float>
        var topY: Float = 1
        var bottomY: Float = -1
        var blend: Blend
    }

    enum Item {
        case sprite(Sprite)
        case gradient(Gradient)
    }

    struct Window {
        /// Top-left origin of the window, relative to the screen's top-left, in points.
        var origin: SIMD2<Float>
        var size: SIMD2<Float>
    }

    struct Input {
        var screenSize: SIMD2<Float>          // points
        var hasDesktop: Bool
        var windows: [Window]                 // back-to-front: last is frontmost
        var velocity: Float                   // 1…10
        var displayGradient: Bool
        var backgroundFlies: Bool
        var realisticReflection: Bool
    }

    /// The lighting the window sprites are drawn under (QC Lighting patch).
    struct Lighting {
        var ambient: Float
        var light1Color: Float
        var light2Color: Float
        static let light1Position = SIMD3<Float>(-2, 2, 2)
        static let light2Position = SIMD3<Float>(2, -2, 2)
        static let attenuation: Float = 0.01
    }

    // MARK: Quartz Composer primitives

    static func lfo(period: Float, phase: Float, time: Float) -> Float {
        guard period != 0 else { return 0 }
        return sin(2 * .pi * time / period + phase * .pi / 180)
    }

    /// Interpolation patch, type 3 (quadratic in-out).
    static func easeQuadInOut(_ x: Float) -> Float {
        let x = min(max(x, 0), 1)
        return x < 0.5 ? 2 * x * x : 1 - 2 * (1 - x) * (1 - x)
    }

    /// Interpolation patch, type 7 (exponential in).
    static func easeExpoIn(_ x: Float) -> Float {
        let x = min(max(x, 0), 1)
        return x <= 0 ? 0 : pow(2, 10 * (x - 1))
    }

    private static func clamp01(_ x: Float) -> Float { min(max(x, 0), 1) }

    // MARK: Frame

    /// Everything drawn for one frame, in the original's draw order.
    /// `time` drives the LFOs (seconds since the show started); `recul`
    /// (0…1) is the pull-back amount — 0 is the untouched screen.
    static func frame(input: Input, time t: Float, recul: Float) -> (items: [Item], lighting: Lighting) {
        let r = clamp01(recul)
        let aspect = input.screenSize.x / input.screenSize.y
        let screenHeightUnits = 2 / aspect

        // NombreDeFenetres counts the desktop as entry 0.
        let n = Float(min(input.windows.count + 1, 15))
        let v = input.velocity
        let g: Float = input.displayGradient ? 1 : 0

        let vc = pow(11 - v, 4) / 4000 + (11 - v) / 6   // window LFO period scale
        let vb = (11 - v) * 3                           // desktop LFO period scale
        let depth = (n / 15) * -7 - 5                   // ProfondeurZ (Zmultiply = 1)
        let e3 = easeQuadInOut(r)
        let e7 = easeExpoIn(r)

        var early: [Item] = []   // realistic reflections, drawn under the floor gradients
        var late: [Item] = []    // the desktop and windows themselves

        // MARK: Desktop

        if input.hasDesktop {
            let z = (depth - 1) * e3
            let lum = 1 + z / 16

            var x: Float = 0, y: Float = 0, rx: Float = 0, ry: Float = 0
            var reflY: Float, reflYRealistic: Float
            if input.backgroundFlies {
                x = 4 * lfo(period: vb * 6, phase: 0, time: t) * r
                let flyY = (0.5 + 0.5 * lfo(period: vb * 4, phase: 360 * lfo(period: vb * 4, phase: 0, time: t), time: t)
                            + hypot(2, screenHeightUnits) / 2) * r
                y = flyY - 0.5 * r
                rx = 180 * lfo(period: 6 * vb, phase: 0, time: t) * r
                ry = 40 * lfo(period: 3 * vb, phase: 360 * lfo(period: 3 * vb, phase: 0, time: t), time: t) * r
                reflY = -flyY - 0.5 * r
                reflYRealistic = -flyY - (0.5 * r + (1 - r) * 2)
            } else {
                if n == 1 {   // nothing else on screen: let the desktop sway on its own
                    x = 2 * lfo(period: vb, phase: 0, time: t) * r
                    ry = 2 * lfo(period: vb, phase: 0, time: t) * -10 * r
                }
                reflY = -screenHeightUnits
                reflYRealistic = -screenHeightUnits
            }
            let reflRX = input.backgroundFlies ? 180 - rx : 180
            let reflRY = -ry
            let size = SIMD2<Float>(2, screenHeightUnits)

            if input.realisticReflection {
                early.append(.sprite(Sprite(source: .desktop, center: [x, reflYRealistic, z], size: size,
                                            rotationX: reflRX, rotationY: reflRY,
                                            color: [g == 1 ? lum : 1, g == 1 ? lum : 1, g == 1 ? lum : 1,
                                                    g == 1 ? (1 + r) / 2 : 1],
                                            blend: .replace, lit: false)))
                if !input.backgroundFlies {
                    // The floor: transparent at the horizon to black by
                    // three-quarters of the way down, fading in with R.
                    early.append(.gradient(Gradient(top: [0, 0, 0, 0], middle: [0, 0, 0, r], bottom: [0, 0, 0, r],
                                                    topY: 0, bottomY: -1, blend: .over)))
                }
            }

            late.append(.sprite(Sprite(source: .desktop, center: [x, y, z], size: size, rotationX: rx, rotationY: ry,
                                       color: [lum, lum, lum, 1], blend: .over, lit: false)))
            if !input.realisticReflection {
                let alpha = (screenHeightUnits + (reflY / 2 - 0.2)) * (input.backgroundFlies ? e7 : e3)
                late.append(.sprite(Sprite(source: .desktop, center: [x, reflY, z], size: size,
                                           rotationX: reflRX, rotationY: reflRY,
                                           color: [lum, lum, lum, clamp01(alpha)], blend: .over, lit: false)))
            }
            if !input.backgroundFlies {
                late.append(.sprite(Sprite(source: .sheen, center: [x, 0, z], size: size, rotationX: 0, rotationY: ry,
                                           color: [1, 1, 1, 0.25 * r], blend: .add, lit: false)))
            }
        }

        // MARK: Windows (iterator index i = 1…n−1; index 0 is the desktop slot)

        for (k, window) in input.windows.prefix(14).enumerated() {
            let i = Float(k + 1)
            let w = window.size.x / input.screenSize.x * 2
            let h = window.size.y / input.screenSize.x * 2
            let xRel = -1 + 2 * (window.origin.x + window.size.x / 2) / input.screenSize.x
            let posYRel = 1 - 2 * (window.origin.y + window.size.y / 2) / input.screenSize.y
            let yRel = posYRel / aspect
            let halfDiagonal = hypot(w, h) / 2

            let a = (i / n - 1) * ((n / 15) * -2 - 0.5)
            let flyY = (a + a * lfo(period: ((i + 1) * 13 + 10) * vc, phase: 360 / n * i, time: t) + halfDiagonal) * r
                + yRel * (1 - r)
            let x = (n / 5 + 1) * lfo(period: ((i + 1) * 10 + 10) * vc, phase: -360 / n * i, time: t) * r + xRel
            let y = flyY - 0.5 * r
            let rx = 180 * lfo(period: 100 * vc, phase: i * 33, time: t) * r
            let ry = 40 * lfo(period: 75 * vc, phase: 100 * lfo(period: 50, phase: i * 37, time: t), time: t) * r
            let z = ((n - i - 1) * (depth / n) - 1) * r
            let lum = 1 + ((0.75 / n) * i + 0.25 - 1) * e3

            let reflY = -flyY - (0.5 * r + (1 - r) * ((2 - posYRel) * 1.3))
            let size = SIMD2<Float>(w, h)

            if input.realisticReflection {
                early.append(.sprite(Sprite(source: .window(k), center: [x, reflY, z], size: size,
                                            rotationX: 180 - rx, rotationY: -ry,
                                            color: [lum, lum, lum, 1], blend: .over, lit: true)))
            } else {
                let m = (screenHeightUnits / 8 + 1.3 + (reflY / (0.5 * (1 - g) + 2.5) - 0.4)) * e7
                let shade = (m * (1 - g) * 0.5 + 0.5 * g) * lum
                late.append(.sprite(Sprite(source: .window(k), center: [x, reflY, z], size: size,
                                           rotationX: 180 - rx, rotationY: -ry,
                                           color: [clamp01(shade), clamp01(shade), clamp01(shade), clamp01(m * g + (1 - g))],
                                           blend: .over, lit: true)))
            }
            late.append(.sprite(Sprite(source: .window(k), center: [x, y, z], size: size, rotationX: rx, rotationY: ry,
                                       color: [lum, lum, lum, 1], blend: .over, lit: true)))
        }

        // MARK: Assemble in the composition's layer order

        var items = early
        // Two identical black floor gradients (darken the realistic reflections).
        let floorShade = Gradient(top: [0, 0, 0, 0], middle: [0, 0, 0, 0], bottom: [0, 0, 0, r], blend: .over)
        items.append(.gradient(floorShade))
        items.append(.gradient(floorShade))
        if input.displayGradient {
            items.append(.gradient(Gradient(top: [0, 0, 0, 0], middle: [0, 0, 0, 0], bottom: [1, 1, 1, 0.33], blend: .add)))
        }
        items += late

        let lighting = Lighting(ambient: 1 - 0.9 * r, light1Color: 0.802419 * r, light2Color: 0.826108 * r)
        return (items, lighting)
    }
}
