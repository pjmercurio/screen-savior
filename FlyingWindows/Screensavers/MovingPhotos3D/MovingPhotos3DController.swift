import Cocoa
import QuartzCore

/// Runs 3D Photos, in Core Animation as the original did (its
/// `LayerController` / `ThreeDimensionalScreenSaverLayerController`):
///
/// - A square scene layer, the screen's larger dimension a side, whose
///   `sublayerTransform` is the camera: tilted 270° about x (so y runs
///   away from the viewer and z up), pushed back, with perspective. Three
///   endless scene animations sway it side to side and up and down and turn
///   it round once a minute; each shape sets how far back it sits ("zoom").
/// - One plain layer per photo. A photo moves by setting its new position
///   and rotations inside a transaction lasting the move time, so Core
///   Animation flies it there from wherever it was.
/// - Shapes follow one another at random by weight. Each one's photos set
///   off a few at a time ("in the air" at once, from the "Move Few at Once"
///   setting), or occasionally all together; the finished shape holds for
///   twice the move time, then the next begins.
final class MovingPhotos3DController {

    private let host: CALayer
    private let scene = CALayer()
    private let images: MovingPhotos3DImageSource
    private let shapes: [MovingPhotos3DShape]
    private let texts: [String]

    private let moveTime: Double
    private let waitTime: Double
    private let maxInAir: Int
    private let gridSize: Int
    private let pixelSize: Int

    private var photos: [CALayer] = []
    private var sceneSide: Float = 0
    private var timer: Timer?
    private var isRunning = false

    // The current shape.
    private var previousShape: MovingPhotos3DShape?
    private var previousLayout: MovingPhotos3DLayout?
    private var layout: MovingPhotos3DLayout?
    private var targets: [(photo: CALayer, placement: MovingPhotos3DPlacement?)] = []
    private var nextTarget = 0
    private var interval: Double = 0
    private var rotating = false
    private var cyclesToKeepRotationPolicy = 0

    init(host: CALayer, images: MovingPhotos3DImageSource, settings: MovingPhotos3DSettings) {
        self.host = host
        self.images = images
        let excluded = settings.excludedShapes
        let enabled = MovingPhotos3DShape.allCases.filter { !excluded.contains($0.id) }
        shapes = enabled.contains(where: { $0 != .offscreen && $0 != .replace }) ? enabled : [.sphere]
        texts = settings.text.components(separatedBy: ",")
        moveTime = settings.moveTime
        waitTime = settings.moveTime * 2
        maxInAir = settings.maxInAir
        gridSize = settings.gridSize
        pixelSize = settings.maxImagePixelSize
    }

    // MARK: Running

    func start() {
        guard !isRunning else { return }
        isRunning = true
        configureScene()
        startSceneAnimations()
        schedule(after: 0.1) { [weak self] in self?.beginNextShape() }
    }

    func stop() {
        isRunning = false
        timer?.invalidate()
        timer = nil
    }

    private func schedule(after delay: Double, _ action: @escaping () -> Void) {
        timer?.invalidate()
        let timer = Timer(timeInterval: max(delay, 0.001), repeats: false) { [weak self] _ in
            guard self?.isRunning == true else { return }
            action()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    // MARK: Scene

    private var hostSize: CGSize { host.bounds.size }

    /// How far back the camera sits for a typical shape.
    private var standardZDistance: Float {
        let height = Float(hostSize.height)
        return height > 900 ? (height - 900) * 0.75 + 900 : 900
    }

    private var photoSize: Float { sceneSide / Float(gridSize) }

    private func configureScene() {
        sceneSide = Float(max(hostSize.width, hostSize.height))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        scene.bounds = CGRect(x: 0, y: 0, width: CGFloat(sceneSide), height: CGFloat(sceneSide))
        scene.position = CGPoint(x: hostSize.width / 2, y: hostSize.height / 2)
        // The resting camera: Rx(270°) · T(0, 0, −distance) · perspective.
        var perspective = CATransform3DIdentity
        perspective.m34 = -1.0 / 1000
        let camera = CATransform3DConcat(CATransform3DConcat(CATransform3DMakeRotation(3 * .pi / 2, 1, 0, 0),
                                                             CATransform3DMakeTranslation(0, 0, CGFloat(-standardZDistance))),
                                         perspective)
        scene.sublayerTransform = camera
        host.addSublayer(scene)
        CATransaction.commit()
    }

    private func startSceneAnimations() {
        let unit = moveTime + waitTime
        let ease = CAMediaTimingFunction(name: .easeInEaseOut)
        func animation(_ keyPath: String, from: CGFloat, to: CGFloat, duration: Double, autoreverses: Bool) -> CABasicAnimation {
            let animation = CABasicAnimation(keyPath: keyPath)
            animation.fromValue = from
            animation.toValue = to
            animation.duration = duration
            animation.repeatCount = .infinity
            animation.autoreverses = autoreverses
            animation.timingFunction = ease
            return animation
        }
        scene.add(animation("sublayerTransform.translation.x", from: -0.4 * hostSize.width, to: 0.4 * hostSize.width,
                            duration: unit * 3, autoreverses: true), forKey: "sublayerTransform.translation.x")
        scene.add(animation("sublayerTransform.translation.y", from: 0.1 * hostSize.height, to: -0.35 * hostSize.height,
                            duration: unit * 2.5, autoreverses: true), forKey: "sublayerTransform.translation.y")
        scene.add(animation("sublayerTransform.rotation.y", from: -0.3 * .pi, to: 1.7 * .pi,
                            duration: unit * 10, autoreverses: false), forKey: "sublayerTransform.rotation.y")
    }

    /// Eases the camera to the shape's distance over its build time, then
    /// holds it there (the original's "zoom").
    private func zoom(to additionalZ: Float, over seconds: Double) {
        let current = (scene.presentation()?.value(forKeyPath: "sublayerTransform.translation.z") as? NSNumber)?.floatValue
            ?? -standardZDistance
        let target = -(standardZDistance + additionalZ)
        let animation = CAKeyframeAnimation(keyPath: "sublayerTransform.translation.z")
        animation.duration = 1000
        animation.values = [current, target, target]
        animation.keyTimes = [0, NSNumber(value: max(moveTime * 2, seconds) / 1000), 1]
        animation.timingFunctions = [CAMediaTimingFunction(name: .easeInEaseOut), CAMediaTimingFunction(name: .linear)]
        animation.calculationMode = .linear
        scene.removeAnimation(forKey: "zoom")
        scene.add(animation, forKey: "zoom")
    }

    // MARK: Photos

    private func repositoryPlacement() -> MovingPhotos3DPlacement {
        MovingPhotos3DShape.repository(sceneSide: sceneSide)
    }

    private func makePhoto() -> CALayer {
        let photo = CALayer()
        photo.contentsGravity = .resize
        photo.isDoubleSided = true
        photo.allowsEdgeAntialiasing = true
        photo.backgroundColor = NSColor(white: 0.15, alpha: 1).cgColor
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        repositoryPlacement().apply(to: photo, size: CGFloat(photoSize))
        scene.addSublayer(photo)
        CATransaction.commit()
        loadImage(into: photo)
        return photo
    }

    private func loadImage(into photo: CALayer, animated: Bool = false) {
        images.nextImage(pixelSize: pixelSize) { image in
            guard let image else { return }
            CATransaction.begin()
            if animated {
                CATransaction.setAnimationDuration(self.moveTime / 3)
            } else {
                CATransaction.setDisableActions(true)
            }
            photo.contents = image
            photo.backgroundColor = nil
            CATransaction.commit()
        }
    }

    // MARK: Shapes

    private func chooseShape() -> MovingPhotos3DShape {
        let candidates = shapes.filter { $0.canFollow(previousShape) }
        let pool = candidates.isEmpty ? shapes : candidates
        var roll = Int.random(in: 0..<max(pool.reduce(0) { $0 + $1.weight }, 1))
        for shape in pool {
            roll -= shape.weight
            if roll < 0 { return shape }
        }
        return pool[0]
    }

    private func beginNextShape() {
        let shape = chooseShape()
        let context = MovingPhotos3DContext(sceneSide: sceneSide, gridSize: gridSize, texts: texts,
                                            hasPrevious: previousShape != nil, previousShape: previousShape)
        var layout = shape.layout(context)
        place(&layout)
        self.layout = layout

        // Who goes where: photo i to placement i; spare photos wait offscreen.
        switch layout.kind {
        case .shape:
            while photos.count < layout.placements.count { photos.append(makePhoto()) }
            targets = photos.enumerated().map { index, photo in
                (photo, index < layout.placements.count ? layout.placements[index] : repositoryPlacement())
            }
        case .offscreen:
            targets = photos.reversed().map { ($0, repositoryPlacement()) }
        case .replace:
            targets = photos.shuffled().map { ($0, nil) }
        }
        nextTarget = 0
        chooseInAir()

        if layout.isVisible {
            zoom(to: layout.additionalZDistance, over: Double(targets.count) * interval + moveTime)
        }
        // Hold the previous shape before this one starts to move.
        let hold = previousLayout.map { $0.isVisible ? waitTime * Double($0.holdMultiplier) : 0 } ?? 0
        previousShape = shape
        schedule(after: hold) { [weak self] in self?.moveNext() }
    }

    /// Rotates (sometimes) and centres the shape in the scene, as the
    /// original's `onNextArrangement` did.
    private func place(_ layout: inout MovingPhotos3DLayout) {
        guard layout.kind == .shape else { return }
        if cyclesToKeepRotationPolicy == 0 {
            rotating.toggle()
            cyclesToKeepRotationPolicy = Int.random(in: 2...5)
        }
        cyclesToKeepRotationPolicy -= 1
        var offset = MovingPhotos3DPlacement(x: sceneSide / 2, y: sceneSide / 2, z: 0)
        if (rotating && layout.mayBeRotated) || layout.alwaysRotate {
            offset.rX = Float.random(in: -.pi / 2 ... .pi / 2)
            offset.rY = Float.random(in: -.pi / 2 ... .pi / 2)
        }
        layout.placements = layout.placements.map { $0.rotatedAndDisplaced(by: offset) }
    }

    /// How many photos fly at once (the original's `handleSetBallsInAir`):
    /// at most the setting, and 30 once a shape is showing; often all
    /// together when that many are allowed, otherwise a low-biased number.
    private func chooseInAir() {
        let count = max(targets.count, 1)
        if layout?.kind == .replace {
            interval = moveTime / 3 / 30
            return
        }
        var limit = maxInAir
        if previousLayout != nil { limit = min(limit, 30) }
        if limit >= count && Int.random(in: 0...99) <= 24 {
            interval = 0 // all at once
            return
        }
        if limit >= 42 && Int.random(in: 0...99) < 25 { limit = 41 }
        let high = min(limit, count)
        let low = min(max(count / 5, 4), high)
        let u = Double.random(in: 0..<1)
        let inAir = low + Int(Double(high - low + 1) * u * u)
        interval = moveTime / Double(max(inAir, 1))
    }

    private func moveNext() {
        guard let layout else { return }
        CATransaction.begin()
        CATransaction.setAnimationDuration(moveTime)
        repeat {
            guard nextTarget < targets.count else { break }
            let (photo, placement) = targets[nextTarget]
            nextTarget += 1
            switch layout.kind {
            case .replace:
                CATransaction.commit()
                loadImage(into: photo, animated: true)
                CATransaction.begin()
            case .shape, .offscreen:
                let size = CGFloat(layout.kind == .shape ? layout.photoSize : photoSize)
                placement?.apply(to: photo, size: size)
            }
        } while interval == 0
        CATransaction.commit()

        if nextTarget < targets.count {
            schedule(after: interval) { [weak self] in self?.moveNext() }
        } else {
            finishShape()
        }
    }

    private func finishShape() {
        guard let layout else { return }
        let landing = layout.kind == .replace ? moveTime / 3 : moveTime
        if layout.kind == .offscreen {
            // Back with new pictures next time.
            for photo in photos { loadImage(into: photo) }
        }
        previousLayout = layout
        schedule(after: landing) { [weak self] in self?.beginNextShape() }
    }
}
