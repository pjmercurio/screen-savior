import CoreGraphics
import simd

/// One mosaic: which tile photo stands in for each cell of the next photo.
/// Cells are `columns × columns` (every cell has the screen's shape, so the
/// grid as a whole does too), row 0 at the top.
struct PhotoMosaicPlan {
    let columns: Int
    /// Tile-set index for each cell.
    let tiles: [Int32]
    /// Per cell: the colour of the patch it stands in for minus the tile's
    /// own average colour (sRGB), for tinting.
    let tintOffsets: [SIMD3<Float>]
    /// Per cell, 0…1: when, during the dissolve, it fades out.
    let delays: [Float]
    /// The cell the previous photo became.
    let anchorCell: Int

    var anchorColumn: Int { anchorCell % columns }
    var anchorRow: Int { anchorCell / columns }
}

/// Matches tile photos to the cells of a target photo by colour.
enum PhotoMosaicPlanner {

    /// How many of the closest tiles by average colour get the full 3×3
    /// comparison.
    private static let candidateCount = 40
    /// A tile isn't reused within this many cells of itself.
    private static let repeatRadius = 3

    /// Plans a mosaic of `target` (cropped to `screenAspect` around its `focus` region,
    /// exactly as it's shown full screen).
    /// The photo at tile index `anchor` takes the central-ish cell that
    /// suits it best; neither it nor `target`'s own tile (`targetTile`)
    /// appear anywhere else.
    static func plan(target: CGImage, focus: SIMD4<Float>, screenAspect: Float, columns n: Int,
                     tiles set: PhotoMosaicTileSet, anchor: Int, targetTile: Int?) -> PhotoMosaicPlan? {
        let cellCount = n * n
        guard set.count > 0, let cells = cellFingerprints(target: target, focus: focus, screenAspect: screenAspect, columns: n) else {
            return nil
        }

        var tiles = [Int32](repeating: -1, count: cellCount)
        var uses = [Int32](repeating: 0, count: set.count)
        var excluded = [Bool](repeating: false, count: set.count)
        excluded[anchor] = true
        if let targetTile { excluded[targetTile] = true }
        // Flat copies, so the inner loop is plain float maths (fast even in
        // unoptimised builds).
        var tileMeanLabs = [Float](repeating: 0, count: set.count * 3)
        for (index, lab) in set.meanLabs.enumerated() {
            tileMeanLabs[index * 3] = lab.x
            tileMeanLabs[index * 3 + 1] = lab.y
            tileMeanLabs[index * 3 + 2] = lab.z
        }

        // The previous photo goes in the cell near the middle it matches best.
        var anchorCell = (n / 2) * n + n / 2
        var bestAnchorScore = Float.greatestFiniteMagnitude
        set.signatures.withUnsafeBufferPointer { tileSignatures in
            cells.signatures.withUnsafeBufferPointer { cellSignatures in
                for row in (n / 4)..<max(n * 3 / 4, n / 4 + 1) {
                    for column in (n / 4)..<max(n * 3 / 4, n / 4 + 1) {
                        let cell = row * n + column
                        let score = distance(cellSignatures.baseAddress! + cell * 27,
                                             tileSignatures.baseAddress! + anchor * 27)
                        if score < bestAnchorScore {
                            bestAnchorScore = score
                            anchorCell = cell
                        }
                    }
                }
            }
        }
        tiles[anchorCell] = Int32(anchor)

        var candidates = [Int](repeating: 0, count: candidateCount)
        var candidateScores = [Float](repeating: 0, count: candidateCount)
        excluded.withUnsafeBufferPointer { excluded in
        tileMeanLabs.withUnsafeBufferPointer { meanLabs in
        set.signatures.withUnsafeBufferPointer { tileSignatures in
        cells.signatures.withUnsafeBufferPointer { cellSignatures in
        tiles.withUnsafeMutableBufferPointer { tiles in
        uses.withUnsafeMutableBufferPointer { uses in
        candidates.withUnsafeMutableBufferPointer { candidates in
        candidateScores.withUnsafeMutableBufferPointer { candidateScores in
            for cell in (0..<cellCount).shuffled() where cell != anchorCell {
                // Pre-filter: the tiles closest by average colour.
                let target = cells.meanLabs[cell]
                let tx = target.x, ty = target.y, tz = target.z
                let tileCount = set.count
                var found = 0
                var tile = 0
                while tile < tileCount {
                    if !excluded[tile] {
                        let dx = meanLabs[tile * 3] - tx, dy = meanLabs[tile * 3 + 1] - ty, dz = meanLabs[tile * 3 + 2] - tz
                        let score = dx * dx + dy * dy + dz * dz
                        if found < candidateCount || score < candidateScores[found - 1] {
                            var slot = min(found, candidateCount - 1)
                            while slot > 0 && candidateScores[slot - 1] > score {
                                candidateScores[slot] = candidateScores[slot - 1]
                                candidates[slot] = candidates[slot - 1]
                                slot -= 1
                            }
                            candidateScores[slot] = score
                            candidates[slot] = tile
                            if found < candidateCount { found += 1 }
                        }
                    }
                    tile += 1
                }

                // Full comparison, preferring tiles used less, and never a
                // tile already used close by.
                let row = cell / n, column = cell % n
                var best = -1, bestScore = Float.greatestFiniteMagnitude
                var fallback = -1, fallbackScore = Float.greatestFiniteMagnitude
                var k = 0
                while k < found {
                    let candidate = candidates[k]
                    let score = distance(cellSignatures.baseAddress! + cell * 27,
                                         tileSignatures.baseAddress! + candidate * 27)
                        * (1 + 0.3 * Float(uses[candidate]))
                    if score < fallbackScore { fallbackScore = score; fallback = candidate }
                    if score < bestScore && !isUsedNearby(candidate, row: row, column: column, columns: n, tiles: tiles) {
                        bestScore = score
                        best = candidate
                    }
                    k += 1
                }
                let chosen = best >= 0 ? best : max(fallback, 0)
                tiles[cell] = Int32(chosen)
                uses[chosen] += 1
            }
        }
        }
        }
        }
        }
        }
        }
        }

        var offsets = [SIMD3<Float>](repeating: .zero, count: cellCount)
        for cell in 0..<cellCount {
            offsets[cell] = cells.means[cell] - set.means[Int(tiles[cell])]
        }
        let delays = (0..<cellCount).map { _ in Float.random(in: 0...1) }
        return PhotoMosaicPlan(columns: n, tiles: tiles, tintOffsets: offsets, delays: delays, anchorCell: anchorCell)
    }

    private static func distance(_ a: UnsafePointer<Float>, _ b: UnsafePointer<Float>) -> Float {
        var sum: Float = 0
        var k = 0
        while k < 27 {
            let d = a[k] - b[k]
            sum += d * d
            k += 1
        }
        return sum
    }

    private static func isUsedNearby(_ tile: Int, row: Int, column: Int, columns n: Int,
                                     tiles: UnsafeMutableBufferPointer<Int32>) -> Bool {
        let value = Int32(tile)
        var r = max(row - repeatRadius, 0)
        while r <= min(row + repeatRadius, n - 1) {
            var c = max(column - repeatRadius, 0)
            while c <= min(column + repeatRadius, n - 1) {
                if tiles[r * n + c] == value { return true }
                c += 1
            }
            r += 1
        }
        return false
    }

    /// The target's fingerprint per cell: 27 L*a*b* floats (3×3), average
    /// sRGB and average L*a*b*. The target is drawn into a square bitmap of
    /// `columns × 12` pixels a side — each cell 12×12, each fingerprint
    /// sub-cell 4×4 — stretched from the screen-shaped crop, so the cells
    /// keep the screen's shape.
    private static func cellFingerprints(target: CGImage, focus: SIMD4<Float>, screenAspect: Float, columns n: Int)
        -> (signatures: [Float], means: [SIMD3<Float>], meanLabs: [SIMD3<Float>])? {
        let side = n * 12
        // Crop to the screen's shape (as the photo is shown full screen),
        // then squash that into the square bitmap.
        guard let cropped = PhotoMosaicCrop.crop(target, targetAspect: screenAspect, focus: focus),
              let bitmap = renderStretched(cropped, side: side) else {
            return nil
        }
        var signatures = [Float](repeating: 0, count: n * n * 27)
        var means = [SIMD3<Float>](repeating: .zero, count: n * n)
        var meanLabs = [SIMD3<Float>](repeating: .zero, count: n * n)
        bitmap.withUnsafeBufferPointer { pixels in
            for row in 0..<n {
                for column in 0..<n {
                    let print = PhotoMosaicColor.fingerprint(pixels: pixels.baseAddress!, bytesPerRow: side * 4,
                                                             x0: column * 12, y0: row * 12, width: 12, height: 12)
                    let cell = row * n + column
                    for k in 0..<27 { signatures[cell * 27 + k] = print.signature[k] }
                    means[cell] = print.mean
                    meanLabs[cell] = print.meanLab
                }
            }
        }
        return (signatures, means, meanLabs)
    }

    /// Draws the image to fill the whole square, ignoring its shape.
    private static func renderStretched(_ image: CGImage, side: Int) -> [UInt8]? {
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        let ok = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8,
                                          bytesPerRow: side * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            context.interpolationQuality = .high
            // CoreGraphics' origin is bottom-left, but bitmap row 0 is the
            // top of the image either way, as the cells expect.
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        return ok ? bytes : nil
    }
}
