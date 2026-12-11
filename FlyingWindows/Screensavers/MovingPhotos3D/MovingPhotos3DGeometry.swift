import QuartzCore
import simd

/// Where one photo goes (the original's `ThreeDimensionalPosition`): a point
/// in the scene and the photo's rotations. Scene axes: x right, y away from
/// the viewer, z up.
struct MovingPhotos3DPlacement {
    var x: Float
    var y: Float
    var z: Float
    var rX: Float = 0
    var rY: Float = 0
    var rZ: Float = 0
    /// Set once the placement has been rotated with its shape; then it's
    /// applied as a whole transform instead of three rotations.
    var transform: CATransform3D?
    /// Photo size relative to the shape's usual size (spheres vary it).
    var scale: Float = 1

    init(x: Float, y: Float, z: Float, rX: Float = 0, rY: Float = 0, rZ: Float = 0) {
        self.x = x
        self.y = y
        self.z = z
        self.rX = rX
        self.rY = rY
        self.rZ = rZ
    }

    func distance(to other: MovingPhotos3DPlacement) -> Float {
        simd_distance(SIMD3(x, y, z), SIMD3(other.x, other.y, other.z))
    }

    /// The original's `positionWithCoordinatesRotatedAndDisplacedByPosition:`
    /// (matched against it numerically): the point turned by the shape's
    /// rotations and moved by its offset; the photo's own Z, X, Y rotations
    /// combined with the shape's Y, X, Z ones.
    func rotatedAndDisplaced(by d: MovingPhotos3DPlacement) -> MovingPhotos3DPlacement {
        let m = Self.rz(d.rZ) * Self.rx(d.rX) * Self.ry(d.rY)
        let p = SIMD3(x, y, z) * m
        var result = MovingPhotos3DPlacement(x: p.x + d.x, y: p.y + d.y, z: p.z + d.z, rX: rX, rY: rY, rZ: rZ)
        result.scale = scale
        result.transform = transform
        guard d.rX != 0 || d.rY != 0 || d.rZ != 0 else { return result }

        var own = transform ?? CATransform3DIdentity
        if transform == nil {
            if rZ != 0 { own = CATransform3DRotate(own, CGFloat(rZ), 0, 0, 1) }
            if rX != 0 { own = CATransform3DRotate(own, CGFloat(rX), 1, 0, 0) }
            if rY != 0 { own = CATransform3DRotate(own, CGFloat(rY), 0, 1, 0) }
        }
        var shape = CATransform3DIdentity
        if d.rY != 0 { shape = CATransform3DRotate(shape, CGFloat(d.rY), 0, 1, 0) }
        if d.rX != 0 { shape = CATransform3DRotate(shape, CGFloat(d.rX), 1, 0, 0) }
        if d.rZ != 0 { shape = CATransform3DRotate(shape, CGFloat(d.rZ), 0, 0, 1) }
        result.transform = CATransform3DConcat(own, shape)
        return result
    }

    /// The original's `moveLayer:`: position from x and y, zPosition from z,
    /// then the rotations by key path (so Core Animation composes them
    /// exactly as it did for the original), or the whole transform.
    func apply(to layer: CALayer, size: CGFloat) {
        let side = size * CGFloat(scale)
        layer.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        layer.position = CGPoint(x: CGFloat(x), y: CGFloat(y))
        layer.zPosition = CGFloat(z)
        if let transform {
            layer.transform = transform
        } else {
            layer.transform = CATransform3DIdentity
            layer.setValue(rX, forKeyPath: "transform.rotation.x")
            layer.setValue(rY, forKeyPath: "transform.rotation.y")
            layer.setValue(rZ, forKeyPath: "transform.rotation.z")
        }
    }

    // Row-vector rotation matrices, as the original's Euler-angle helper built them.
    private static func rx(_ a: Float) -> simd_float3x3 {
        simd_float3x3(rows: [[1, 0, 0], [0, cos(a), sin(a)], [0, -sin(a), cos(a)]])
    }

    private static func ry(_ a: Float) -> simd_float3x3 {
        simd_float3x3(rows: [[cos(a), 0, -sin(a)], [0, 1, 0], [sin(a), 0, cos(a)]])
    }

    private static func rz(_ a: Float) -> simd_float3x3 {
        simd_float3x3(rows: [[cos(a), sin(a), 0], [-sin(a), cos(a), 0], [0, 0, 1]])
    }
}

extension Array where Element == MovingPhotos3DPlacement {

    /// Shuffled, so photos arrive in random order.
    mutating func randomize() {
        shuffle()
    }

    /// Nearest a random one of the placements first, so the shape grows
    /// outward from a point.
    mutating func sortByDistanceFromRandomPlacement() {
        guard let origin = randomElement() else { return }
        sortByDistance(from: origin)
    }

    mutating func sortByDistance(from origin: MovingPhotos3DPlacement) {
        sort { $0.distance(to: origin) < $1.distance(to: origin) }
    }
}
