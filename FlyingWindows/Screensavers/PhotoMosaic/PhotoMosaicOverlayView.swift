import Cocoa
import MetalKit

/// A click-through MTKView, so hit-testing falls through to the
/// container view for wake detection (same pattern as Hills).
private final class PhotoMosaicMTKView: MTKView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// Hosts the Metal-rendered Photo Mosaic. Nothing to return "home" on wake.
final class PhotoMosaicOverlayView: ScreensaverOverlayView {

    private let mtkView = PhotoMosaicMTKView()
    private var renderer: PhotoMosaicRenderer?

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

    func configure(device: MTLDevice, queue: MTLCommandQueue, tileSet: PhotoMosaicTileSet, atlases: [MTLTexture],
                   backingScale: CGFloat) {
        let pixelSize = CGSize(width: bounds.width * backingScale, height: bounds.height * backingScale)
        let show = PhotoMosaicShow(device: device, queue: queue, tileSet: tileSet, atlases: atlases,
                                   settings: PhotoMosaicSettings.shared, pixelSize: pixelSize)
        guard let renderer = PhotoMosaicRenderer(device: device, queue: queue,
                                                 colorPixelFormat: mtkView.colorPixelFormat, show: show) else {
            NSLog("Photo Mosaic: could not set up Metal rendering")
            startShow()
            return
        }
        mtkView.device = device
        mtkView.delegate = renderer
        mtkView.isPaused = false
        self.renderer = renderer
        show.start()
        startShow()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            mtkView.isPaused = true
            renderer?.show.stop()
        }
    }

    // MARK: ScreensaverOverlayView hooks

    override func contentIsAllHome() -> Bool {
        true
    }
}
