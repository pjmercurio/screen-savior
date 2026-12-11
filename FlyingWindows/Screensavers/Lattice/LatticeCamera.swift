import simd

/// Frustum culling helper, ported from the original's `camera` class.
/// Given the projection matrix's shape, precomputes the four side-plane
/// normals so `inViewVolume` can cheaply test whether a lattice cell
/// (approximated as a sphere) is worth drawing.
struct LatticeCamera {
    private var farPlane: Float = 0
    private var cullVectors: [SIMD3<Float>] = [SIMD3<Float>(0, 0, 0), SIMD3<Float>(0, 0, 0),
                                                 SIMD3<Float>(0, 0, 0), SIMD3<Float>(0, 0, 0)]

    /// `xScale`/`yScale` are the projection matrix's (0,0) and (1,1)
    /// entries (see LatticeGeometry projection construction).
    init(xScale: Float, yScale: Float, farPlane: Float) {
        self.farPlane = farPlane

        var t = atan(1.0 / yScale)
        cullVectors[0] = SIMD3<Float>(0, cos(t), -sin(t))
        cullVectors[1] = SIMD3<Float>(0, -cullVectors[0].y, cullVectors[0].z)

        t = atan(1.0 / xScale)
        cullVectors[2] = SIMD3<Float>(cos(t), 0, -sin(t))
        cullVectors[3] = SIMD3<Float>(-cullVectors[2].x, 0, cullVectors[2].z)
    }

    func inViewVolume(_ pos: SIMD3<Float>, radius: Float) -> Bool {
        if pos.z < -(farPlane + radius) { return false }
        for cullVector in cullVectors {
            if dot(pos, cullVector) < -radius { return false }
        }
        return true
    }
}
