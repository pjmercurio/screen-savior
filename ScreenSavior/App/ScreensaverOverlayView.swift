import Cocoa
import QuartzCore

/// Base class shared by every screensaver's overlay content view. Handles
/// everything that's the same regardless of which screensaver is active:
/// the desktop background image, the launching/active/returning/done
/// lifecycle, the 60fps timer loop, and mouse/keyboard wake detection.
///
/// Subclasses override the four `content...` hooks below to drive their
/// own specific animation; they should not need to touch the lifecycle,
/// timer, or event-handling machinery at all.
class ScreensaverOverlayView: NSView {

    enum Stage {
        case launching
        case active
        case returning
        case done
    }

    private let backgroundHost = PassthroughView()

    private(set) var stage: Stage = .launching
    private var timer: Timer?
    private var lastTime: CFTimeInterval?

    var speedMultiplier: CGFloat = 1.0

    /// Fired the first time the user moves the mouse or presses a key
    /// while the screensaver is active.
    var onWake: (() -> Void)?
    /// Fired once the content reports it has finished wrapping up (either
    /// truly "returned home", or immediately, for screensavers with no
    /// home-position concept — see `contentIsAllHome`).
    var onFinishedReturning: (() -> Void)?

    override var acceptsFirstResponder: Bool { true }
    /// A click on another display's overlay (not the key window) should
    /// still wake the screensaver straight away.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var isFlipped: Bool { false }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor

        backgroundHost.wantsLayer = true
        backgroundHost.layer = CALayer()
        backgroundHost.layer?.contentsGravity = .resizeAspectFill
        backgroundHost.layer?.backgroundColor = NSColor.black.cgColor
        backgroundHost.frame = bounds
        backgroundHost.autoresizingMask = [.width, .height]
        addSubview(backgroundHost)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// Sets the desktop background image shown beneath the screensaver's
    /// own content.
    func setBackgroundImage(_ image: CGImage?) {
        backgroundHost.layer?.contents = image
    }

    /// Sets a static gradient as the background, replacing any
    /// previously-set image or gradient.
    func setBackgroundGradient(colors: [CGColor], startPoint: CGPoint = CGPoint(x: 0, y: 1), endPoint: CGPoint = CGPoint(x: 1, y: 0)) {
        let gradient = CAGradientLayer()
        gradient.colors = colors
        gradient.startPoint = startPoint
        gradient.endPoint = endPoint
        gradient.frame = backgroundHost.bounds
        backgroundHost.layer = gradient
    }

    /// Sets a flat color as the background, replacing any previously-set
    /// image or gradient.
    func setBackgroundColor(_ color: CGColor) {
        let solid = CALayer()
        solid.backgroundColor = color
        solid.frame = backgroundHost.bounds
        backgroundHost.layer = solid
    }

    /// Clears this view's own opaque background, revealing whatever's
    /// behind the window (paired with `AppDelegate` making the window
    /// itself transparent and click-through). Used the instant the
    /// screensaver wakes, so the system feels responsive again right away
    /// even while a screensaver's own wrap-up animation — tiles flying
    /// off-screen, cards finishing their return, whatever — keeps
    /// rendering on top for another moment before the window fully closes.
    func revealThroughBackground() {
        layer?.backgroundColor = NSColor.clear.cgColor
        backgroundHost.isHidden = true
    }

    /// Call once a subclass has finished setting up its own content.
    /// Starts the brief "launching" hold, then the animation loop.
    func startShow(launchDelay: TimeInterval = 0.5) {
        stage = .launching
        lastTime = nil
        startTicking()

        DispatchQueue.main.asyncAfter(deadline: .now() + launchDelay) { [weak self] in
            self?.launch()
        }
    }

    private func launch() {
        guard stage == .launching else { return }
        stage = .active
        contentDidLaunch()
    }

    func triggerReturn() {
        guard stage == .active else { return }
        stage = .returning
        contentShouldReturnHome()
    }

    private func startTicking() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            self?.tick()
        }
    }

    private func tick() {
        let now = CACurrentMediaTime()
        let dt: CGFloat
        if let last = lastTime {
            dt = CGFloat(min(now - last, 0.1))
        } else {
            dt = 1.0 / 60.0
        }
        lastTime = now

        contentStep(dt: dt, bounds: bounds, speedMultiplier: speedMultiplier)

        if stage == .returning, contentIsAllHome() {
            stage = .done
            timer?.invalidate()
            timer = nil
            onFinishedReturning?()
        }
    }

    // MARK: Subclass hooks

    /// Called once, when the launching hold ends and content should start
    /// actively animating.
    func contentDidLaunch() { }
    /// Called once, when the user wakes the screensaver and content
    /// should start heading home (or however it wants to wrap up).
    func contentShouldReturnHome() { }
    /// Called every frame. Subclasses update and sync their own layers here.
    func contentStep(dt: CGFloat, bounds: CGRect, speedMultiplier: CGFloat) { }
    /// Polled every frame while `.returning` — return `true` once content
    /// has finished wrapping up, so the overlay can fade out. Screensavers
    /// with no real "home" position (e.g. synthetic photo tiles) can just
    /// return `true` unconditionally to end immediately on wake.
    func contentIsAllHome() -> Bool { true }

    // MARK: Wake detection

    override func mouseMoved(with event: NSEvent) { wake() }
    override func mouseDown(with event: NSEvent) { wake() }
    override func rightMouseDown(with event: NSEvent) { wake() }
    override func keyDown(with event: NSEvent) { wake() }
    override func scrollWheel(with event: NSEvent) { wake() }

    private func wake() {
        guard stage == .active else { return }
        onWake?()
    }
}
