import Cocoa
import MetalKit

/// A click-through MTKView, so hit-testing falls through to the
/// container view for wake detection (same pattern as Hills).
private final class LotsaGlassMTKView: MTKView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// Hosts the Metal-rendered Lotsa Glass. Fully procedural — nothing
/// captured, no "home" position to return to on wake.
final class LotsaGlassOverlayView: ScreensaverOverlayView {

    private let mtkView = LotsaGlassMTKView()
    private var renderer: LotsaGlassRenderer?
    private let settings = LotsaGlassSettings.shared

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
        if let divisor = settings.clockSize.divisor {
            let clock = LotsaClockView(pointSize: bounds.width / divisor)
            clock.setFrameOrigin(NSPoint(x: bounds.maxX - clock.frame.width, y: bounds.maxY - clock.frame.height))
            clock.autoresizingMask = [.minXMargin, .minYMargin]
            addSubview(clock)
        }

        guard let device = MTLCreateSystemDefaultDevice(),
              let renderer = LotsaGlassRenderer(device: device, colorPixelFormat: mtkView.colorPixelFormat,
                                                depthPixelFormat: mtkView.depthStencilPixelFormat,
                                                quality: settings.quality, rate: settings.rate) else {
            NSLog("Lotsa Glass: Metal is not available on this system")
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
