import Cocoa
import MetalKit

/// A click-through MTKView, so hit-testing falls through to the
/// container view for wake detection (same pattern as Hills).
private final class FlyingObjectsMTKView: MTKView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// Hosts the Metal-rendered Flying Objects. Nothing to return "home" on wake.
final class FlyingObjectsOverlayView: ScreensaverOverlayView {

    private let mtkView = FlyingObjectsMTKView()
    private var renderer: FlyingObjectsRenderer?

    override init(frame: NSRect) {
        super.init(frame: frame)
        mtkView.frame = bounds
        mtkView.autoresizingMask = [.width, .height]
        mtkView.colorPixelFormat = .bgra8Unorm
        mtkView.preferredFramesPerSecond = 60
        mtkView.isPaused = true // enabled once the renderer is ready — see configure()
        addSubview(mtkView)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func configure(sprites: [FlyingObjectsSprite], config: FlyingObjectsRenderer.Config) {
        mtkView.clearColor = config.background
        let aspect = Float(bounds.width / max(bounds.height, 1))
        guard let device = MTLCreateSystemDefaultDevice(),
              let renderer = FlyingObjectsRenderer(device: device, colorPixelFormat: mtkView.colorPixelFormat,
                                                   aspect: aspect, sprites: sprites, config: config) else {
            NSLog("Flying Objects: Metal is not available on this system")
            startShow()
            return
        }
        mtkView.device = device
        mtkView.delegate = renderer
        mtkView.isPaused = false
        self.renderer = renderer
        startShow()
    }

    override func contentIsAllHome() -> Bool { true }
}
