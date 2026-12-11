import Cocoa
import MetalKit

private final class LatticeMTKView: MTKView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// Hosts the Metal-rendered Lattice scene. Like Hills, this is a fully
/// procedural flythrough — no captured content, no "home" position.
final class LatticeOverlayView: ScreensaverOverlayView {

    private let mtkView = LatticeMTKView()
    private var renderer: LatticeRenderer?

    override init(frame: NSRect) {
        super.init(frame: frame)
        mtkView.frame = bounds
        mtkView.autoresizingMask = [.width, .height]
        mtkView.colorPixelFormat = .bgra8Unorm
        mtkView.depthStencilPixelFormat = .depth32Float
        mtkView.preferredFramesPerSecond = 60
        mtkView.isPaused = true
        addSubview(mtkView)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func configure() {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = LatticeRenderer(device: device) else {
            NSLog("Lattice: Metal is not available on this system")
            startShow()
            return
        }

        mtkView.device = device
        mtkView.delegate = renderer
        mtkView.isPaused = false
        self.renderer = renderer

        startShow()
    }

    override func contentShouldReturnHome() { }

    override func contentIsAllHome() -> Bool { true }
}
