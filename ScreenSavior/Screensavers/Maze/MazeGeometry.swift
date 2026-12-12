import Metal
import simd

/// Must match `MazeVertexIn` in MazeShaders.metal (32 bytes, no padding).
struct MazeVertex {
    var px: Float, py: Float, pz: Float
    var nx: Float, ny: Float, nz: Float
    var u: Float, v: Float

    init(_ p: SIMD3<Float>, _ n: SIMD3<Float>, _ uv: SIMD2<Float>) {
        px = p.x; py = p.y; pz = p.z
        nx = n.x; ny = n.y; nz = n.z
        u = uv.x; v = uv.y
    }

    static var descriptor: MTLVertexDescriptor {
        let d = MTLVertexDescriptor()
        d.attributes[0].format = .float3
        d.attributes[0].offset = 0
        d.attributes[1].format = .float3
        d.attributes[1].offset = 12
        d.attributes[2].format = .float2
        d.attributes[2].offset = 24
        d.layouts[0].stride = MemoryLayout<MazeVertex>.stride
        return d
    }
}

/// A triangle list in a Metal buffer.
struct MazeMesh {
    let buffer: MTLBuffer
    let count: Int

    init?(device: MTLDevice, vertices: [MazeVertex]) {
        guard !vertices.isEmpty,
              let buffer = device.makeBuffer(bytes: vertices, length: MemoryLayout<MazeVertex>.stride * vertices.count)
        else { return nil }
        self.buffer = buffer
        count = vertices.count
    }
}

/// Builds the maze's meshes. World units: one cell is 1×1, walls are 1
/// tall, the floor is at y = 0 and the ceiling at y = 1.
enum MazeGeometry {

    /// Every wall as an upright quad, its texture spanning one cell.
    static func walls(_ grid: MazeGrid) -> [MazeVertex] {
        var out: [MazeVertex] = []
        for (a, b) in grid.walls {
            let p0 = SIMD3(a.x, 0, a.y), p1 = SIMD3(b.x, 0, b.y)
            let up = SIMD3<Float>(0, 1, 0)
            let along = simd_normalize(p1 - p0)
            let normal = simd_cross(along, up)
            quad(&out, p0, p1, p1 + up, p0 + up, normal: normal)
        }
        return out
    }

    /// A horizontal rectangle covering the whole maze, its texture repeating
    /// once per cell.
    static func plane(width: Int, height: Int, y: Float) -> [MazeVertex] {
        var out: [MazeVertex] = []
        let w = Float(width), h = Float(height)
        let n = SIMD3<Float>(0, y > 0 ? -1 : 1, 0)
        let corners = [SIMD3(0, y, 0), SIMD3(w, y, 0), SIMD3(w, y, h), SIMD3(0, y, h)]
        let uvs = [SIMD2<Float>(0, 0), SIMD2(w, 0), SIMD2(w, h), SIMD2(0, h)]
        for i in [0, 1, 2, 0, 2, 3] { out.append(MazeVertex(corners[i], n, uvs[i])) }
        return out
    }

    private static func quad(_ out: inout [MazeVertex], _ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>,
                             _ d: SIMD3<Float>, normal: SIMD3<Float>) {
        // a→b along the floor, d/c along the top; texture v runs top (0) to bottom (1).
        let va = MazeVertex(a, normal, SIMD2(0, 1)), vb = MazeVertex(b, normal, SIMD2(1, 1))
        let vc = MazeVertex(c, normal, SIMD2(1, 0)), vd = MazeVertex(d, normal, SIMD2(0, 0))
        out += [va, vb, vc, va, vc, vd]
    }

    /// A unit sphere with a sphere-map texture; u = 0.5 faces −z.
    static func sphere(slices: Int = 48, stacks: Int = 24) -> [MazeVertex] {
        func vertex(_ i: Int, _ j: Int) -> MazeVertex {
            let u = Float(i) / Float(slices), v = Float(j) / Float(stacks)
            let theta = u * 2 * .pi, phi = v * .pi
            let p = SIMD3(-sin(phi) * sin(theta), cos(phi), sin(phi) * cos(theta))
            return MazeVertex(p, p, SIMD2(u, v))
        }
        var out: [MazeVertex] = []
        for j in 0..<stacks {
            for i in 0..<slices {
                let a = vertex(i, j), b = vertex(i + 1, j), c = vertex(i + 1, j + 1), d = vertex(i, j + 1)
                out += [a, b, c, a, c, d]
            }
        }
        return out
    }

    /// A unit icosahedron with flat faces.
    static func icosahedron() -> [MazeVertex] {
        let t: Float = (1 + sqrt(5)) / 2
        let raw: [SIMD3<Float>] = [
            [-1, t, 0], [1, t, 0], [-1, -t, 0], [1, -t, 0],
            [0, -1, t], [0, 1, t], [0, -1, -t], [0, 1, -t],
            [t, 0, -1], [t, 0, 1], [-t, 0, -1], [-t, 0, 1]
        ]
        let p = raw.map { simd_normalize($0) }
        let faces: [(Int, Int, Int)] = [
            (0, 11, 5), (0, 5, 1), (0, 1, 7), (0, 7, 10), (0, 10, 11),
            (1, 5, 9), (5, 11, 4), (11, 10, 2), (10, 7, 6), (7, 1, 8),
            (3, 9, 4), (3, 4, 2), (3, 2, 6), (3, 6, 8), (3, 8, 9),
            (4, 9, 5), (2, 4, 11), (6, 2, 10), (8, 6, 7), (9, 8, 1)
        ]
        var out: [MazeVertex] = []
        for (a, b, c) in faces {
            let n = simd_normalize(p[a] + p[b] + p[c])
            out += [MazeVertex(p[a], n, .zero), MazeVertex(p[b], n, .zero), MazeVertex(p[c], n, .zero)]
        }
        return out
    }
}

/// Matrix helpers (right-handed, Metal's 0…1 clip depth).
enum MazeMath {
    static func perspective(fovY: Float, aspect: Float, near: Float, far: Float) -> simd_float4x4 {
        let ys = 1 / tan(fovY / 2), xs = ys / aspect, zs = far / (near - far)
        return simd_float4x4(columns: (SIMD4(xs, 0, 0, 0), SIMD4(0, ys, 0, 0),
                                       SIMD4(0, 0, zs, -1), SIMD4(0, 0, zs * near, 0)))
    }

    static func lookAt(eye: SIMD3<Float>, center: SIMD3<Float>, up: SIMD3<Float>) -> simd_float4x4 {
        let f = simd_normalize(center - eye)
        let s = simd_normalize(simd_cross(f, up))
        let u = simd_cross(s, f)
        return simd_float4x4(columns: (SIMD4(s.x, u.x, -f.x, 0), SIMD4(s.y, u.y, -f.y, 0),
                                       SIMD4(s.z, u.z, -f.z, 0),
                                       SIMD4(-simd_dot(s, eye), -simd_dot(u, eye), simd_dot(f, eye), 1)))
    }

    static func translation(_ t: SIMD3<Float>) -> simd_float4x4 {
        var m = matrix_identity_float4x4
        m.columns.3 = SIMD4(t, 1)
        return m
    }

    static func rotation(_ angle: Float, axis: SIMD3<Float>) -> simd_float4x4 {
        simd_float4x4(simd_quatf(angle: angle, axis: simd_normalize(axis)))
    }

    static func scale(_ s: Float) -> simd_float4x4 {
        simd_float4x4(diagonal: SIMD4(s, s, s, 1))
    }
}
