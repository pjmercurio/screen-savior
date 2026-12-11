import Cocoa
import MetalKit

/// A click-through MTKView, so hit-testing falls through to the
/// container view for wake detection (same pattern as Hills).
private final class ChristmasLightsMTKView: MTKView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// Hosts the Metal-rendered lights over the dimmed screenshot. On wake the
/// lights go out and the screen brightens back before the overlay closes.
final class ChristmasLightsOverlayView: ScreensaverOverlayView {

    private let mtkView = ChristmasLightsMTKView()
    private var renderer: ChristmasLightsRenderer?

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

    /// `notch` is the screen's camera notch, if it has one, as a fraction of
    /// the screen (origin top-left).
    func configure(screenshot: CGImage, notch: CGRect?) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = ChristmasLightsRenderer(device: device) else {
            NSLog("Christmas Lights: Metal is not available on this system")
            startShow()
            return
        }
        renderer.setScreenshot(screenshot)
        renderer.notch = notch

        mtkView.device = device
        mtkView.delegate = renderer
        mtkView.isPaused = false
        self.renderer = renderer

        startShow()
    }

    // MARK: ScreensaverOverlayView hooks

    override func contentShouldReturnHome() {
        renderer?.beginReturn()
    }

    override func contentIsAllHome() -> Bool {
        renderer?.isFullyOff ?? true
    }
}
