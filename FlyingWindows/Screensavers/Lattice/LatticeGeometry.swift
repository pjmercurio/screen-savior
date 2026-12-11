import Cocoa
import simd

/// Vertex layout for torus meshes: position, normal, UV (used by the
/// uv-textured modes), a baked-in per-torus random color (used by the
/// solid-color mode and as a tint for alpha-only textures), and a
/// per-torus texture layer index (0 or 1 — used by the "ind" mode, which
/// randomly picks one of two textures per torus, matching the original's
/// `texture_id[rsRandi(2)]`).
struct LatticeVertex {
    var x: Float, y: Float, z: Float
    var nx: Float, ny: Float, nz: Float
    var u: Float, v: Float
    var r: Float, g: Float, b: Float
    var texLayer: Float
}

/// One of the 20 pre-built "lattice cell" meshes (NUMOBJECTS in the
/// original) — each a random arrangement of up to 6 tori. Grid positions
/// are assigned one of these 20 variants at startup, matching the
/// original's `lattice[i][j][k] = list_base + rsRandi(NUMOBJECTS)`.
struct LatticeVariant {
    var vertices: [LatticeVertex] = []
    var indices: [UInt32] = []
}

enum LatticeGeometry {

    static let numVariants = 20

    /// Generates one torus's geometry (as an indexed triangle mesh — the
    /// original used GL_TRIANGLE_STRIP display lists, but the underlying
    /// shape is the same math) and appends it, pre-transformed, into the
    /// shared vertex/index arrays for a lattice variant.
    ///
    /// `smooth` selects smooth vs. faceted shading, exactly like the
    /// original's `glShadeModel(GL_SMOOTH/GL_FLAT)` toggle, by choosing
    /// which angle each triangle's normals are sampled at.
    static func appendTorus(to variant: inout LatticeVariant, transform: simd_float4x4,
                             smooth: Bool, longitude: Int, latitude: Int,
                             centerRadius: Float, thickRadius: Float,
                             color: SIMD3<Float>, texLayer: Float) {
        let normalMatrix = simd_float3x3(
            SIMD3<Float>(transform.columns.0.x, transform.columns.0.y, transform.columns.0.z),
            SIMD3<Float>(transform.columns.1.x, transform.columns.1.y, transform.columns.1.z),
            SIMD3<Float>(transform.columns.2.x, transform.columns.2.y, transform.columns.2.z)
        )

        let ustep = Float(Int(centerRadius / thickRadius + 0.5)) / Float(longitude)
        let vstep = 1.0 / Float(latitude)
        let baseIndex = UInt32(variant.vertices.count)

        // latitude = rings around the tube's cross-section, longitude =
        // segments around the tube's big loop — matches the original.
        for i in 0..<latitude {
            let theta1 = Float.pi * 2 * Float(i) / Float(latitude)
            let theta2 = Float.pi * 2 * Float(i + 1) / Float(latitude)
            var cosTheta1 = cos(theta1), sinTheta1 = sin(theta1)
            var cosTheta2 = cos(theta2), sinTheta2 = sin(theta2)
            let r1 = centerRadius + thickRadius * cosTheta1
            let r2 = centerRadius + thickRadius * cosTheta2
            let z1 = thickRadius * sinTheta1
            let z2 = thickRadius * sinTheta2
            if !smooth {
                let thetaMid = Float.pi * 2 * (Float(i) + 0.5) / Float(latitude)
                cosTheta1 = cos(thetaMid); sinTheta1 = sin(thetaMid)
                cosTheta2 = cosTheta1; sinTheta2 = sinTheta1
            }

            let v1 = Float(i) * vstep
            let v2 = Float(i + 1) * vstep

            for j in 0...longitude {
                let jw = j % longitude
                let phi = Float.pi * 2 * Float(jw) / Float(longitude)
                var cosPhi = cos(phi), sinPhi = sin(phi)
                if !smooth {
                    let phiMid = Float.pi * 2 * (Float(jw) - 0.5) / Float(longitude)
                    cosPhi = cos(phiMid); sinPhi = sin(phiMid)
                }
                let u = ustep * Float(j)

                let posA = SIMD4<Float>(cosPhi * r1, sinPhi * r1, z1, 1)
                let nrmA = SIMD3<Float>(cosTheta1 * cosPhi, cosTheta1 * sinPhi, sinTheta1)
                let posB = SIMD4<Float>(cosPhi * r2, sinPhi * r2, z2, 1)
                let nrmB = SIMD3<Float>(cosTheta2 * cosPhi, cosTheta2 * sinPhi, sinTheta2)

                let worldA = transform * posA
                let worldNA = normalize(normalMatrix * nrmA)
                let worldB = transform * posB
                let worldNB = normalize(normalMatrix * nrmB)

                variant.vertices.append(LatticeVertex(x: worldA.x, y: worldA.y, z: worldA.z,
                                                        nx: worldNA.x, ny: worldNA.y, nz: worldNA.z,
                                                        u: u, v: v1, r: color.x, g: color.y, b: color.z, texLayer: texLayer))
                variant.vertices.append(LatticeVertex(x: worldB.x, y: worldB.y, z: worldB.z,
                                                        nx: worldNB.x, ny: worldNB.y, nz: worldNB.z,
                                                        u: u, v: v2, r: color.x, g: color.y, b: color.z, texLayer: texLayer))
            }
        }

        // Two rows of (longitude+1) vertices per ring; stitch into triangles.
        let rowStride = UInt32((longitude + 1) * 2)
        for i in 0..<latitude {
            let rowBase = baseIndex + UInt32(i) * rowStride
            for j in 0..<longitude {
                let a = rowBase + UInt32(j) * 2       // (i, j) low
                let b = rowBase + UInt32(j) * 2 + 1   // (i, j) high
                let c = rowBase + UInt32(j + 1) * 2       // (i, j+1) low
                let d = rowBase + UInt32(j + 1) * 2 + 1   // (i, j+1) high
                variant.indices.append(contentsOf: [a, b, c])
                variant.indices.append(contentsOf: [b, d, c])
            }
        }
    }

    /// Ports makeLatticeObjects: builds all 20 variants, each a random
    /// arrangement of up to 6 tori positioned/rotated in a cube pattern,
    /// present or absent per `density`.
    static func makeVariants(settings: LatticeSettings) -> [LatticeVariant] {
        let thick = Float(settings.thickness) * 0.001
        let centerRadius = 0.36 - thick
        let longitude = max(settings.longitude, 3)
        let latitude = max(settings.latitude, 3)
        let density = settings.density
        let usesTwoTextureLayers = settings.texture == 1

        // Six torus "slots" arranged in a cube pattern — position, an
        // optional random flip axis/angle, matching the original exactly.
        struct Slot {
            let translate: SIMD3<Float>
            let flipAxis: SIMD3<Float>
            let flipAngles: [Float] // choose one at random (matches rsRandi(2) branches)
        }
        let slots: [Slot] = [
            Slot(translate: SIMD3<Float>(-0.25, -0.25, -0.25), flipAxis: SIMD3<Float>(1, 0, 0), flipAngles: [0, 180]),
            Slot(translate: SIMD3<Float>(0.25, -0.25, -0.25), flipAxis: SIMD3<Float>(1, 0, 0), flipAngles: [90, -90]),
            Slot(translate: SIMD3<Float>(0.25, -0.25, 0.25), flipAxis: SIMD3<Float>(0, 1, 0), flipAngles: [90, -90]),
            Slot(translate: SIMD3<Float>(0.25, 0.25, 0.25), flipAxis: SIMD3<Float>(1, 0, 0), flipAngles: [0, 180]),
            Slot(translate: SIMD3<Float>(-0.25, 0.25, 0.25), flipAxis: SIMD3<Float>(1, 0, 0), flipAngles: [90, -90]),
            Slot(translate: SIMD3<Float>(-0.25, 0.25, -0.25), flipAxis: SIMD3<Float>(0, 1, 0), flipAngles: [90, -90])
        ]

        var variants: [LatticeVariant] = []
        var d = 0
        for _ in 0..<numVariants {
            var variant = LatticeVariant()
            for slot in slots {
                if d < density {
                    let angle = slot.flipAngles.randomElement()! * .pi / 180
                    let rotation = simd_float4x4(latticeRotationAngle: angle, axis: slot.flipAxis)
                    let translation = latticeTranslation(slot.translate)
                    let transform = translation * rotation
                    let color = SIMD3<Float>(Float.random(in: 0...1), Float.random(in: 0...1), Float.random(in: 0...1))
                    let layer: Float = usesTwoTextureLayers ? Float(Int.random(in: 0...1)) : 0
                    appendTorus(to: &variant, transform: transform, smooth: settings.smooth,
                                longitude: longitude, latitude: latitude,
                                centerRadius: centerRadius, thickRadius: thick, color: color, texLayer: layer)
                }
                d = (d + 37) % 100
            }
            variants.append(variant)
        }
        return variants
    }

    // MARK: Navigation data (ported verbatim from the original)

    /// 10 border-crossing points/directions the camera's flight path can
    /// pass through: 6 axis-aligned (indices 0-5, two per axis) and 4
    /// diagonal (indices 6-9). Each row is (x, y, z, dx, dy, dz).
    static let borderPoints: [[Float]] = [
        [0.5, -0.25, 0.25, 1, 0, 0],
        [0.5, 0.25, -0.25, 1, 0, 0],
        [-0.25, 0.5, 0.25, 0, 1, 0],
        [0.25, 0.5, -0.25, 0, 1, 0],
        [-0.25, -0.25, 0.5, 0, 0, 1],
        [0.25, 0.25, 0.5, 0, 0, 1],
        [0.5, -0.5, -0.5, 1, -1, -1],
        [0.5, 0.5, -0.5, 1, 1, -1],
        [0.5, -0.5, 0.5, 1, -1, 1],
        [0.5, 0.5, 0.5, 1, 1, 1]
    ]

    /// For each of the 20 border "approach" states (0-9 positive
    /// direction, 10-19 negative), the up-to-6 borders that are valid
    /// next choices — keeps the flight path graph-connected rather than
    /// picking arbitrary directions. Ported verbatim.
    static let transitions: [[Int]] = [
        [1, 2, 12, 4, 14, 8],
        [0, 3, 15, 7, 7, 7],
        [3, 4, 14, 0, 7, 16],
        [2, 1, 15, 7, 7, 7],
        [5, 10, 12, 17, 17, 17],
        [4, 3, 13, 11, 9, 17],
        [12, 4, 10, 17, 17, 17],
        [2, 0, 14, 8, 16, 19],
        [1, 3, 15, 7, 7, 7],
        [4, 10, 12, 17, 17, 17],
        [11, 4, 12, 17, 17, 17],
        [10, 5, 15, 13, 17, 18],
        [13, 10, 4, 17, 17, 17],
        [12, 1, 11, 5, 6, 17],
        [15, 2, 12, 0, 7, 19],
        [14, 3, 1, 7, 7, 7],
        [3, 1, 15, 7, 7, 7],
        [5, 11, 13, 6, 9, 18],
        [10, 4, 12, 17, 17, 17],
        [15, 1, 3, 7, 7, 7]
    ]
}

private func latticeTranslation(_ t: SIMD3<Float>) -> simd_float4x4 {
    simd_float4x4(columns: (
        SIMD4<Float>(1, 0, 0, 0),
        SIMD4<Float>(0, 1, 0, 0),
        SIMD4<Float>(0, 0, 1, 0),
        SIMD4<Float>(t.x, t.y, t.z, 1)
    ))
}

private extension simd_float4x4 {
    init(latticeRotationAngle angle: Float, axis: SIMD3<Float>) {
        let c = cos(angle), s = sin(angle)
        let a = normalize(axis)
        let t = 1 - c
        self = simd_float4x4(columns: (
            SIMD4<Float>(t * a.x * a.x + c, t * a.x * a.y + s * a.z, t * a.x * a.z - s * a.y, 0),
            SIMD4<Float>(t * a.x * a.y - s * a.z, t * a.y * a.y + c, t * a.y * a.z + s * a.x, 0),
            SIMD4<Float>(t * a.x * a.z + s * a.y, t * a.y * a.z - s * a.x, t * a.z * a.z + c, 0),
            SIMD4<Float>(0, 0, 0, 1)
        ))
    }
}
