import Cocoa
import MetalKit

/// A click-through MTKView, so hit-testing falls through to the
/// container view for wake detection (same pattern as Hills).
private final class PipesMTKView: MTKView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// Hosts the Metal-rendered pipes. Fully procedural — nothing captured,
/// no "home" position to return to on wake.
final class PipesOverlayView: ScreensaverOverlayView {

    private let mtkView = PipesMTKView()
    private var renderer: PipesRenderer?

    override init(frame: NSRect) {
        super.init(frame: frame)
        mtkView.frame = bounds
        mtkView.autoresizingMask = [.width, .height]
        mtkView.colorPixelFormat = .bgra8Unorm
        mtkView.depthStencilPixelFormat = .depth32Float
        mtkView.sampleCount = PipesRenderer.sampleCount
        mtkView.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        mtkView.preferredFramesPerSecond = 60
        mtkView.isPaused = true // enabled once the renderer is ready — see configure()
        addSubview(mtkView)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func configure() {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = PipesRenderer(device: device) else {
            NSLog("Pipes: Metal is not available on this system")
            startShow()
            return
        }

        mtkView.device = device
        mtkView.delegate = renderer
        mtkView.isPaused = false
        self.renderer = renderer

        startShow()
    }

    // MARK: ScreensaverOverlayView hooks

    override func contentIsAllHome() -> Bool {
        true
    }
}
