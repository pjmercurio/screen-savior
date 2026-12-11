import Foundation

/// The original LotsaSnow's random number generator: L'Ecuyer's three-
/// component Tausworthe generator ("taus88"), seeded through three LCGs.
/// The flake grower and the falling flakes each draw from their own one.
struct LotsaSnowRandom {

    private var s1: UInt32
    private var s2: UInt32
    private var s3: UInt32

    init(seed: UInt32) {
        s1 = (seed &* 0x19660D &+ 0x3C6E_F35F) | 0x10
        s2 = (seed &* 0x41C6_4E6D &+ 0x3039) | 0x1000
        s3 = (seed &* 0x343FD &+ 0x26_9EC3) | 0x10_0000
    }

    mutating func next() -> UInt32 {
        s1 = ((s1 & 0xFFFF_FFFE) << 12) ^ (((s1 << 13) ^ s1) >> 19)
        s2 = ((s2 & 0xFFFF_FFF8) << 4) ^ (((s2 << 2) ^ s2) >> 25)
        s3 = ((s3 & 0xFFFF_FFF0) << 17) ^ (((s3 << 3) ^ s3) >> 11)
        return s1 ^ s2 ^ s3
    }

    /// 0…1 (inclusive, as the original's float rounding allows).
    mutating func nextFloat() -> Float {
        Float(next()) * 2.3283064e-10
    }
}

/// LotsaSnow's snowflake crystal-growth simulation, ported exactly from the
/// original (`InitSnowflakeGrower`, `GrowSnowflake`, …): vapour diffuses
/// over a hexagonal grid towards a seed ice cell; cells next to the ice
/// freeze the vapour reaching them, and attach once their ice mass passes
/// a threshold. The threshold and vapour density take a small random walk
/// every step, which is what makes each flake's arms branch differently.
///
/// Only a 1/12 wedge of the grid is simulated — the flake is drawn with
/// full 12-fold symmetry. The wedge is stored as `size / 2` rows `j`, each
/// holding two hex rings of `size / 2 − j` cells: ring `2(h − j) − 1`, then
/// ring `2(h − j) − 2`, from the outermost (j = 0) in to the seed (the very
/// last cell).
final class LotsaSnowGrower {

    let size: Int
    private let half: Int
    private let cellCount: Int

    /// The image `makeImage()` produces: 8-bit coverage, `4·size` wide and
    /// `2·size` high (each hex cell is two pixels wide).
    var imageWidth: Int { 4 * size }
    var imageHeight: Int { 2 * size }

    private var threshold: Float = 2
    private let diffusion: Float = 1.0 / 6.0
    private var density: Float = 1
    private let supply: Float = 0.01

    // The simulation's state lives in raw buffers, and `grow()` walks them
    // with plain `while` loops: even unoptimised (Debug) builds then run
    // the thousands of steps per second "Hyperactive" asks for.
    private let vapourA: UnsafeMutablePointer<Float>
    private let vapourB: UnsafeMutablePointer<Float>
    /// Whether `vapourA` is the buffer the next step reads. The two are
    /// swapped at the start of every step, exactly as the original's were.
    private var currentIsA = false
    private let ice: UnsafeMutablePointer<Float>
    /// The step at which each cell attached, or 0 while not attached.
    private let attached: UnsafeMutablePointer<Int32>
    private let attachedNeighbours: UnsafeMutablePointer<Int32>
    private var stepCount: Int32 = 0
    private var random: LotsaSnowRandom

    /// Six neighbour cells per cell, in the original's order (the order the
    /// vapour is summed in, which matters for bit-exact results).
    private let neighbours: UnsafeMutablePointer<Int>
    /// For each cell, the image offsets of its 12 symmetric copies' left
    /// pixels (duplicates removed). Each copy covers that pixel and the
    /// one to its right.
    private let pixelOffsets: [[Int32]]

    init(size: Int, seed: UInt32) {
        self.size = size
        half = size / 2
        cellCount = half * (half + 1)
        vapourA = Self.zeroed(Float.self, count: cellCount)
        vapourB = Self.zeroed(Float.self, count: cellCount)
        ice = Self.zeroed(Float.self, count: cellCount)
        attached = Self.zeroed(Int32.self, count: cellCount)
        attachedNeighbours = Self.zeroed(Int32.self, count: cellCount)
        let table = Self.makeNeighbours(half: half)
        neighbours = UnsafeMutablePointer<Int>.allocate(capacity: table.count)
        neighbours.initialize(from: table, count: table.count)
        random = LotsaSnowRandom(seed: seed)
        pixelOffsets = Self.makePixelOffsets(size: size, half: half)
        restart(seed: seed)
    }

    deinit {
        vapourA.deallocate()
        vapourB.deallocate()
        ice.deallocate()
        attached.deallocate()
        attachedNeighbours.deallocate()
        neighbours.deallocate()
    }

    /// Starts a new flake: a single seed cell of ice in uniform vapour.
    func restart(seed: UInt32) {
        random = LotsaSnowRandom(seed: seed)
        threshold = 2
        density = 1
        currentIsA = false
        stepCount = 0
        for index in 0..<cellCount {
            vapourA[index] = index == 0 ? 1 : density
            ice[index] = 0
            attached[index] = 0
        }
        attached[cellCount - 1] = 1
        vapourA[cellCount - 1] = 0
    }

    /// Nudges the attachment threshold and vapour density by up to ±4%.
    func randomWalkParameters() {
        let thresholdFactor = Double(random.nextFloat()) * 0.08 + 0.96
        threshold = Float(Double(threshold) * thresholdFactor)
        let densityFactor = Double(random.nextFloat()) * 0.08 + 0.96
        density = Float(Double(density) * densityFactor)
    }

    /// One step of growth.
    func grow() {
        defer { stepCount &+= 1 }
        guard size >= 2 else { return }
        currentIsA.toggle()
        let current = currentIsA ? vapourA : vapourB
        let next = currentIsA ? vapourB : vapourA
        let attached = attached, counts = attachedNeighbours, ice = ice, neighbours = neighbours
        let cellCount = cellCount
        let diffusion = diffusion, density = density, supply = supply, threshold = threshold, step = stepCount
        let keep = (diffusion * -6) + 1

        // Boundary cells (next to the ice) freeze the vapour they hold.
        var cell = 0
        while cell < cellCount {
            if attached[cell] == 0 {
                let n = neighbours + cell * 6
                var count: Int32 = 0
                if attached[n[0]] != 0 { count += 1 }
                if attached[n[1]] != 0 { count += 1 }
                if attached[n[2]] != 0 { count += 1 }
                if attached[n[3]] != 0 { count += 1 }
                if attached[n[4]] != 0 { count += 1 }
                if attached[n[5]] != 0 { count += 1 }
                counts[cell] = count
                if count != 0 {
                    ice[cell] += current[cell]
                    current[cell] = 0
                }
            }
            cell += 1
        }

        // Diffuse; boundary cells take in what reaches them and attach once
        // they hold enough ice.
        cell = 0
        while cell < cellCount {
            if attached[cell] == 0 {
                let n = neighbours + cell * 6
                var sum = current[n[0]]
                sum += current[n[1]]
                sum += current[n[2]]
                sum += current[n[3]]
                sum += current[n[4]]
                sum += current[n[5]]
                if counts[cell] == 0 {
                    let diffused = keep * current[cell] + sum * diffusion
                    next[cell] = (density - diffused) * supply + diffused
                } else {
                    ice[cell] += density * supply + sum * diffusion
                    next[cell] = 0
                    if ice[cell] > threshold { attached[cell] = step }
                }
            }
            cell += 1
        }
    }

    /// True once the flake's arms reach the edge of the grid.
    var isOvergrown: Bool {
        for index in 0..<half where ice[index] != 0 { return true }
        return false
    }

    /// The flake as `imageWidth × imageHeight` bytes of coverage
    /// (255 where there is ice, 0 elsewhere).
    func makeImage() -> [UInt8] {
        var image = [UInt8](repeating: 0, count: imageWidth * imageHeight)
        for cell in 0..<cellCount where attached[cell] != 0 {
            for offset in pixelOffsets[cell] {
                image[Int(offset)] = 255
                image[Int(offset) + 1] = 255
            }
        }
        return image
    }

    private static func zeroed<T: Numeric>(_ type: T.Type, count: Int) -> UnsafeMutablePointer<T> {
        let buffer = UnsafeMutablePointer<T>.allocate(capacity: count)
        buffer.initialize(repeating: 0, count: count)
        return buffer
    }

    // MARK: Grid geometry

    private static func makeNeighbours(half h: Int) -> [Int] {
        var table = [Int](repeating: 0, count: h * (h + 1) * 6)
        var base = 0
        for j in 0..<h {
            let rowLength = h - j
            // The outer ring of the pair (the original's neighbour function).
            for i in 0..<rowLength {
                let cell = base + i
                let n: [Int]
                if j != 0 {
                    if j == h - 1 {
                        n = [cell + 1, cell - 1, cell - 2, cell, cell, cell - 1]
                    } else if i != 0 {
                        n = [cell - rowLength, cell - rowLength - 1, cell - 1,
                             i != rowLength - 1 ? cell + 1 : cell,
                             cell + rowLength, cell + rowLength - 1]
                    } else {
                        n = [cell - rowLength, cell - rowLength - 1, cell + 1,
                             cell + rowLength, cell - rowLength, cell + 1]
                    }
                } else if i == 0 {
                    n = [1, rowLength, 1, 1, rowLength, rowLength]
                } else if i != rowLength - 1 {
                    n = [cell - 1, cell + 1, cell + rowLength, cell + rowLength - 1,
                         cell + rowLength, cell + rowLength - 1]
                } else {
                    n = [cell - 1, cell + rowLength, cell + rowLength - 1, cell,
                         cell + rowLength, cell + rowLength - 1]
                }
                store(n, at: cell, in: &table)
            }
            // The inner ring (inlined in the original).
            let secondBase = base + rowLength
            let wrap = base - 1 - 2 * j + 2 * h
            for k in 0..<rowLength {
                let cell = secondBase + k
                let n: [Int]
                if k == 0 {
                    n = [cell - rowLength, cell - rowLength + 1, cell + 1,
                         cell + rowLength, cell - rowLength + 1, cell + 1]
                } else if k == rowLength - 1 {
                    n = [base + k, cell - 1, wrap + k, base + k, base + rowLength - 1 + k, wrap + k]
                } else {
                    n = [base + k, base + k + 1, cell - 1, cell + 1, cell + rowLength, cell + rowLength - 1]
                }
                store(n, at: cell, in: &table)
            }
            base = secondBase + rowLength
        }
        return table
    }

    private static func store(_ n: [Int], at cell: Int, in table: inout [Int]) {
        let count = table.count / 6
        for (k, index) in n.enumerated() {
            // Only the seed's outer neighbour can fall off the end, and the
            // seed is always attached, so it is never looked at.
            table[cell * 6 + k] = min(max(index, 0), count - 1)
        }
    }

    private static func makePixelOffsets(size: Int, half h: Int) -> [[Int32]] {
        let width = 4 * size
        // A 60° rotation in "doubled" hex coordinates (x counts half cells).
        func rotate(_ x: Int, _ y: Int) -> (Int, Int) {
            let q = (x - y) / 2, r = y, s = -q - r
            let (q2, r2) = (-r, -s)
            return (2 * q2 + r2, r2)
        }
        var offsets: [[Int32]] = []
        for j in 0..<h {
            let rowLength = h - j
            for ring in [2 * (h - j) - 1, 2 * (h - j) - 2] {
                for i in 0..<rowLength {
                    var points = Set<Int32>()
                    for mirror in [1, -1] {
                        var (x, y) = (2 * ring - i, mirror * i)
                        for _ in 0..<6 {
                            points.insert(Int32((size - 1 + y) * width + (2 * size - 2 + x)))
                            (x, y) = rotate(x, y)
                        }
                    }
                    offsets.append(points.sorted())
                }
            }
        }
        return offsets
    }
}
