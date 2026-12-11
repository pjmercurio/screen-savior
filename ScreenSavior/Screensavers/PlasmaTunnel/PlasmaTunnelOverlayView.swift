import Cocoa
import MetalKit

/// A click-through MTKView, so hit-testing falls through to the
/// container view for wake detection (same pattern as Hills).
private final class PlasmaTunnelMTKView: MTKView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// Hosts the Metal-rendered Plasma Tunnel. Fully procedural — nothing
/// captured, no "home" position to return to on wake.
final class PlasmaTunnelOverlayView: ScreensaverOverlayView {

    private let mtkView = PlasmaTunnelMTKView()
    private var renderer: PlasmaTunnelRenderer?

    override init(frame: NSRect) {
        super.init(frame: frame)
        mtkView.frame = bounds
        mtkView.autoresizingMask = [.width, .height]
        mtkView.colorPixelFormat = .bgra8Unorm
        mtkView.depthStencilPixelFormat = .depth32Float
        mtkView.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        mtkView.preferredFramesPerSecond = 60
        mtkView.isPaused = true // enabled once the renderer is ready — see configure()
        addSubview(mtkView)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func configure() {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = PlasmaTunnelRenderer(device: device) else {
            NSLog("Plasma Tunnel: Metal is not available on this system")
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
