import Cocoa
import MetalKit

/// A click-through MTKView, so hit-testing falls through to the
/// container view for wake detection (same pattern as Hills).
private final class FenetresVolantesMTKView: MTKView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// Hosts Fenêtres Volantes and runs its timeline, which is the original
/// composition's "recul" (pull-back) clock: 0 → 1 over Start Delay once
/// the show launches (quadratic in-out), and back to 0 over Back Delay
/// when the user wakes it — at 0 the scene is exactly the real screen, so
/// the overlay can disappear without a visible jump.
final class FenetresVolantesOverlayView: ScreensaverOverlayView {

    private let mtkView = FenetresVolantesMTKView()
    private var renderer: FenetresVolantesRenderer?
    private let settings = FenetresVolantesSettings.shared

    private var sceneInput: FenetresVolantesScene.Input?
    private var startDelay: Double = 8
    private var backDelay: Double = 0.8
    private var launchTime: CFTimeInterval?
    private var returnStart: CFTimeInterval?
    private var reculAtReturn: Float = 0

    override init(frame: NSRect) {
        super.init(frame: frame)
        mtkView.frame = bounds
        mtkView.autoresizingMask = [.width, .height]
        mtkView.colorPixelFormat = .bgra8Unorm
        mtkView.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        mtkView.preferredFramesPerSecond = 60
        mtkView.isPaused = true // enabled once the renderer is ready — see configure()
        addSubview(mtkView)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func configure(desktop: CGImage?, windows: [(image: CGImage, frame: FenetresVolantesScene.Window)], screenSize: CGSize) {
        startDelay = settings.startDelay
        backDelay = settings.backDelay
        sceneInput = FenetresVolantesScene.Input(
            screenSize: SIMD2(Float(screenSize.width), Float(screenSize.height)),
            hasDesktop: desktop != nil,
            windows: windows.map(\.frame),
            velocity: Float(settings.velocity),
            displayGradient: settings.displayGradient,
            backgroundFlies: settings.backgroundFlies,
            realisticReflection: settings.realisticReflection)

        guard let device = MTLCreateSystemDefaultDevice(),
              let renderer = FenetresVolantesRenderer(device: device, colorPixelFormat: mtkView.colorPixelFormat) else {
            NSLog("Fenêtres Volantes: Metal is not available on this system")
            startShow()
            return
        }
        renderer.setImages(desktop: desktop, windows: windows.map(\.image))
        renderer.frameState = { [weak self] in self?.currentFrameState() ?? (Self.emptyInput, 0, 0) }

        mtkView.device = device
        mtkView.delegate = renderer
        mtkView.isPaused = false
        self.renderer = renderer

        startShow()
    }

    private static let emptyInput = FenetresVolantesScene.Input(
        screenSize: [1, 1], hasDesktop: false, windows: [], velocity: 5,
        displayGradient: false, backgroundFlies: false, realisticReflection: false)

    private func currentRecul(at now: CFTimeInterval) -> Float {
        guard let launchTime else { return 0 }
        if let returnStart {
            let f = Float((now - returnStart) / max(backDelay, 0.001))
            return reculAtReturn * (1 - FenetresVolantesScene.easeQuadInOut(f))
        }
        return FenetresVolantesScene.easeQuadInOut(Float((now - launchTime) / max(startDelay, 0.001)))
    }

    private func currentFrameState() -> (input: FenetresVolantesScene.Input, time: Float, recul: Float) {
        let now = CACurrentMediaTime()
        let time = launchTime.map { Float(now - $0) } ?? 0
        return (sceneInput ?? Self.emptyInput, time, currentRecul(at: now))
    }

    // MARK: ScreensaverOverlayView hooks

    override func contentDidLaunch() {
        launchTime = CACurrentMediaTime()
    }

    override func contentShouldReturnHome() {
        let now = CACurrentMediaTime()
        reculAtReturn = currentRecul(at: now)
        returnStart = now
    }

    override func contentIsAllHome() -> Bool {
        guard let returnStart else { return true }
        return CACurrentMediaTime() - returnStart >= backDelay
    }
}
