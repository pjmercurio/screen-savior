import Cocoa
import QuartzCore

/// Hosts and animates the bouncing window cards.
final class BouncingWindowsOverlayView: ScreensaverOverlayView {

    private let cardsHost = PassthroughView()
    private var cards: [WindowCard] = []

    override init(frame: NSRect) {
        super.init(frame: frame)
        cardsHost.wantsLayer = true
        cardsHost.layer = CALayer()
        cardsHost.frame = bounds
        cardsHost.autoresizingMask = [.width, .height]
        addSubview(cardsHost)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// Builds cards from captured windows (fullscreen ones filtered out
    /// for now — see `WindowCard.isFullscreen`) and kicks off the show.
    func configure(with captured: [CapturedWindow], screenFrame: CGRect) {
        cardsHost.layer?.sublayers?.forEach { $0.removeFromSuperlayer() }

        let normalWindows = captured.filter {
            !WindowCard.isFullscreen(frame: $0.frame, screenFrame: screenFrame)
        }

        // Smallest added last (top) — smallest window always ends up
        // visually on top when bouncing windows overlap.
        let normalLargestFirst = normalWindows.sorted {
            $0.frame.width * $0.frame.height > $1.frame.width * $1.frame.height
        }

        cards = normalLargestFirst.map { WindowCard(captured: $0) }

        for card in cards {
            cardsHost.layer?.addSublayer(card.layer)
            card.syncLayer()
        }

        startShow()
    }

    // MARK: ScreensaverOverlayView hooks

    override func contentDidLaunch() {
        for card in cards { card.launch() }
    }

    override func contentShouldReturnHome() {
        for card in cards { card.returnHome() }
    }

    override func contentIsAllHome() -> Bool {
        cards.allSatisfy { $0.mode == .home }
    }

    override func contentStep(dt: CGFloat, bounds: CGRect, speedMultiplier: CGFloat) {
        for card in cards {
            card.step(dt: dt, bounds: bounds, speedMultiplier: speedMultiplier)
            card.syncLayer()
        }
    }
}
