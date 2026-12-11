import Cocoa
import QuartzCore

/// One window card: bounces around the screen in a straight line and
/// reflects off the edges, DVD-logo style — flat 2D, no rotation, no
/// depth. The real window never moves; only this visual stand-in does,
/// so "returning home" carries zero risk to the real app.
final class WindowCard {

    enum Mode {
        case idle       // initial hold before launch
        case flying     // bouncing
        case returning  // easing back to its real home position
        case home       // settled back at home after returning
    }

    let layer: CALayer

    let homeX: CGFloat
    let homeY: CGFloat
    let homeSize: CGSize
    let title: String

    var x: CGFloat
    var y: CGFloat
    private var vx: CGFloat
    private var vy: CGFloat

    private(set) var mode: Mode = .idle

    init(captured: CapturedWindow) {
        homeX = captured.frame.midX
        homeY = captured.frame.midY
        homeSize = captured.frame.size
        title = captured.title

        x = homeX
        y = homeY

        let speed: CGFloat = 90
        vx = (Bool.random() ? 1 : -1) * CGFloat.random(in: speed * 0.6...speed)
        vy = (Bool.random() ? 1 : -1) * CGFloat.random(in: speed * 0.6...speed)

        layer = WindowCard.makeLayer(image: captured.image, size: homeSize)
        layer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        layer.position = CGPoint(x: x, y: y)
    }

    /// True if a window's frame covers almost the entire screen. Used
    /// upstream to exclude these from the bouncing cards for now — they
    /// fall through to the desktop background image instead.
    static func isFullscreen(frame: CGRect, screenFrame: CGRect) -> Bool {
        frame.width / screenFrame.width >= 0.92 && frame.height / screenFrame.height >= 0.92
    }

    func launch() {
        mode = .flying
    }

    func returnHome() {
        guard mode == .flying else { return }
        mode = .returning
    }

    func step(dt: CGFloat, bounds: CGRect, speedMultiplier: CGFloat) {
        switch mode {
        case .idle, .home:
            return
        case .flying:
            stepBouncing(dt: dt, bounds: bounds, speedMultiplier: speedMultiplier)
        case .returning:
            stepReturning(dt: dt, speedMultiplier: speedMultiplier)
        }
    }

    private func stepBouncing(dt: CGFloat, bounds: CGRect, speedMultiplier: CGFloat) {
        x += vx * dt * speedMultiplier
        y += vy * dt * speedMultiplier

        let halfW = homeSize.width / 2
        let halfH = homeSize.height / 2

        if x - halfW < bounds.minX { x = bounds.minX + halfW; vx = abs(vx) }
        else if x + halfW > bounds.maxX { x = bounds.maxX - halfW; vx = -abs(vx) }

        if y - halfH < bounds.minY { y = bounds.minY + halfH; vy = abs(vy) }
        else if y + halfH > bounds.maxY { y = bounds.maxY - halfH; vy = -abs(vy) }
    }

    private func stepReturning(dt: CGFloat, speedMultiplier: CGFloat) {
        // Bumped from 2.4 -> 4.0 so cards snap home noticeably faster
        // once woken.
        let rate = min(1, dt * 4.0 * max(speedMultiplier, 0.4))
        x += (homeX - x) * rate
        y += (homeY - y) * rate

        if abs(x - homeX) < 0.5 && abs(y - homeY) < 0.5 {
            x = homeX; y = homeY
            mode = .home
        }
    }

    func syncLayer() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.position = CGPoint(x: x, y: y)
        CATransaction.commit()
    }

    private static func makeLayer(image: CGImage, size: CGSize) -> CALayer {
        let container = CALayer()
        container.bounds = CGRect(origin: .zero, size: size)
        container.shadowColor = NSColor.black.cgColor
        container.shadowOpacity = 0.5
        container.shadowRadius = 14
        container.shadowOffset = CGSize(width: 0, height: -8)

        let clip = CALayer()
        clip.frame = container.bounds
        clip.cornerRadius = 8
        clip.masksToBounds = true
        clip.contents = image
        clip.contentsGravity = .resizeAspectFill
        container.addSublayer(clip)

        return container
    }
}
