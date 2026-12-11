import Cocoa

/// The optional clock of the c3.cx "Lotsa" screensavers (their shared
/// `LotsaClockView`/`LotsaClockWindow`, used by Lotsa Glass and Lotsa Snow):
/// the 24-hour time in Futura Condensed ExtraBold, white with a black
/// outline a sixth of the point size wide, in the top-right corner,
/// fading in over its first two seconds.
final class LotsaClockView: NSView {

    private let font: NSFont
    private let stroke: CGFloat
    private var timer: Timer?
    private var fadeStart: CFTimeInterval = 0
    private var shownMinute = -1
    private let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    init(pointSize: CGFloat) {
        font = NSFont(name: "Futura-CondensedExtraBold", size: pointSize) ?? NSFont.boldSystemFont(ofSize: pointSize)
        stroke = pointSize / 6
        super.init(frame: .zero)
        // Sized to fit "88:88" plus an outline-width margin, like the original.
        let bounds = Self.path(for: "88:88", font: font, at: .zero).bounds
        setFrameSize(NSSize(width: bounds.width + 2 * stroke, height: bounds.height + 2 * stroke))
        alphaValue = 0
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        timer?.invalidate()
        timer = nil
        guard window != nil else { return }
        fadeStart = CACurrentMediaTime()
        let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func tick() {
        let x = min((CACurrentMediaTime() - fadeStart) / 2, 1)
        alphaValue = x * x * (3 - 2 * x)
        let minute = Calendar.current.component(.minute, from: Date())
        if minute != shownMinute {
            shownMinute = minute
            needsDisplay = true
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        // Baseline at the margin, as the original's pathFromString:atPoint: did.
        let path = Self.path(for: formatter.string(from: Date()), font: font, at: NSPoint(x: stroke, y: stroke))
        path.lineWidth = stroke
        path.miterLimit = stroke / 4
        NSColor.black.setStroke()
        path.stroke()
        NSColor.white.setFill()
        path.fill()
    }

    private static func path(for string: String, font: NSFont, at origin: NSPoint) -> NSBezierPath {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: [.font: font]))
        let path = CGMutablePath()
        for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
            let count = CTRunGetGlyphCount(run)
            var glyphs = [CGGlyph](repeating: 0, count: count)
            var positions = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(location: 0, length: count), &glyphs)
            CTRunGetPositions(run, CFRange(location: 0, length: count), &positions)
            for (glyph, position) in zip(glyphs, positions) {
                guard let outline = CTFontCreatePathForGlyph(font, glyph, nil) else { continue }
                path.addPath(outline, transform: CGAffineTransform(translationX: origin.x + position.x,
                                                                   y: origin.y + position.y))
            }
        }
        return NSBezierPath(cgPath: path)
    }
}
