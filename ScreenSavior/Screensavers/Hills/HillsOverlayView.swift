import Cocoa
import MetalKit

/// A click-through MTKView, so hit-testing falls through to the
/// container view for wake detection — same pattern as PassthroughView,
/// duplicated here since MTKView can't subclass that (it's declared
/// `final`) and itself needs to subclass MTKView instead of NSView.
private final class HillsMTKView: MTKView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// Hosts the Metal-rendered Hills scene. Unlike Bouncing Windows or Photo
/// Tower, there's no screenshot or captured content at all — this is a
/// fully procedural 3D flythrough, so there's nothing to fade in from
/// and no "home" position to return to.
final class HillsOverlayView: ScreensaverOverlayView {

    private let mtkView = HillsMTKView()
    private var renderer: HillsRenderer?

    override init(frame: NSRect) {
        super.init(frame: frame)
        mtkView.frame = bounds
        mtkView.autoresizingMask = [.width, .height]
        mtkView.colorPixelFormat = .bgra8Unorm
        mtkView.depthStencilPixelFormat = .depth32Float
        mtkView.preferredFramesPerSecond = 60
        mtkView.isPaused = true // enabled once the renderer is ready — see configure()
        addSubview(mtkView)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// Builds the Metal device/renderer and starts the show. Synchronous —
    /// Metal setup doesn't need the async work other screensavers do
    /// (no window capture, no photo loading).
    func configure() {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = HillsRenderer(device: device) else {
            NSLog("Hills: Metal is not available on this system")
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

    override func contentShouldReturnHome() {
        // Nothing to animate home — this is a procedural flythrough, not
        // real captured content with a position to return to. The
        // overlay's own fade-out (see contentIsAllHome) handles the exit.
    }

    override func contentIsAllHome() -> Bool {
        true
    }
}
