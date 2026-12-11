import Cocoa
import MetalKit

/// A small live copy of the screensaver for the Options window. It runs
/// the same renderer as the real thing and follows the window's controls
/// as they change, before anything is saved.
final class FlyingObjectsPreviewView: NSView {

    private let mtkView = MTKView()
    private var renderer: FlyingObjectsRenderer?
    private var choice: FlyingObjectsSettings.Choice?
    private var emojis = ""
    private var config: FlyingObjectsRenderer.Config?
    /// Bumped on every object change, so a slow picture load that finishes
    /// after a newer one doesn't replace it.
    private var generation = 0

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.masksToBounds = true
        layer?.backgroundColor = NSColor.black.cgColor

        mtkView.frame = bounds
        mtkView.autoresizingMask = [.width, .height]
        mtkView.colorPixelFormat = .bgra8Unorm
        mtkView.preferredFramesPerSecond = 60
        mtkView.device = MTLCreateSystemDefaultDevice()
        mtkView.isPaused = true
        addSubview(mtkView)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// Shows `choice` flying with `config`. Changing only the config is
    /// instant; changing the object reloads the pictures in the background.
    func show(_ choice: FlyingObjectsSettings.Choice, emojis: String, config: FlyingObjectsRenderer.Config) {
        self.config = config
        mtkView.clearColor = config.background
        renderer?.config = config
        guard choice != self.choice || (choice == .emojis && emojis != self.emojis) else { return }
        self.choice = choice
        self.emojis = emojis

        generation += 1
        let current = generation
        Task { @MainActor [weak self] in
            let images = await Task.detached(priority: .userInitiated) {
                FlyingObjectsImages.sprites(for: choice, emojis: emojis)
            }.value
            self?.install(images, generation: current)
        }
    }

    /// Reloads the pictures even if the object is unchanged (after images
    /// are added to the folder, say).
    func reloadImages() {
        guard let choice, let config else { return }
        self.choice = nil
        show(choice, emojis: emojis, config: config)
    }

    private func install(_ images: [FlyingObjectsSprite], generation: Int) {
        guard generation == self.generation, let config, let device = mtkView.device else { return }
        let aspect = Float(bounds.width / max(bounds.height, 1))
        renderer = FlyingObjectsRenderer(device: device, colorPixelFormat: mtkView.colorPixelFormat,
                                         aspect: aspect, sprites: images, config: config)
        mtkView.delegate = renderer
        mtkView.isPaused = window == nil || renderer == nil
    }

    /// Stops drawing (when the window closes).
    func stop() {
        mtkView.isPaused = true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        mtkView.isPaused = window == nil || renderer == nil
    }
}
