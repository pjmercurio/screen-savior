import Cocoa
import MetalKit

/// A click-through MTKView, so hit-testing falls through to the
/// container view for wake detection (same pattern as Hills).
private final class LotsaSnowMTKView: MTKView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// Hosts the Metal-rendered Lotsa Snow. Nothing to return "home" on wake.
final class LotsaSnowOverlayView: ScreensaverOverlayView {

    private let mtkView = LotsaSnowMTKView()
    private var renderer: LotsaSnowRenderer?
    private let settings = LotsaSnowSettings.shared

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

    /// `desktop` is the screenshot to snow onto, or nil for the coloured sky.
    func configure(desktop: CGImage?) {
        if let divisor = settings.clockSize.divisor {
            let clock = LotsaClockView(pointSize: bounds.width / divisor)
            clock.setFrameOrigin(NSPoint(x: bounds.maxX - clock.frame.width, y: bounds.maxY - clock.frame.height))
            clock.autoresizingMask = [.minXMargin, .minYMargin]
            addSubview(clock)
        }

        let aspect = Float(bounds.width / max(bounds.height, 1))
        guard let device = MTLCreateSystemDefaultDevice(),
              let renderer = LotsaSnowRenderer(device: device, colorPixelFormat: mtkView.colorPixelFormat,
                                               aspect: aspect, settings: settings, desktop: desktop) else {
            NSLog("Lotsa Snow: Metal is not available on this system")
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
