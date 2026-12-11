import Cocoa

/// What a shape needs to know about the scene.
struct MovingPhotos3DContext {
    /// The scene's side (the screen's larger dimension).
    let sceneSide: Float
    /// Photos across the screen (the "Fewer Photos … Many" setting).
    let gridSize: Int
    /// "Photos form words" text choices.
    let texts: [String]
    let hasPrevious: Bool
    let previousShape: MovingPhotos3DShape?

    /// The usual photo size: the scene's side over the grid size.
    var photoSize: Float { sceneSide / Float(gridSize) }
    /// About how many photos a shape uses: gridSize³.
    var typicalCount: Int { gridSize * gridSize * gridSize }
}

/// One shape's photo placements and behaviour (the original's
/// `LayerArrangement` subclasses).
struct MovingPhotos3DLayout {
    enum Kind {
        /// Photos fly to the placements.
        case shape
        /// Photos fly off into the distance, to come back with new pictures.
        case offscreen
        /// Photos stay put and change to new pictures.
        case replace
    }

    var kind: Kind = .shape
    /// In the order the photos go to them.
    var placements: [MovingPhotos3DPlacement] = []
    var photoSize: Float
    /// Moves the camera further back (or nearer) than usual for this shape.
    var additionalZDistance: Float = 0
    var mayBeRotated = true
    var alwaysRotate = false
    /// How many times longer than usual to hold the finished shape.
    var holdMultiplier: Float = 1

    var isVisible: Bool { kind == .shape }
}

/// The shapes, with the original's names (from its Shapes tab) and how often
/// each is chosen.
enum MovingPhotos3DShape: String, CaseIterable {
    case sphere, largerSphere, cube, rings, spiral, squareTube, cityBlock, clock, checkerboards
    case curvingWall, curvingSurface, flatSurface, scattered, words, offscreen, replace

    var id: String { rawValue }

    var title: String {
        switch self {
        case .sphere: return "Sphere"
        case .largerSphere: return "Larger sphere"
        case .cube: return "Cube"
        case .rings: return "Rings"
        case .spiral: return "Spiral"
        case .squareTube: return "Square tube"
        case .cityBlock: return "City block with buildings"
        case .clock: return "Clock"
        case .checkerboards: return "Checkerboards"
        case .curvingWall: return "Curving wall"
        case .curvingSurface: return "Curving surface"
        case .flatSurface: return "Flat surface"
        case .scattered: return "Scattered photos"
        case .words: return "Photos form words"
        case .offscreen: return "Move photos offscreen"
        case .replace: return "Replace photos with new ones"
        }
    }

    /// Relative frequency, as in the original.
    var weight: Int {
        switch self {
        case .spiral: return 70
        case .words: return 66
        case .offscreen, .replace: return 50
        default: return 100
        }
    }

    /// Whether this shape may come next. Offscreen and Replace only follow a
    /// visible shape; nothing repeats itself straight away.
    func canFollow(_ previous: MovingPhotos3DShape?) -> Bool {
        guard let previous else { return self != .offscreen && self != .replace }
        if previous == self { return false }
        if self == .offscreen || self == .replace {
            return previous != .offscreen && previous != .replace
        }
        return true
    }

    func layout(_ c: MovingPhotos3DContext) -> MovingPhotos3DLayout {
        switch self {
        case .flatSurface: return Self.surface(c, kind: .flat)
        case .curvingSurface: return Self.surface(c, kind: .mound)
        case .scattered: return Self.surface(c, kind: .scattered)
        case .sphere: return Self.sphere(c, radius: c.sceneSide * 0.5, count: c.typicalCount, large: false)
        case .largerSphere:
            return Self.sphere(c, radius: c.sceneSide * 3, count: Int(Float(c.typicalCount) * 1.33), large: true)
        case .cube: return Self.cube(c)
        case .spiral: return Self.spiral(c)
        case .squareTube: return Self.squareTube(c)
        case .checkerboards: return Self.checkerboards(c)
        case .curvingWall: return Self.curvingWall(c)
        case .rings: return Self.rings(c)
        case .clock: return Self.clock(c)
        case .words: return Self.words(c)
        case .cityBlock: return Self.cityBlock(c)
        case .offscreen:
            var layout = MovingPhotos3DLayout(kind: .offscreen, photoSize: c.photoSize)
            layout.placements = [Self.repository(sceneSide: c.sceneSide)]
            return layout
        case .replace:
            return MovingPhotos3DLayout(kind: .replace, photoSize: c.photoSize)
        }
    }

    /// Where photos wait offscreen: far away, high up, edge-on.
    static func repository(sceneSide s: Float) -> MovingPhotos3DPlacement {
        MovingPhotos3DPlacement(x: s / 2, y: -9 * s, z: 1.5 * s, rX: 3 * .pi / 2)
    }

    private static func percent() -> Int { Int.random(in: 0...99) }

    // MARK: Surfaces (flat, curving, scattered)

    private enum SurfaceKind { case flat, mound, scattered }

    /// A wall of photos facing the viewer, three scenes wide, photos a tenth
    /// of their size apart; curved into hills, or scattered in depth.
    private static func surface(_ c: MovingPhotos3DContext, kind: SurfaceKind) -> MovingPhotos3DLayout {
        var layout = MovingPhotos3DLayout(photoSize: c.photoSize)
        let s = c.sceneSide, size = c.photoSize
        let step = size + (size + size) * 0.1 * 0.5
        let width = s * 3, height = s * 3
        let columns = Int(width / step), rows = Int(height / step)
        let multiplier = Float.random(in: -0.3...0.3), cycles = Float.random(in: 0.15...0.5)
        for row in stride(from: rows - 1, through: 0, by: -1) {
            let z = Float(row) * step - height * 0.5 - s * 0.1666 + step * 0.5
            for column in 0..<columns {
                let x = Float(column) * step - width * 0.5 + step * 0.5
                let y: Float
                switch kind {
                case .flat: y = 0
                case .mound:
                    y = Float(Double(sin(Double(z * cycles * 2) * .pi / Double(s)))
                              * sin(Double(x * cycles * 2) * .pi / Double(s)) * Double(s) * 0.8 * Double(multiplier))
                case .scattered: y = Float.random(in: -1.3...1.3) * height * 0.5
                }
                layout.placements.append(MovingPhotos3DPlacement(x: x, y: y, z: z, rX: .pi / 2))
            }
        }
        let p = percent()
        switch kind {
        case .scattered:
            if p <= 49 { layout.placements.sortByDistanceFromRandomPlacement() } else { layout.placements.randomize() }
            layout.additionalZDistance = -200
        case .flat, .mound:
            if p <= 69 {
                layout.placements.sortByDistanceFromRandomPlacement()
            } else if p < 85 || !c.hasPrevious {
                layout.placements.randomize()
            }
            layout.additionalZDistance = kind == .flat ? Float.random(in: -400 ... -200) : Float.random(in: 0...400)
        }
        return layout
    }

    // MARK: Spheres

    /// Photos spread evenly over a sphere along a spiral (φ = acos(h),
    /// θ = √(Nπ)·φ), each facing outward and sized so they tile it.
    private static func sphere(_ c: MovingPhotos3DContext, radius: Float, count n: Int, large: Bool) -> MovingPhotos3DLayout {
        let side = sqrt(radius * radius * 4 * .pi / Float(n))
        var layout = MovingPhotos3DLayout(photoSize: large ? c.photoSize : side)
        for k in stride(from: n, through: 1, by: -1) {
            let phi = Float(acos(-1 + (2 * Double(k) - 1) / Double(n)))
            let theta = Float(sqrt(Double(n) * .pi) * Double(phi))
            let r = radius + Float.random(in: 0...4)
            var placement = MovingPhotos3DPlacement(x: r * cos(theta) * sin(phi), y: r * sin(theta) * sin(phi),
                                                    z: r * cos(phi), rX: phi, rZ: theta + .pi / 2)
            if !large {
                // Slightly smaller towards the poles, where the spiral is denser.
                placement.scale = 1 - abs(cos(phi)) * (n < 100 ? 0.3 : 0.15)
            }
            layout.placements.append(placement)
        }
        if large {
            if percent() < 50 { layout.placements.randomize() } else { layout.placements.sortByDistanceFromRandomPlacement() }
            if percent() < 50 { layout.placements.reverse() }
            layout.additionalZDistance = radius * Float.random(in: 1.55...1.8)
        } else {
            if Int.random(in: 1...100) <= 74 && !(c.previousShape == .spiral) { layout.placements.randomize() }
            if percent() <= 19 { layout.placements.reverse() }
            layout.additionalZDistance = Float.random(in: -200 ... -150)
        }
        return layout
    }

    // MARK: Cube, tube, checkerboards

    /// A cube, (gridSize − 1)² photos to a face, turned 45° about the vertical.
    private static func cube(_ c: MovingPhotos3DContext) -> MovingPhotos3DLayout {
        var layout = MovingPhotos3DLayout(photoSize: c.photoSize)
        let n = max(c.gridSize - 1, 1)
        let spacing = c.photoSize + 0.1
        let half = spacing * Float(n) / 2
        func offset(_ i: Int) -> Float { (Float(i) - Float(n - 1) / 2) * spacing }
        let turn: Float = .pi / 4
        for (z, rX) in [(half, Float(0)), (-half, Float.pi)] {
            for i in 0..<n {
                for j in 0..<n {
                    let u = offset(i), v = offset(j)
                    layout.placements.append(MovingPhotos3DPlacement(
                        x: u * cos(turn) - v * sin(turn), y: u * sin(turn) + v * cos(turn), z: z, rX: rX, rZ: turn))
                }
            }
        }
        for k in 0..<4 {
            let alpha = turn + Float(k) * .pi / 2
            let normal = SIMD2(cos(alpha), sin(alpha)), tangent = SIMD2(-sin(alpha), cos(alpha))
            for i in 0..<n {
                for j in 0..<n {
                    let p = normal * half + tangent * offset(i)
                    layout.placements.append(MovingPhotos3DPlacement(x: p.x, y: p.y, z: offset(j),
                                                                     rX: .pi / 2, rZ: alpha + .pi / 2))
                }
            }
        }
        if percent() <= 49 { layout.placements.sortByDistanceFromRandomPlacement() } else { layout.placements.randomize() }
        layout.alwaysRotate = true
        layout.additionalZDistance = Float.random(in: 0...200)
        return layout
    }

    /// A square tunnel running away from the viewer: (gridSize − 1) photos
    /// across each side, 2·gridSize long.
    private static func squareTube(_ c: MovingPhotos3DContext) -> MovingPhotos3DLayout {
        var layout = MovingPhotos3DLayout(photoSize: c.photoSize)
        let across = max(c.gridSize - 1, 1), length = 2 * c.gridSize
        let spacing = c.photoSize * 1.01
        let half = Float(across) * spacing / 2
        func a(_ i: Int) -> Float { (Float(i) - Float(across - 1) / 2) * spacing }
        func l(_ j: Int) -> Float { (Float(j) - Float(length - 1) / 2) * spacing }
        for j in 0..<length {
            for i in 0..<across {
                layout.placements.append(MovingPhotos3DPlacement(x: a(i), y: l(j), z: half))
                layout.placements.append(MovingPhotos3DPlacement(x: a(i), y: l(j), z: -half, rX: .pi))
                layout.placements.append(MovingPhotos3DPlacement(x: half, y: l(j), z: a(i), rX: .pi / 2, rZ: .pi / 2))
                layout.placements.append(MovingPhotos3DPlacement(x: -half, y: l(j), z: a(i), rX: .pi / 2, rZ: -.pi / 2))
            }
        }
        if percent() <= 49 { layout.placements.sortByDistanceFromRandomPlacement() } else { layout.placements.randomize() }
        layout.additionalZDistance = -200
        return layout
    }

    /// Two horizontal checkerboards, one above the other, each holding the
    /// squares the other leaves out.
    private static func checkerboards(_ c: MovingPhotos3DContext) -> MovingPhotos3DLayout {
        var layout = MovingPhotos3DLayout(photoSize: c.photoSize)
        let count = c.gridSize * 3
        let spacing = c.photoSize * 1.01
        let separation = c.sceneSide * 0.4
        func o(_ i: Int) -> Float { (Float(i) - Float(count - 1) / 2) * spacing }
        for i in 0..<count {
            for j in 0..<count {
                layout.placements.append(MovingPhotos3DPlacement(x: o(i), y: o(j), z: (i + j) % 2 == 0 ? separation : -separation))
            }
        }
        layout.placements.sortByDistanceFromRandomPlacement()
        layout.alwaysRotate = true
        layout.additionalZDistance = Float.random(in: 150...350)
        return layout
    }

    // MARK: Spiral, wall, rings

    /// A six-turn spiral staircase of photos lying flat.
    private static func spiral(_ c: MovingPhotos3DContext) -> MovingPhotos3DLayout {
        var layout = MovingPhotos3DLayout(photoSize: c.photoSize)
        let radius = c.sceneSide * 0.6, height = c.sceneSide * 2.5
        let n = Int(Float(c.typicalCount) * 0.66)
        let start = Float.random(in: 0..<(2 * .pi))
        for i in 0..<n {
            let angle = start + Float(i) * 12 * .pi / Float(n + 1)
            let z = -height / 2 + Float(i + 1) * height / Float(n)
            layout.placements.append(MovingPhotos3DPlacement(x: radius * cos(angle), y: radius * sin(angle), z: z,
                                                             rZ: angle + .pi / 2))
        }
        let p = percent()
        if p < 10 { layout.placements.randomize() } else if p < 20 { layout.placements.reverse() }
        layout.alwaysRotate = true
        layout.additionalZDistance = 200
        return layout
    }

    /// A tall wall curving round the viewer.
    private static func curvingWall(_ c: MovingPhotos3DContext) -> MovingPhotos3DLayout {
        var layout = MovingPhotos3DLayout(photoSize: c.photoSize)
        let s = c.sceneSide
        let radius = 2 * s, height = 2 * s, centerY = -2 * s
        let begin: Float = 0.2 * .pi, end: Float = 0.8 * .pi
        let spacing = c.photoSize * 1.03
        let columns = max(Int((radius * (end - begin) / spacing).rounded()), 1)
        let rows = max(Int((height / spacing).rounded(.up)), 1)
        for row in 0..<rows {
            let z = -height * 11 / 24 + Float(row) * spacing
            for column in 0..<columns {
                let angle = begin + Float(column) * (end - begin) / Float(columns)
                layout.placements.append(MovingPhotos3DPlacement(x: radius * cos(angle), y: centerY + radius * sin(angle),
                                                                 z: z, rX: .pi / 2, rZ: angle + .pi / 2))
            }
        }
        let p = percent()
        if p <= 89 {
            layout.placements.sortByDistanceFromRandomPlacement()
        } else if p < 95 || !c.hasPrevious {
            layout.placements.randomize()
        }
        layout.additionalZDistance = -200
        return layout
    }

    /// Concentric rings of photos standing on edge, 2…6 photos in radius,
    /// each ring tilted its own way.
    private static func rings(_ c: MovingPhotos3DContext) -> MovingPhotos3DLayout {
        var layout = MovingPhotos3DLayout(photoSize: c.photoSize)
        let size = c.photoSize
        for k in 1...5 {
            let radius = Float(k + 1) * size
            let count = 6 * (k + 1)
            let tilt = MovingPhotos3DPlacement(x: 0, y: 0, z: 0, rX: Float.random(in: -0.7...0.7),
                                               rY: Float.random(in: -0.7...0.7), rZ: Float.random(in: 0..<(2 * .pi)))
            for i in 0..<count {
                let angle = Float(i) * 2 * .pi / Float(count)
                let flat = MovingPhotos3DPlacement(x: radius * cos(angle), y: radius * sin(angle), z: 0,
                                                   rX: .pi / 2, rZ: angle + .pi / 2)
                layout.placements.append(flat.rotatedAndDisplaced(by: tilt))
            }
        }
        layout.placements.sortByDistanceFromRandomPlacement()
        layout.mayBeRotated = false
        layout.additionalZDistance = 6 * size * 1.09
        return layout
    }

    // MARK: Clock

    /// A clock showing the time: a rim of photos, and hour, minute and
    /// second hands made of photos.
    private static func clock(_ c: MovingPhotos3DContext) -> MovingPhotos3DLayout {
        var layout = MovingPhotos3DLayout(photoSize: c.photoSize)
        let size = c.photoSize
        let radius = c.sceneSide * 1.32
        // The rim: two bands of photos standing edge-on round the face.
        for (count, r, rX) in [(48, radius, Float.pi), (45, radius * 0.945, Float(0))] {
            for i in 0..<count {
                let a = Float(i) * 2 * .pi / Float(count)
                layout.placements.append(MovingPhotos3DPlacement(x: r * sin(a), y: 0, z: r * cos(a), rX: rX, rY: a))
            }
        }
        let date = Calendar.current.dateComponents([.hour, .minute, .second], from: Date())
        let hours = Float((date.hour ?? 0) % 12) + Float(date.minute ?? 0) / 60
        let minutes = Float(date.minute ?? 0) + Float(date.second ?? 0) / 60
        let seconds = Float(date.second ?? 0)
        // Hands, in the face's plane (x right, z up), facing the viewer.
        for (angle, length, depth) in [(hours / 12 * 2 * .pi, radius * 0.55, Float(0)),
                                       (minutes / 60 * 2 * .pi, radius * 0.8, size * 0.43),
                                       (seconds / 60 * 2 * .pi, radius * 0.9, size * 0.86)] {
            let count = Int(length / size)
            for i in 0..<count {
                let r = (Float(i) + 0.5) * size
                layout.placements.append(MovingPhotos3DPlacement(x: r * sin(angle), y: -depth, z: r * cos(angle),
                                                                 rX: .pi / 2, rY: angle))
            }
        }
        layout.placements.sortByDistanceFromRandomPlacement()
        layout.mayBeRotated = false
        layout.additionalZDistance = radius * 1.2
        return layout
    }

    // MARK: Words

    /// The text spelled out with one photo per pixel.
    private static func words(_ c: MovingPhotos3DContext) -> MovingPhotos3DLayout {
        var layout = MovingPhotos3DLayout(photoSize: c.photoSize)
        let choices = c.texts.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let text = choices.randomElement() ?? MovingPhotos3DSettings.defaultText
        let target = Int(Float(c.typicalCount) * 1.33)
        let pixels = pixelArray(for: text, maximumCount: target)
        let size = c.photoSize
        let width = Float(pixels.width), height = Float(pixels.height)
        for (column, row) in pixels.lit {
            layout.placements.append(MovingPhotos3DPlacement(x: (Float(column) - width / 2) * size, y: 0,
                                                             z: (height / 2 - Float(row)) * size, rX: .pi / 2))
        }
        let p = percent()
        if p <= 39 && c.hasPrevious {
            layout.placements.randomize()
        } else if p <= 49 {
            layout.placements.reverse()
        } else if p <= 69 {
            layout.placements.sortByDistance(from: MovingPhotos3DPlacement(x: -width * size, y: 0, z: 0))
        }
        layout.holdMultiplier = Float.random(in: 1...3)
        layout.additionalZDistance = width * size * 0.47
        return layout
    }

    /// Renders the text small enough that its lit pixels are at most
    /// `maximumCount`, and lists them (column, row from the top).
    private static func pixelArray(for text: String, maximumCount: Int) -> (width: Int, height: Int, lit: [(Int, Int)]) {
        var best: (Int, Int, [(Int, Int)]) = (0, 0, [])
        for pointSize in stride(from: 40, through: 6, by: -1) {
            let font = NSFont.boldSystemFont(ofSize: CGFloat(pointSize))
            let attributed = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: NSColor.white])
            let bounds = attributed.boundingRect(with: NSSize(width: 10_000, height: 1000), options: [.usesLineFragmentOrigin])
            let width = Int(bounds.width.rounded(.up)) + 2, height = Int(bounds.height.rounded(.up)) + 2
            guard width > 0, height > 0,
                  let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
            else { continue }
            context.setShouldAntialias(false)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            attributed.draw(at: NSPoint(x: 1, y: 1 - font.descender))
            NSGraphicsContext.restoreGraphicsState()
            guard let data = context.data?.assumingMemoryBound(to: UInt8.self) else { continue }
            var lit: [(Int, Int)] = []
            for row in 0..<height {
                for column in 0..<width where data[row * width + column] > 127 {
                    lit.append((column, row))
                }
            }
            best = (width, height, lit)
            if lit.count <= maximumCount { break }
        }
        return best
    }

    // MARK: City block

    /// A floor of photos with buildings standing on it: walls of photos,
    /// a storey at a time, with flat or peaked roofs.
    private static func cityBlock(_ c: MovingPhotos3DContext) -> MovingPhotos3DLayout {
        var layout = MovingPhotos3DLayout(photoSize: c.photoSize)
        let size = c.photoSize
        let n = c.gridSize
        let spacing = size * 1.05
        let floorZ = -2.1 * size
        func o(_ i: Int) -> Float { (Float(i) - Float(n - 1) / 2) * spacing }
        var floor: [MovingPhotos3DPlacement] = []
        for i in 0..<n {
            for j in 0..<n {
                floor.append(MovingPhotos3DPlacement(x: o(i), y: o(j), z: floorZ))
            }
        }
        var buildings: [MovingPhotos3DPlacement] = []
        var cells = Array(0..<(n * n)).shuffled()
        let budget = Int(Float(c.typicalCount) * 0.75)
        while buildings.count < budget, let cell = cells.popLast() {
            let cx = o(cell / n), cy = o(cell % n)
            let stories = Int.random(in: 1...max(2, n))
            let half = size / 2
            for story in 0..<stories {
                let z = floorZ + half + Float(story) * size * 1.002
                buildings.append(MovingPhotos3DPlacement(x: cx, y: cy - half, z: z, rX: .pi / 2))
                buildings.append(MovingPhotos3DPlacement(x: cx + half, y: cy, z: z, rX: .pi / 2, rZ: .pi / 2))
                buildings.append(MovingPhotos3DPlacement(x: cx, y: cy + half, z: z, rX: .pi / 2, rZ: .pi))
                buildings.append(MovingPhotos3DPlacement(x: cx - half, y: cy, z: z, rX: .pi / 2, rZ: -.pi / 2))
            }
            let top = floorZ + Float(stories) * size * 1.002
            if Bool.random() {
                buildings.append(MovingPhotos3DPlacement(x: cx, y: cy, z: top))
            } else {
                // A peaked roof: two photos leaning together.
                let lean: Float = .pi / 4, rise = half * 0.7071
                buildings.append(MovingPhotos3DPlacement(x: cx, y: cy - half * 0.5, z: top + rise / 2 + 1, rX: lean))
                buildings.append(MovingPhotos3DPlacement(x: cx, y: cy + half * 0.5, z: top + rise / 2 + 1, rX: -lean))
            }
        }
        layout.placements = floor + buildings
        if c.hasPrevious && percent() <= 49 { layout.placements.sortByDistanceFromRandomPlacement() }
        layout.additionalZDistance = -200
        return layout
    }
}
