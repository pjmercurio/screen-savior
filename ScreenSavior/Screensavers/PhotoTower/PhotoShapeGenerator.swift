import CoreGraphics

/// Lays out photo-tile slots for whichever shape Photo Tower is currently
/// assembling into, centered at the local origin (before the turntable
/// rotation applied by whoever consumes this) — the tower (a tall
/// rectangular skyscraper), a stepped pyramid, a small cluster of
/// buildings (a skyline), a handful of spheres, a flat mosaic wall, or a
/// standing ring.
///
/// Every generator here is required to return *exactly* `count` slots —
/// callers rely on that to guarantee every tile lands somewhere in the
/// finished shape rather than being left stranded in free flight.
enum PhotoShapeGenerator {

    enum ShapeKind: CaseIterable {
        case tower
        case pyramid
        case city
        case spheres
        case wall
        case ring
    }

    struct Slot {
        let x: CGFloat
        let y: CGFloat
        let z: CGFloat
        /// Desired rotation around Y so the tile's face points outward from
        /// whichever surface it sits on.
        let facingY: CGFloat
    }

    static func makeSlots(kind: ShapeKind, count: Int, tileSize: CGSize) -> [Slot] {
        guard count > 0 else { return [] }
        switch kind {
        case .tower: return towerSlots(count: count, tileSize: tileSize)
        case .pyramid: return pyramidSlots(count: count, tileSize: tileSize)
        case .city: return citySlots(count: count, tileSize: tileSize)
        case .spheres: return spheresSlots(count: count, tileSize: tileSize)
        case .wall: return wallSlots(count: count, tileSize: tileSize)
        case .ring: return ringSlots(count: count, tileSize: tileSize)
        }
    }

    // MARK: Tower

    /// Biased toward more rows than columns so it reads as a skyscraper
    /// rather than a cube.
    private static func towerSlots(count: Int, tileSize: CGSize) -> [Slot] {
        let perFace = max(1, Int((Double(count) / 4.0).rounded(.up)))
        var columns = max(1, Int((Double(perFace) / 2.4).squareRoot().rounded(.up)))
        if columns < 2 && perFace > 3 { columns = 2 }
        let rows = max(1, Int((Double(perFace) / Double(columns)).rounded(.up)))
        return rectangularFaceSlots(columns: columns, rows: rows, count: count, tileSize: tileSize, offsetX: 0, offsetZ: 0)
    }

    /// The four-face "windows on a box" layout shared by the tower and
    /// each building in the city — offset by `(offsetX, offsetZ)` so the
    /// city can place several of these side by side.
    private static func rectangularFaceSlots(columns: Int, rows: Int, count: Int, tileSize: CGSize,
                                              offsetX: CGFloat, offsetZ: CGFloat) -> [Slot] {
        let spacingX = tileSize.width * 1.08
        let spacingY = tileSize.height * 1.08

        let width = CGFloat(columns) * spacingX
        let halfW = width / 2
        let halfH = CGFloat(rows) * spacingY / 2

        var gridOffsets: [(CGFloat, CGFloat)] = []
        for r in 0..<rows {
            for c in 0..<columns {
                let gx = -halfW + spacingX * (CGFloat(c) + 0.5)
                let gy = -halfH + spacingY * (CGFloat(r) + 0.5)
                gridOffsets.append((gx, gy))
            }
        }

        var slots: [Slot] = []
        slots.reserveCapacity(count)

        faceLoop: for face in 0..<4 {
            for (gx, gy) in gridOffsets {
                if slots.count >= count { break faceLoop }
                let slot: Slot
                switch face {
                case 0: // front, faces +z
                    slot = Slot(x: gx + offsetX, y: gy, z: halfW + offsetZ, facingY: 0)
                case 1: // right, faces +x
                    slot = Slot(x: halfW + offsetX, y: gy, z: -gx + offsetZ, facingY: .pi / 2)
                case 2: // back, faces -z
                    slot = Slot(x: -gx + offsetX, y: gy, z: -halfW + offsetZ, facingY: .pi)
                default: // left, faces -x
                    slot = Slot(x: -halfW + offsetX, y: gy, z: gx + offsetZ, facingY: -.pi / 2)
                }
                slots.append(slot)
            }
        }

        return slots
    }

    // MARK: Pyramid

    /// A stepped pyramid (ziggurat): each row up narrows by one column per
    /// face until it tapers to a single tile at the apex.
    private static func pyramidSlots(count: Int, tileSize: CGSize) -> [Slot] {
        let spacingX = tileSize.width * 1.05
        let spacingY = tileSize.height * 1.05

        // Grow the base until every step of every face can hold enough
        // tiles between them to fit `count` — the initial guess is only a
        // starting point and can undershoot for larger counts, which would
        // otherwise strand leftover tiles outside the shape entirely.
        var baseColumns = max(2, Int((Double(count) / 16.0).squareRoot().rounded(.up)) + 1)
        while pyramidCapacity(baseColumns: baseColumns) < count { baseColumns += 1 }

        let rowColumns = Array(stride(from: baseColumns, through: 1, by: -1))
        let height = CGFloat(rowColumns.count) * spacingY
        let halfH = height / 2

        var slots: [Slot] = []
        slots.reserveCapacity(count)

        rowLoop: for (r, columns) in rowColumns.enumerated() {
            let width = CGFloat(columns) * spacingX
            let halfW = width / 2
            let gy = -halfH + spacingY * (CGFloat(r) + 0.5)

            let gxs = (0..<columns).map { -halfW + spacingX * (CGFloat($0) + 0.5) }

            for face in 0..<4 {
                for gx in gxs {
                    if slots.count >= count { break rowLoop }
                    let slot: Slot
                    switch face {
                    case 0: slot = Slot(x: gx, y: gy, z: halfW, facingY: 0)
                    case 1: slot = Slot(x: halfW, y: gy, z: -gx, facingY: .pi / 2)
                    case 2: slot = Slot(x: -gx, y: gy, z: -halfW, facingY: .pi)
                    default: slot = Slot(x: -halfW, y: gy, z: gx, facingY: -.pi / 2)
                    }
                    slots.append(slot)
                }
            }
        }

        return slots
    }

    /// Total tile capacity of a pyramid with the given base width — four
    /// faces, each a triangular stack of rows shrinking from `baseColumns`
    /// down to 1.
    private static func pyramidCapacity(baseColumns: Int) -> Int {
        2 * baseColumns * (baseColumns + 1)
    }

    // MARK: City

    /// A handful of smaller towers of varying footprint and height,
    /// scattered across a loose grid so they read as a skyline.
    private static func citySlots(count: Int, tileSize: CGSize) -> [Slot] {
        let spacingX = tileSize.width * 1.08
        let numBuildings = max(3, min(6, count / 10))
        let gridColumns = Int((Double(numBuildings)).squareRoot().rounded(.up))
        let cellSize = spacingX * 4.2

        var slots: [Slot] = []
        var remaining = count

        for i in 0..<numBuildings {
            guard remaining > 0 else { break }
            let buildingsLeft = numBuildings - i
            let thisCount = i == numBuildings - 1 ? remaining : max(4, remaining / buildingsLeft)

            let col = i % gridColumns
            let row = i / gridColumns
            let jitter = cellSize * 0.15
            let offsetX = (CGFloat(col) - CGFloat(gridColumns - 1) / 2) * cellSize + CGFloat.random(in: -jitter...jitter)
            let offsetZ = CGFloat(row) * cellSize + CGFloat.random(in: -jitter...jitter)

            let columns = thisCount > 24 ? 2 : 1
            let rows = max(1, Int((Double(thisCount) / (4.0 * Double(columns))).rounded(.up)))

            slots.append(contentsOf: rectangularFaceSlots(columns: columns, rows: rows, count: thisCount, tileSize: tileSize,
                                                            offsetX: offsetX, offsetZ: offsetZ))
            remaining -= thisCount
        }

        return slots
    }

    // MARK: Spheres

    /// Two or three photo-covered spheres side by side, each built from
    /// horizontal latitude rings of outward-facing tiles.
    private static func spheresSlots(count: Int, tileSize: CGSize) -> [Slot] {
        let numSpheres = Int.random(in: 2...3)
        let perSphere = max(6, count / numSpheres)

        let avgTileSpan = max(tileSize.width, tileSize.height) * 1.05
        let sphereRadius = avgTileSpan * CGFloat(Double(perSphere).squareRoot()) / (2 * .pi) * 1.8
        let centerSpacing = sphereRadius * 2.6

        let centersX = (0..<numSpheres).map { i in
            (CGFloat(i) - CGFloat(numSpheres - 1) / 2) * centerSpacing
        }

        var slots: [Slot] = []
        var remaining = count

        for (i, centerX) in centersX.enumerated() {
            guard remaining > 0 else { break }
            let thisCount = i == centersX.count - 1 ? remaining : min(perSphere, remaining)
            slots.append(contentsOf: sphereSlots(count: thisCount, radius: sphereRadius, centerX: centerX, tileSize: tileSize))
            remaining -= thisCount
        }

        return slots
    }

    private static func sphereSlots(count: Int, radius: CGFloat, centerX: CGFloat, tileSize: CGSize) -> [Slot] {
        let ringSpacing = max(tileSize.height, 40) * 1.05

        // Grow the ring count until the bands between them can hold
        // `count` tiles between them — the geometric guess below is only a
        // starting point, and a lopsided tile count assigned to this
        // particular sphere (see `spheresSlots`) can easily exceed it.
        var numRings = max(3, Int((CGFloat.pi * radius / ringSpacing).rounded()))
        while sphereCapacity(numRings: numRings, radius: radius, tileSize: tileSize) < count {
            numRings += 1
        }

        var slots: [Slot] = []
        var remaining = count

        for ring in 0..<numRings {
            guard remaining > 0 else { break }

            // Latitude from -pi/2 (bottom) to +pi/2 (top), one ring per band.
            let t = (CGFloat(ring) + 0.5) / CGFloat(numRings)
            let latitude = (t - 0.5) * .pi
            let ringRadius = radius * cos(latitude)
            let y = radius * sin(latitude)
            guard ringRadius > 1 else { continue }

            let circumference = 2 * .pi * ringRadius
            let tilesInRing = max(1, min(remaining, Int((circumference / (tileSize.width * 1.05)).rounded())))

            for i in 0..<tilesInRing {
                let azimuth = (CGFloat(i) / CGFloat(tilesInRing)) * 2 * .pi
                let x = centerX + ringRadius * sin(azimuth)
                let z = ringRadius * cos(azimuth)
                slots.append(Slot(x: x, y: y, z: z, facingY: azimuth))
            }
            remaining -= tilesInRing
        }

        return slots
    }

    /// Total tile capacity across `numRings` latitude bands at the given
    /// radius. Mirrors the placement loop above exactly, so growing
    /// `numRings` until this meets `count` guarantees that loop will place
    /// every tile.
    private static func sphereCapacity(numRings: Int, radius: CGFloat, tileSize: CGSize) -> Int {
        var capacity = 0
        for ring in 0..<numRings {
            let t = (CGFloat(ring) + 0.5) / CGFloat(numRings)
            let latitude = (t - 0.5) * .pi
            let ringRadius = radius * cos(latitude)
            guard ringRadius > 1 else { continue }
            let circumference = 2 * .pi * ringRadius
            capacity += max(1, Int((circumference / (tileSize.width * 1.05)).rounded()))
        }
        return capacity
    }

    // MARK: Wall

    /// A single flat mosaic wall, facing the camera. Always exact: `rows`
    /// is sized via `ceil(count / columns)`, so `columns * rows` can never
    /// undershoot `count`, and the fill loop below stops the moment it does
    /// — no leftover tiles, no gaps.
    private static func wallSlots(count: Int, tileSize: CGSize) -> [Slot] {
        let spacingX = tileSize.width * 1.05
        let spacingY = tileSize.height * 1.05

        // Aim for a wide-screen-ish wall rather than a tall column or a
        // single thin strip.
        let columns = max(1, Int((Double(count) * 1.6).squareRoot().rounded(.up)))
        let rows = max(1, Int((Double(count) / Double(columns)).rounded(.up)))

        let halfW = CGFloat(columns) * spacingX / 2
        let halfH = CGFloat(rows) * spacingY / 2

        var slots: [Slot] = []
        slots.reserveCapacity(count)

        fillLoop: for r in 0..<rows {
            for c in 0..<columns {
                if slots.count >= count { break fillLoop }
                let x = -halfW + spacingX * (CGFloat(c) + 0.5)
                let y = -halfH + spacingY * (CGFloat(r) + 0.5)
                slots.append(Slot(x: x, y: y, z: 0, facingY: 0))
            }
        }

        return slots
    }

    // MARK: Ring

    /// A stack of halo bands, each a ring of tiles standing on edge and
    /// facing outward — a "drum" of rings rather than one single halo.
    /// A single ring's radius would have to grow *linearly* with `count`
    /// to fit everyone around one circumference, which blows up into a
    /// shape far larger than any other (and, at high tile counts, further
    /// from center than the camera's projection can handle without
    /// distorting). Splitting across `ceil(sqrt(count / tilesPerBand))`
    /// bands instead keeps the radius growing with the square root of
    /// `count`, in line with every other shape here — always exact, since
    /// each band (and the last one especially) is handed a precise slice
    /// of `count`.
    private static func ringSlots(count: Int, tileSize: CGSize) -> [Slot] {
        let spacingX = tileSize.width * 1.05
        let spacingY = tileSize.height * 1.05
        let tilesPerBand = 8

        let bands = max(1, Int((Double(count) / Double(tilesPerBand)).squareRoot().rounded(.up)))
        let perBand = Int((Double(count) / Double(bands)).rounded(.up))
        let radius = max(spacingX, spacingX * CGFloat(perBand) / (2 * .pi))
        let halfH = CGFloat(bands - 1) * spacingY / 2

        var slots: [Slot] = []
        slots.reserveCapacity(count)
        var remaining = count

        for band in 0..<bands {
            guard remaining > 0 else { break }
            let thisCount = band == bands - 1 ? remaining : min(perBand, remaining)
            let y = -halfH + spacingY * CGFloat(band)

            for i in 0..<thisCount {
                let azimuth = (CGFloat(i) / CGFloat(thisCount)) * 2 * .pi
                let x = radius * sin(azimuth)
                let z = radius * cos(azimuth)
                slots.append(Slot(x: x, y: y, z: z, facingY: azimuth))
            }
            remaining -= thisCount
        }

        return slots
    }
}
