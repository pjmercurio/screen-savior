import Cocoa
import QuartzCore
import CoreImage

/// Hosts a single full-screen screenshot with a `CIBumpDistortion` lens
/// effect bouncing across it, DVD-logo style — as if a ball were rolling
/// underneath the screenshot.
final class BulgeOverlayView: ScreensaverOverlayView {

    private let screenshotHost = PassthroughView()
    private let settings = BulgeSettings.shared

    private var x: CGFloat = 0
    private var y: CGFloat = 0
    private var vx: CGFloat = 0
    private var vy: CGFloat = 0

    /// The scale actually applied to the filter this frame. Tracks
    /// `settings.bulgeAmount` while active, then eases to 0 on wake so the
    /// bulge visibly flattens out before the overlay fades away.
    private var currentAmount: CGFloat = 0
    private var isReturning = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        screenshotHost.wantsLayer = true
        screenshotHost.layer = CALayer()
        screenshotHost.layer?.contentsGravity = .resizeAspectFill
        screenshotHost.frame = bounds
        screenshotHost.autoresizingMask = [.width, .height]
        addSubview(screenshotHost)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// Installs the screenshot and starts the ball rolling from the
    /// center of the screen in a random direction.
    func configure(screenshot: CGImage?, screenFrame: CGRect) {
        screenshotHost.layer?.contents = screenshot

        x = screenFrame.width / 2
        y = screenFrame.height / 2
        isReturning = false
        currentAmount = settings.bulgeAmount

        let speed: CGFloat = 110
        vx = (Bool.random() ? 1 : -1) * CGFloat.random(in: speed * 0.6...speed)
        vy = (Bool.random() ? 1 : -1) * CGFloat.random(in: speed * 0.6...speed)

        updateFilter()
        startShow()
    }

    // MARK: ScreensaverOverlayView hooks

    override func contentShouldReturnHome() {
        // No real "home" position for a moving lens distortion — instead
        // of stopping immediately, flatten the bulge to 0 over a few
        // frames (see contentStep) so it doesn't just vanish mid-shape.
        isReturning = true
    }

    override func contentIsAllHome() -> Bool {
        currentAmount == 0
    }

    override func contentStep(dt: CGFloat, bounds: CGRect, speedMultiplier: CGFloat) {
        if isReturning {
            let rate = min(1, dt * 8.0 * max(speedMultiplier, 0.4))
            currentAmount += (0 - currentAmount) * rate
            if abs(currentAmount) < 0.01 { currentAmount = 0 }
        } else {
            currentAmount = settings.bulgeAmount

            let radius = settings.bulgeSize
            x += vx * dt * speedMultiplier
            y += vy * dt * speedMultiplier

            if x - radius < bounds.minX { x = bounds.minX + radius; vx = abs(vx) }
            else if x + radius > bounds.maxX { x = bounds.maxX - radius; vx = -abs(vx) }

            if y - radius < bounds.minY { y = bounds.minY + radius; vy = abs(vy) }
            else if y + radius > bounds.maxY { y = bounds.maxY - radius; vy = -abs(vy) }
        }

        updateFilter()
    }

    /// Builds a brand new `CIFilter` every frame, rather than mutating and
    /// reassigning one long-lived instance — reusing the same object left
    /// the `filters` array `isEqual` to its previous value each frame, so
    /// Core Animation decided nothing had changed and never recomposited
    /// past the very first frame. A fresh instance guarantees it always
    /// looks like a real change.
    private func updateFilter() {
        let filter = CIFilter(name: "CIBumpDistortion")!
        filter.setValue(CIVector(x: x, y: y), forKey: "inputCenter")
        filter.setValue(settings.bulgeSize, forKey: "inputRadius")
        filter.setValue(currentAmount, forKey: "inputScale")
        screenshotHost.layer?.filters = [filter]
    }
}
