import Cocoa
import QuartzCore

/// Hosts and animates the photo tiles: they fly free, periodically
/// assemble into one or two rotating shapes — a skyscraper, a pyramid, a
/// small city, a few spheres, a mosaic wall, or a standing ring, picked at
/// random each time (see `PhotoShapeGenerator`) — hold, then scatter and
/// repeat for as long as the screensaver is active. Every tile is always
/// assigned a slot in exactly one shape, so nothing is ever left floating
/// on the sidelines while the structure(s) hold.
///
/// Unlike Bouncing Windows, these tiles have no "real" position to return
/// to (they're synthetic photo content, not real captured windows), so
/// waking this screensaver gives every tile a fast outward kick and lets
/// it fly straight off-screen without bouncing back — see
/// `scatterAllTiles` — and only ends the show once every tile has
/// actually cleared the frame. `AppDelegate` hands control of the system
/// back the instant the user wakes it, so this can take its time without
/// making anyone wait.
final class PhotoTowerOverlayView: ScreensaverOverlayView {

    /// Dark diagonal backdrop the tower flies in front of, replacing a
    /// desktop screenshot — Photo Tower's tiles are synthetic content, so
    /// there's no real desktop to blend with.
    static let backgroundGradientColors: [CGColor] = [
        NSColor(calibratedRed: 0.07, green: 0.08, blue: 0.12, alpha: 1).cgColor,
        NSColor(calibratedRed: 0.01, green: 0.01, blue: 0.02, alpha: 1).cgColor
    ]

    private enum BuildPhase {
        case scattering
        case assembled
    }

    private let tilesHost = PassthroughView()
    private var tiles: [PhotoTile] = []
    private let settings = PhotoTowerSettings.shared

    private var buildPhase: BuildPhase = .scattering
    private var buildPhaseElapsed: CGFloat = 0
    private let scatterDuration: CGFloat = 6
    private let assembledDuration: CGFloat = 16

    private var buildingYaw: CGFloat = 0
    private var buildingCenter: (CGFloat, CGFloat, CGFloat) = (0, 0, 150)
    private var lastShape: PhotoShapeGenerator.ShapeKind?

    /// Safety net for `contentIsAllHome`, which normally waits for every
    /// tile to genuinely fly past the screen edge (see
    /// `PhotoTile.isExiting`). Exiting tiles move at a fixed, fast speed
    /// (see `PhotoTile.stepFreeFly`) specifically so the whole burst clears
    /// the screen in about a second; this just bounds cleanup in case a
    /// tile somehow never gets there — the system is already responsive
    /// again well before this by the time `AppDelegate` reacts to the
    /// wake, so it's not anything the user is waiting on.
    private let wakeSafetyTimeout: CGFloat = 2.5
    private var wakeElapsed: CGFloat = 0

    /// Height, relative to width, every photo tile is built at — a 4:3
    /// portrait card regardless of the size the user picks.
    private static let tileAspectRatio: CGFloat = 120.0 / 90.0

    override init(frame: NSRect) {
        super.init(frame: frame)
        tilesHost.wantsLayer = true
        tilesHost.layer = CALayer()
        tilesHost.frame = bounds
        tilesHost.autoresizingMask = [.width, .height]
        addSubview(tilesHost)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// Builds the tile pool from current settings and kicks off the show.
    func configure(screenFrame: CGRect) {
        // Positive z sits in front of the screen plane, towards the
        // camera — the shapes were sitting just behind it, which read as
        // small and distant. This is well clear of the perspective
        // projection's blow-up point (the 900pt eye distance in
        // `PhotoTile.syncLayer`) even for the widest shape at max tile
        // count.
        buildingCenter = (screenFrame.midX, screenFrame.midY, 150)
        buildTiles(bounds: screenFrame)
        startShow()
    }

    private func buildTiles(bounds screenBounds: CGRect) {
        tilesHost.layer?.sublayers?.forEach { $0.removeFromSuperlayer() }
        tiles.removeAll()
        buildPhase = .scattering
        buildPhaseElapsed = 0
        buildingYaw = 0

        let desiredCount = max(settings.tileCount, 8)
        let tileSize = CGSize(width: settings.photoSize, height: settings.photoSize * PhotoTowerOverlayView.tileAspectRatio)

        // Bigger tiles need a higher-resolution thumbnail, or they'd just
        // be a blurrier image stretched larger.
        let maxPixelSize = max(400, tileSize.width * 3)
        let images = PhotoLibraryProvider.loadImages(maxCount: desiredCount, maxPixelSize: maxPixelSize)
        NSLog("PhotoTower: building \(desiredCount) tiles, loaded \(images.count) photo(s)")

        var workingBounds = screenBounds
        if workingBounds.width < 1 || workingBounds.height < 1 {
            workingBounds = CGRect(x: 0, y: 0, width: 1200, height: 800)
        }

        let palette: [(NSColor, NSColor)] = [
            (NSColor(calibratedRed: 0.16, green: 0.50, blue: 0.85, alpha: 1),
             NSColor(calibratedRed: 0.05, green: 0.20, blue: 0.45, alpha: 1)),
            (NSColor(calibratedRed: 0.20, green: 0.70, blue: 0.55, alpha: 1),
             NSColor(calibratedRed: 0.05, green: 0.35, blue: 0.28, alpha: 1)),
            (NSColor(calibratedRed: 0.55, green: 0.35, blue: 0.85, alpha: 1),
             NSColor(calibratedRed: 0.25, green: 0.12, blue: 0.45, alpha: 1)),
            (NSColor(calibratedRed: 0.86, green: 0.30, blue: 0.36, alpha: 1),
             NSColor(calibratedRed: 0.45, green: 0.08, blue: 0.14, alpha: 1)),
        ]

        for i in 0..<desiredCount {
            let image = images.isEmpty ? nil : images[i % images.count]
            let colors = palette[i % palette.count]
            let tile = PhotoTile(bounds: workingBounds, size: tileSize, image: image, colors: colors)
            tilesHost.layer?.addSublayer(tile.layer)
            tiles.append(tile)
        }
    }

    // MARK: ScreensaverOverlayView hooks

    override func contentShouldReturnHome() {
        // No real "home" position for synthetic photo tiles — instead,
        // blow everything apart so waking reads as a snappy "burst" rather
        // than the shape just freezing and fading, and let every tile fly
        // all the way off-screen instead of bouncing back in and looking
        // like the burst got cut off.
        wakeElapsed = 0
        scatterAllTiles()
    }

    override func contentIsAllHome() -> Bool {
        if wakeElapsed >= wakeSafetyTimeout { return true }
        return tiles.allSatisfy { tile in
            tile.x < bounds.minX - tile.size.width || tile.x > bounds.maxX + tile.size.width ||
            tile.y < bounds.minY - tile.size.height || tile.y > bounds.maxY + tile.size.height
        }
    }

    override func contentStep(dt: CGFloat, bounds: CGRect, speedMultiplier: CGFloat) {
        if stage == .returning {
            wakeElapsed += dt
        } else {
            updateBuildPhase(dt: dt, speedMultiplier: speedMultiplier)
        }

        for tile in tiles {
            tile.step(dt: dt, bounds: bounds, speedMultiplier: speedMultiplier,
                       buildingYaw: buildingYaw, buildingCenter: buildingCenter)
            tile.syncLayer()
        }
    }

    private func updateBuildPhase(dt: CGFloat, speedMultiplier: CGFloat) {
        buildPhaseElapsed += dt

        if buildPhase == .assembled {
            // Slow turntable spin while the tower holds its shape.
            buildingYaw += dt * 0.12 * max(speedMultiplier, 0.3)
        }

        switch buildPhase {
        case .scattering:
            if buildPhaseElapsed >= scatterDuration { assemble() }
        case .assembled:
            if buildPhaseElapsed >= assembledDuration { disperse() }
        }
    }

    private func assemble() {
        buildPhase = .assembled
        buildPhaseElapsed = 0

        let tileSize = tiles.first?.size ?? CGSize(width: 90, height: 120)

        // Most cycles build one big structure; occasionally split the pool
        // across two smaller ones so multiple shapes share the screen at
        // once. Every tile is always handed a slot in exactly one of them.
        let structureCount = (tiles.count >= 30 && Double.random(in: 0...1) < 0.35) ? 2 : 1

        var shapes: [PhotoShapeGenerator.ShapeKind] = []
        var counts: [Int] = []
        var remaining = tiles.count
        for i in 0..<structureCount {
            // Never repeat the immediately-previous cycle's shape, and
            // never repeat a shape already picked for this same cycle, so
            // the variety is actually noticeable.
            var shape = PhotoShapeGenerator.ShapeKind.allCases.randomElement()!
            while shape == lastShape || shapes.contains(shape) {
                shape = PhotoShapeGenerator.ShapeKind.allCases.randomElement()!
            }
            shapes.append(shape)

            let isLast = i == structureCount - 1
            let thisCount = isLast ? remaining : remaining / (structureCount - i)
            counts.append(thisCount)
            remaining -= thisCount
        }
        lastShape = shapes.last

        // Each generator centers its shape on its own local origin. Lay
        // multiple structures out left-to-right, spaced by their actual
        // bounding widths, so they never overlap regardless of which
        // shapes were picked.
        struct Placed { let slots: [PhotoShapeGenerator.Slot]; let halfWidth: CGFloat; let centerX: CGFloat }
        var placed: [Placed] = []
        for (shape, count) in zip(shapes, counts) where count > 0 {
            let slots = PhotoShapeGenerator.makeSlots(kind: shape, count: count, tileSize: tileSize)
            guard !slots.isEmpty else { continue }
            let minX = slots.map(\.x).min()!
            let maxX = slots.map(\.x).max()!
            placed.append(Placed(slots: slots, halfWidth: (maxX - minX) / 2, centerX: (maxX + minX) / 2))
        }

        let gap = tileSize.width * 5
        let totalWidth = placed.reduce(CGFloat(0)) { $0 + $1.halfWidth * 2 } + gap * CGFloat(max(placed.count - 1, 0))
        var cursor = -totalWidth / 2

        var allSlots: [PhotoShapeGenerator.Slot] = []
        allSlots.reserveCapacity(tiles.count)
        for p in placed {
            let targetCenter = cursor + p.halfWidth
            let dx = targetCenter - p.centerX
            allSlots.append(contentsOf: p.slots.map {
                PhotoShapeGenerator.Slot(x: $0.x + dx, y: $0.y, z: $0.z, facingY: $0.facingY)
            })
            cursor += p.halfWidth * 2 + gap
        }

        for (tile, slot) in zip(tiles.shuffled(), allSlots) {
            tile.setTarget(PhotoTile.LocalTarget(x: slot.x, y: slot.y, z: slot.z, facingY: slot.facingY))
        }
    }

    private func disperse() {
        buildPhase = .scattering
        buildPhaseElapsed = 0
        kickTilesOutward(magnitude: 50...110)
    }

    /// Blows every tile outward from the building center at once, much
    /// harder than the gentle end-of-cycle `disperse()`, and lets them fly
    /// straight past the screen edge instead of bouncing back in — used to
    /// give waking the screensaver a fast, dramatic "burst" that actually
    /// finishes clearing the frame (in about a second, combined with the
    /// fixed exit speed in `PhotoTile.stepFreeFly`) instead of getting cut
    /// off partway.
    private func scatterAllTiles() {
        kickTilesOutward(magnitude: 1600...2200, exiting: true)
    }

    private func kickTilesOutward(magnitude: ClosedRange<CGFloat>, exiting: Bool = false) {
        for tile in tiles {
            let dx = tile.x - buildingCenter.0
            let dy = tile.y - buildingCenter.1
            let dz = tile.z - buildingCenter.2
            let length = max(sqrt(dx * dx + dy * dy + dz * dz), 1)
            let mag = CGFloat.random(in: magnitude)
            tile.setTarget(nil, kick: (dx / length * mag, dy / length * mag, dz / length * mag))
            if exiting { tile.beginExiting() }
        }
    }
}
