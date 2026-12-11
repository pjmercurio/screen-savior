import Foundation
import simd

/// One mesh vertex: world-space position, normal and color, tightly packed
/// (36 bytes). Must match `PipesVertexIn` in PipesShaders.metal.
struct PipesVertex {
    var px: Float, py: Float, pz: Float
    var nx: Float, ny: Float, nz: Float
    var r: Float, g: Float, b: Float

    init(_ p: SIMD3<Float>, _ n: SIMD3<Float>, _ c: SIMD3<Float>) {
        px = p.x; py = p.y; pz = p.z
        nx = n.x; ny = n.y; nz = n.z
        r = c.x; g = c.y; b = c.z
    }
}

/// Appends tube rings and spheres into a vertex + index list.
struct PipesMeshBuilder {
    static let sides = 24          // a multiple of 4, so rings from any axis-aligned frame coincide
    static let sphereStacks = 12

    var vertices: [PipesVertex] = []
    var indices: [UInt32] = []

    mutating func removeAll() {
        vertices.removeAll(keepingCapacity: true)
        indices.removeAll(keepingCapacity: true)
    }

    /// A tube through `rings` (center, tangent, reference "up" perpendicular to the tangent).
    mutating func addTube(rings: [(SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)], radius: Float, color: SIMD3<Float>) {
        guard rings.count >= 2 else { return }
        let sides = Self.sides
        let base = UInt32(vertices.count)
        for (center, tangent, up) in rings {
            let u = up
            let v = cross(tangent, u)
            for s in 0..<sides {
                let phi = Float(s) / Float(sides) * 2 * .pi
                let n = u * cos(phi) + v * sin(phi)
                vertices.append(PipesVertex(center + n * radius, n, color))
            }
        }
        for ring in 0..<(rings.count - 1) {
            let r0 = base + UInt32(ring * sides)
            let r1 = r0 + UInt32(sides)
            for s in 0..<sides {
                let s1 = (s + 1) % sides
                let a = r0 + UInt32(s), b = r0 + UInt32(s1)
                let c = r1 + UInt32(s), d = r1 + UInt32(s1)
                indices += [a, c, b, b, c, d]
            }
        }
    }

    /// A rounded dome closing a tube end. Its base ring is built exactly like
    /// the tube's own ring at `center` (same tangent and up), so the two share
    /// vertices and nothing pokes through or flickers where they meet.
    mutating func addCap(center: SIMD3<Float>, tangent: SIMD3<Float>, up: SIMD3<Float>, radius: Float, color: SIMD3<Float>) {
        let sides = Self.sides
        let rings = Self.sphereStacks / 2
        let v = cross(tangent, up)
        let base = UInt32(vertices.count)
        for k in 0...rings {
            let alpha = Float(k) / Float(rings) * .pi / 2
            for s in 0..<sides {
                let phi = Float(s) / Float(sides) * 2 * .pi
                let n = (up * cos(phi) + v * sin(phi)) * cos(alpha) + tangent * sin(alpha)
                vertices.append(PipesVertex(center + n * radius, n, color))
            }
        }
        for k in 0..<rings {
            let r0 = base + UInt32(k * sides)
            let r1 = r0 + UInt32(sides)
            for s in 0..<sides {
                let s1 = (s + 1) % sides
                let a = r0 + UInt32(s), b = r0 + UInt32(s1)
                let c = r1 + UInt32(s), d = r1 + UInt32(s1)
                indices += [a, c, b, b, c, d]
            }
        }
    }

    mutating func addSphere(center: SIMD3<Float>, radius: Float, color: SIMD3<Float>) {
        let stacks = Self.sphereStacks
        let slices = Self.sides
        let base = UInt32(vertices.count)
        for i in 0...stacks {
            let theta = Float(i) / Float(stacks) * .pi
            for j in 0...slices {
                let phi = Float(j) / Float(slices) * 2 * .pi
                let n = SIMD3<Float>(sin(theta) * cos(phi), cos(theta), sin(theta) * sin(phi))
                vertices.append(PipesVertex(center + n * radius, n, color))
            }
        }
        let row = UInt32(slices + 1)
        for i in 0..<UInt32(stacks) {
            for j in 0..<UInt32(slices) {
                let a = base + i * row + j, b = a + 1
                let c = a + row, d = c + 1
                indices += [a, b, c, b, d, c]
            }
        }
    }
}

/// The pipe-growing simulation: a 3D grid of cells, pipes that crawl from
/// cell to cell without crossing themselves or each other, turning at
/// random, and the geometry for everything they've laid down.
final class PipesScene {

    // MARK: Layout

    /// Grid size: wide and tall enough to run off the screen edges near the
    /// camera, and deep enough to shrink to a cluster in the distance.
    static let gridSize = SIMD3<Int32>(24, 18, 36)
    /// Distance from the camera to the grid's nearest layer.
    static let nearDistance: Float = 3
    static let pipeRadius: Float = 0.17
    static let bendRadius: Float = 0.28
    static let startBallRadius: Float = 0.3
    static let jointBallRadius: Float = 0.26
    static let arcSegments = 8
    /// Grid cells per second at 1× speed.
    static let cellsPerSecond: Float = 13
    static let turnChance: Float = 0.3
    static let stepsPerPipe: ClosedRange<Int> = 140...300

    /// Classic pipe colors.
    static let palette: [SIMD3<Float>] = [
        SIMD3(0.95, 0.55, 0.22),  // orange
        SIMD3(0.40, 0.85, 0.92),  // cyan
        SIMD3(0.85, 0.65, 0.15),  // gold
        SIMD3(0.35, 0.75, 0.40),  // green
        SIMD3(0.85, 0.25, 0.22),  // red
        SIMD3(0.30, 0.45, 0.90),  // blue
        SIMD3(0.85, 0.85, 0.85),  // white
        SIMD3(0.80, 0.35, 0.80)   // magenta
    ]

    private static let directions: [SIMD3<Int32>] = [
        SIMD3(1, 0, 0), SIMD3(-1, 0, 0), SIMD3(0, 1, 0), SIMD3(0, -1, 0), SIMD3(0, 0, 1), SIMD3(0, 0, -1)
    ]

    // MARK: Pieces

    enum Piece {
        case straight(from: SIMD3<Float>, to: SIMD3<Float>)
        /// A quarter-circle bend turning from direction `from` to direction `to` around `center`.
        case arc(center: SIMD3<Float>, from: SIMD3<Float>, to: SIMD3<Float>)
        case sphere(center: SIMD3<Float>, radius: Float)

        var length: Float {
            switch self {
            case let .straight(a, b): return simd_length(b - a)
            case .arc: return PipesScene.bendRadius * .pi / 2
            case .sphere: return 0
            }
        }

        /// Position at `fraction` of the way along.
        func point(at fraction: Float) -> SIMD3<Float> {
            switch self {
            case let .straight(a, b): return a + (b - a) * fraction
            case let .arc(center, dIn, dOut):
                let theta = fraction * .pi / 2
                return center + PipesScene.bendRadius * (-dOut * cos(theta) + dIn * sin(theta))
            case let .sphere(center, _): return center
            }
        }

        /// Position, direction of travel and ring "up" vector at `fraction`
        /// of the way along — the frame the tube's ring there was built with.
        /// Nil for spheres, which have no direction.
        func frame(at fraction: Float) -> (position: SIMD3<Float>, tangent: SIMD3<Float>, up: SIMD3<Float>)? {
            switch self {
            case let .straight(a, b):
                let length = simd_length(b - a)
                guard length > 1e-4 else { return nil }
                let t = (b - a) / length
                return (point(at: fraction), t, PipesScene.ringUp(for: t))
            case let .arc(_, dIn, dOut):
                let rotation = simd_quatf(angle: fraction * .pi / 2, axis: cross(dIn, dOut))
                return (point(at: fraction), rotation.act(dIn), rotation.act(PipesScene.ringUp(for: dIn)))
            case .sphere:
                return nil
            }
        }
    }

    final class Pipe {
        let color: SIMD3<Float>
        let balls: Bool
        var cell: SIMD3<Int32>       // the cell the current move is heading into
        var dir: SIMD3<Int32>        // the current move's direction
        var pending: [Piece] = []    // laid out ahead of the head, not fully grown yet
        var progress: Float = 0      // distance grown into pending[0]
        var finished = false         // no more pieces will be laid out
        var steps = 0
        let maxSteps: Int

        init(color: SIMD3<Float>, balls: Bool, cell: SIMD3<Int32>, dir: SIMD3<Int32>) {
            self.color = color
            self.balls = balls
            self.cell = cell
            self.dir = dir
            maxSteps = Int.random(in: PipesScene.stepsPerPipe)
        }
    }

    // MARK: State

    private var occupied: [Bool]
    private(set) var pipes: [Pipe] = []
    private var lastColorIndex = -1
    /// Set when no free starting cell can be found.
    private(set) var isFull = false

    /// Geometry fully grown since the last call to `drainCommitted`.
    private(set) var committed = PipesMeshBuilder()

    init() {
        let g = Self.gridSize
        occupied = Array(repeating: false, count: Int(g.x * g.y * g.z))
    }

    func reset() {
        for i in occupied.indices { occupied[i] = false }
        pipes.removeAll()
        isFull = false
        committed.removeAll()
    }

    func drainCommitted(_ body: (PipesMeshBuilder) -> Void) {
        guard !committed.indices.isEmpty else { return }
        body(committed)
        committed.removeAll()
    }

    // MARK: Grid

    static func position(of cell: SIMD3<Int32>) -> SIMD3<Float> {
        let g = SIMD3<Float>(gridSize)
        return SIMD3(Float(cell.x) - (g.x - 1) / 2,
                     Float(cell.y) - (g.y - 1) / 2,
                     -Float(cell.z) - nearDistance)
    }

    /// A grid step as a world-space direction. Grid depth increases away
    /// from the camera while world z decreases (see `position(of:)`), so z flips.
    static func worldDirection(_ d: SIMD3<Int32>) -> SIMD3<Float> {
        SIMD3(Float(d.x), Float(d.y), -Float(d.z))
    }

    private func index(_ c: SIMD3<Int32>) -> Int? {
        let g = Self.gridSize
        guard c.x >= 0, c.y >= 0, c.z >= 0, c.x < g.x, c.y < g.y, c.z < g.z else { return nil }
        return Int((c.z * g.y + c.y) * g.x + c.x)
    }

    private func isFree(_ c: SIMD3<Int32>) -> Bool {
        guard let i = index(c) else { return false }
        return !occupied[i]
    }

    private func occupy(_ c: SIMD3<Int32>) {
        if let i = index(c) { occupied[i] = true }
    }

    // MARK: Simulation

    /// Grows every pipe by `distance` grid units and starts new ones so
    /// `pipeCount` are growing at once.
    func advance(distance: Float, pipeCount: Int, jointStyle: PipesSettings.JointStyle) {
        pipes.removeAll { !grow($0, by: distance) }
        while pipes.count < pipeCount, !isFull {
            guard let pipe = spawn(jointStyle: jointStyle) else { isFull = true; break }
            pipes.append(pipe)
        }
    }

    /// Returns false once the pipe has finished growing.
    private func grow(_ pipe: Pipe, by distance: Float) -> Bool {
        var remaining = distance
        while true {
            if pipe.pending.isEmpty {
                if pipe.finished { return false }
                layOutNextStep(pipe)
                continue
            }
            let piece = pipe.pending[0]
            let left = piece.length - pipe.progress
            if remaining >= left {
                remaining -= left
                commit(piece, color: pipe.color)
                pipe.pending.removeFirst()
                pipe.progress = 0
                if pipe.pending.isEmpty && pipe.finished {
                    // Round off the dead end.
                    if let end = piece.frame(at: 1) {
                        committed.addCap(center: end.position, tangent: end.tangent, up: end.up,
                                         radius: Self.pipeRadius, color: pipe.color)
                    }
                    return false
                }
            } else {
                pipe.progress += remaining
                return true
            }
        }
    }

    private func spawn(jointStyle: PipesSettings.JointStyle) -> Pipe? {
        let g = Self.gridSize
        for _ in 0..<200 {
            let cell = SIMD3<Int32>(Int32.random(in: 0..<g.x), Int32.random(in: 0..<g.y), Int32.random(in: 0..<g.z))
            guard isFree(cell) else { continue }
            let free = Self.directions.filter { isFree(cell &+ $0) }
            guard let dir = free.randomElement() else { continue }

            var colorIndex = Int.random(in: 0..<Self.palette.count)
            if colorIndex == lastColorIndex { colorIndex = (colorIndex + 1) % Self.palette.count }
            lastColorIndex = colorIndex

            let balls: Bool
            switch jointStyle {
            case .elbows: balls = false
            case .balls: balls = true
            case .mixed: balls = Bool.random()
            }

            occupy(cell)
            occupy(cell &+ dir)
            let pipe = Pipe(color: Self.palette[colorIndex], balls: balls, cell: cell &+ dir, dir: dir)
            let p = Self.position(of: cell)
            pipe.pending = [.sphere(center: p, radius: Self.startBallRadius),
                            .straight(from: p, to: p + Self.worldDirection(dir) * 0.5)]
            return pipe
        }
        return nil
    }

    /// Called with the head at the midpoint of its current move: chooses
    /// the next direction and lays out the pieces up to the next midpoint.
    private func layOutNextStep(_ pipe: Pipe) {
        pipe.steps += 1
        let c = Self.position(of: pipe.cell)
        let dIn = Self.worldDirection(pipe.dir)
        let mid = c - dIn * 0.5

        guard pipe.steps < pipe.maxSteps, let next = chooseDirection(from: pipe.cell, current: pipe.dir) else {
            pipe.pending = [.straight(from: mid, to: c)]
            pipe.finished = true
            return
        }

        let dOut = Self.worldDirection(next)
        if next == pipe.dir {
            pipe.pending = [.straight(from: mid, to: c + dOut * 0.5)]
        } else if pipe.balls {
            pipe.pending = [.straight(from: mid, to: c),
                            .sphere(center: c, radius: Self.jointBallRadius),
                            .straight(from: c, to: c + dOut * 0.5)]
        } else {
            let r = Self.bendRadius
            pipe.pending = [.straight(from: mid, to: c - dIn * r),
                            .arc(center: c - dIn * r + dOut * r, from: dIn, to: dOut),
                            .straight(from: c + dOut * r, to: c + dOut * 0.5)]
        }
        pipe.cell = pipe.cell &+ next
        pipe.dir = next
        occupy(pipe.cell)
    }

    private func chooseDirection(from cell: SIMD3<Int32>, current: SIMD3<Int32>) -> SIMD3<Int32>? {
        let straightFree = isFree(cell &+ current)
        let turns = Self.directions.filter { $0 != current && $0 != (SIMD3<Int32>.zero &- current) && isFree(cell &+ $0) }
        if straightFree && (turns.isEmpty || Float.random(in: 0..<1) >= Self.turnChance) {
            return current
        }
        return turns.randomElement() ?? (straightFree ? current : nil)
    }

    // MARK: Geometry

    private func commit(_ piece: Piece, color: SIMD3<Float>) {
        Self.addGeometry(for: piece, fraction: 1, color: color, into: &committed)
    }

    /// The still-growing head of every pipe, for this frame only.
    func buildHeads(into mesh: inout PipesMeshBuilder) {
        for pipe in pipes {
            guard let piece = pipe.pending.first else { continue }
            let fraction = piece.length > 0 ? pipe.progress / piece.length : 0
            if fraction > 0 {
                Self.addGeometry(for: piece, fraction: fraction, color: pipe.color, into: &mesh)
            }
            if let tip = piece.frame(at: fraction) {
                mesh.addCap(center: tip.position, tangent: tip.tangent, up: tip.up,
                            radius: Self.pipeRadius, color: pipe.color)
            }
        }
    }

    /// The "up" vector every ring of a tube running along `axis` uses, so
    /// tubes and bends meeting at the same point share identical rings.
    fileprivate static func ringUp(for axis: SIMD3<Float>) -> SIMD3<Float> {
        if abs(axis.x) > 0.5 { return SIMD3(0, 1, 0) }
        if abs(axis.y) > 0.5 { return SIMD3(0, 0, 1) }
        return SIMD3(1, 0, 0)
    }

    static func addGeometry(for piece: Piece, fraction: Float, color: SIMD3<Float>, into mesh: inout PipesMeshBuilder) {
        switch piece {
        case let .straight(a, b):
            let length = simd_length(b - a)
            guard length > 1e-4 else { return }
            let t = (b - a) / length
            let up = ringUp(for: t)
            mesh.addTube(rings: [(a, t, up), (a + (b - a) * fraction, t, up)], radius: pipeRadius, color: color)

        case let .arc(center, dIn, dOut):
            let axis = cross(dIn, dOut)
            let up0 = ringUp(for: dIn)
            let segments = max(1, Int(ceil(Float(arcSegments) * fraction)))
            var rings: [(SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)] = []
            for i in 0...segments {
                let theta = Float(i) / Float(segments) * fraction * .pi / 2
                let rotation = simd_quatf(angle: theta, axis: axis)
                let position = center + bendRadius * (-dOut * cos(theta) + dIn * sin(theta))
                rings.append((position, rotation.act(dIn), rotation.act(up0)))
            }
            mesh.addTube(rings: rings, radius: pipeRadius, color: color)

        case let .sphere(center, radius):
            mesh.addSphere(center: center, radius: radius, color: color)
        }
    }
}
