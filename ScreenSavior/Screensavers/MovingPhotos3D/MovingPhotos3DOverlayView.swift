import Cocoa

/// A layer-hosting view for the scene (its layer is ours to arrange, like a
/// ScreenSaverView's was); click-through for wake detection.
private final class MovingPhotos3DHostView: NSView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        layer = CALayer()
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// Hosts 3D Photos. Nothing to return "home" on wake.
final class MovingPhotos3DOverlayView: ScreensaverOverlayView {

    private let hostView: MovingPhotos3DHostView
    private var controller: MovingPhotos3DController?

    override init(frame: NSRect) {
        hostView = MovingPhotos3DHostView(frame: NSRect(origin: .zero, size: frame.size))
        super.init(frame: frame)
        hostView.autoresizingMask = [.width, .height]
        addSubview(hostView)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func configure(images: MovingPhotos3DImageSource, background: CGImage?) {
        guard let host = hostView.layer else { return }
        if let background {
            let backgroundLayer = CALayer()
            backgroundLayer.frame = host.bounds
            backgroundLayer.contents = background
            backgroundLayer.contentsGravity = .resizeAspectFill
            backgroundLayer.zPosition = -100_000
            host.addSublayer(backgroundLayer)
        }
        let controller = MovingPhotos3DController(host: host, images: images, settings: MovingPhotos3DSettings.shared)
        self.controller = controller
        controller.start()
        startShow()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { controller?.stop() }
    }

    override func contentIsAllHome() -> Bool {
        true
    }
}
