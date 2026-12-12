import Cocoa
import MetalKit

/// A click-through MTKView, so hit-testing falls through to the
/// container view for wake detection (same pattern as Hills).
private final class MazeMTKView: MTKView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// Hosts the Metal-rendered maze walk. Nothing to return "home" on wake.
final class MazeOverlayView: ScreensaverOverlayView {

    static let sampleCount = 4

    private let mtkView = MazeMTKView()
    private var renderer: MazeRenderer?

    override init(frame: NSRect) {
        super.init(frame: frame)
        mtkView.frame = bounds
        mtkView.autoresizingMask = [.width, .height]
        mtkView.colorPixelFormat = .bgra8Unorm
        mtkView.depthStencilPixelFormat = .depth32Float
        mtkView.sampleCount = Self.sampleCount
        mtkView.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        mtkView.preferredFramesPerSecond = 60
        mtkView.isPaused = true // enabled once the renderer is ready — see configure()
        addSubview(mtkView)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func configure() {
        let aspect = Float(bounds.width / max(bounds.height, 1))
        guard let device = MTLCreateSystemDefaultDevice(),
              let renderer = MazeRenderer(device: device, colorPixelFormat: mtkView.colorPixelFormat,
                                          sampleCount: Self.sampleCount, aspect: aspect,
                                          config: MazeRenderer.Config(MazeSettings.shared)) else {
            NSLog("Maze: Metal is not available on this system")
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
