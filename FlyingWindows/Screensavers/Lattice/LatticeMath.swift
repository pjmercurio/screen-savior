import simd

/// A minimal quaternion implementation for the camera's smooth-turning
/// logic, mirroring the original's `rsQuat` interface (`make`, `preMult`,
/// `postMult`, `toMat`). Hand-written rather than relying on `simd_quatf`
/// so the exact multiplication order (which the original's navigation AI
/// depends on for its "smooth turn" feel) is fully under our control.
struct LatticeQuat {
    var x: Float = 0
    var y: Float = 0
    var z: Float = 0
    var w: Float = 1

    init() { }

    private init(w: Float, x: Float, y: Float, z: Float) {
        self.w = w; self.x = x; self.y = y; self.z = z
    }

    /// Axis-angle construction — matches rsQuat::make(angle, x, y, z).
    init(angle: Float, axisX: Float, axisY: Float, axisZ: Float) {
        let half = angle * 0.5
        let s = sin(half)
        x = axisX * s
        y = axisY * s
        z = axisZ * s
        w = cos(half)
    }

    /// self = other * self — rotation `other` happens in the world/outer
    /// frame, applied before self's existing rotation.
    mutating func preMult(_ other: LatticeQuat) {
        self = LatticeQuat.multiply(other, self)
    }

    /// self = self * other — rotation `other` happens in self's own
    /// (already-rotated) local frame.
    mutating func postMult(_ other: LatticeQuat) {
        self = LatticeQuat.multiply(self, other)
    }

    private static func multiply(_ a: LatticeQuat, _ b: LatticeQuat) -> LatticeQuat {
        LatticeQuat(
            w: a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z,
            x: a.w * b.x + a.x * b.w + a.y * b.z - a.z * b.y,
            y: a.w * b.y - a.x * b.z + a.y * b.w + a.z * b.x,
            z: a.w * b.z + a.x * b.y - a.y * b.x + a.z * b.w
        )
    }

    /// Standard quaternion-to-rotation-matrix conversion, column-major
    /// (matches the original's glLoadMatrixf column-major convention).
    func toMatrix() -> simd_float4x4 {
        let xx = x * x, yy = y * y, zz = z * z
        let xy = x * y, xz = x * z, yz = y * z
        let wx = w * x, wy = w * y, wz = w * z

        return simd_float4x4(columns: (
            SIMD4<Float>(1 - 2 * (yy + zz), 2 * (xy + wz), 2 * (xz - wy), 0),
            SIMD4<Float>(2 * (xy - wz), 1 - 2 * (xx + zz), 2 * (yz + wx), 0),
            SIMD4<Float>(2 * (xz + wy), 2 * (yz - wx), 1 - 2 * (xx + yy), 0),
            SIMD4<Float>(0, 0, 0, 1)
        ))
    }
}

/// Normalizes `v` in place and returns its original length — matches the
/// original's `rsVec::normalize()`, which the navigation AI uses in a
/// couple of places specifically to recover the pre-normalization
/// magnitude (e.g. treating it as a turn angle).
@discardableResult
func normalizeInPlace(_ v: inout SIMD3<Float>) -> Float {
    let len = length(v)
    if len > 0.00001 {
        v /= len
    }
    return len
}
