import Cocoa
import QuartzCore
import CoreImage

/// A click-through canvas that draws whatever `CIImage` it's handed via
/// traditional `NSView.draw(_:)` — deliberately not layer-backed, and
/// deliberately not going through `CALayer.contents` or `.filters` at
/// all. Two other approaches were tried and ruled out for `LotsaWater`
/// specifically:
///
/// - Reassigning `layer.contents` to a freshly-baked `CGImage` every
///   frame produced a visible one-time positional shift right as
///   rendering started, for reasons that were never fully pinned down
///   despite the extent/scale bookkeeping all checking out correct.
/// - Driving the kernel through `CALayer.filters` (the way `Bulge` runs
///   its `CIBumpDistortion`) avoids that shift, but custom `CIFilter`/
///   `CIKernel`-backed filters are confirmed (several long-standing
///   Apple Developer Forum reports) to never actually have their
///   `outputImage` invoked when used as a layer filter on macOS — only
///   Apple's own built-in filters do. The effect silently never ran.
///
/// Plain `draw(_:)` sidesteps both: `CIContext.draw(_:in:from:)` renders
/// directly into the current (correctly DPI-scaled, AppKit-managed)
/// graphics context, so there's no layer-content bookkeeping to get
/// wrong, and it's a completely standard, fully-supported way to render
/// arbitrary Core Image output — custom kernels included.
private final class WaterCanvasView: NSView {
    var currentImage: CIImage?

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override var isFlipped: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        guard let currentImage, let cgContext = NSGraphicsContext.current?.cgContext else { return }
        let ciContext = CIContext(cgContext: cgContext, options: nil)
        ciContext.draw(currentImage, in: bounds, from: currentImage.extent)
    }
}

/// Hosts the screenshot and drives the water simulation: schedules
/// randomly-timed drips (heavier/lighter per the Rainfall setting), steps
/// the wave solver, and redraws the refracted+shaded screenshot every
/// frame via `WaterCanvasView` above.
///
/// Unlike Bouncing Windows, there's no "real" position to return to (this is
/// a static screenshot being distorted, not real captured windows) — on
/// wake, new drips just stop and the wave solver's own physical damping
/// (see `WaterSurface`) fades the existing ripples out naturally, capped
/// at `maxReturningDuration` so a very calm pool doesn't hang around.
final class LotsaWaterOverlayView: ScreensaverOverlayView {

    private let waterCanvas = WaterCanvasView()
    private let settings = LotsaWaterSettings.shared
    private let ciContext = CIContext(options: nil)

    private var screenshotCIImage: CIImage?
    private var surface: WaterSurface?

    /// Physical domain half-extents in the simulation's own units — kept
    /// separate from pixel dimensions, matching the original's `water_w`/
    /// `water_h` (see `WaterFieldMapBuilder`).
    private var waterW: Float = 1
    private var waterH: Float = 1
    private var pixelWidth: Float = 1
    private var pixelHeight: Float = 1

    private var simTime: Float = 0
    private var nextDripTime: Float = 1

    private var isReturning = false
    private var returningElapsed: CGFloat = 0
    private let maxReturningDuration: CGFloat = 1.0

    override init(frame: NSRect) {
        super.init(frame: frame)
        waterCanvas.frame = bounds
        waterCanvas.autoresizingMask = [.width, .height]
        addSubview(waterCanvas)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// Installs the screenshot, builds a fresh wave solver at the
    /// currently-configured detail/accuracy, and starts the show.
    func configure(screenshot: CGImage, screenFrame: CGRect) {
        screenshotCIImage = CIImage(cgImage: screenshot)
        waterCanvas.currentImage = screenshotCIImage
        waterCanvas.needsDisplay = true

        pixelWidth = Float(screenshot.width)
        pixelHeight = Float(screenshot.height)

        // Mirrors the original's `screen_scale` normalization exactly, so
        // the ported wave-physics constants (drip radius/amplitude, decay
        // rate) keep the same tuned "feel" relative to screen size.
        let w = Float(screenFrame.width)
        let h = Float(screenFrame.height)
        let screenScale: Float = 1.3 / sqrt(w * w + h * h)
        waterW = w * screenScale
        waterH = h * screenScale

        surface = WaterSurface(w: settings.gridSize, h: settings.gridSize,
                                maxP: settings.maxModes, maxQ: settings.maxModes,
                                v: 1, b: 1, lx: 2 * waterW, ly: 2 * waterH)

        simTime = 0
        nextDripTime = 1
        isReturning = false
        returningElapsed = 0

        startShow()
    }

    // MARK: ScreensaverOverlayView hooks

    override func contentShouldReturnHome() {
        isReturning = true
    }

    override func contentIsAllHome() -> Bool {
        returningElapsed >= maxReturningDuration
    }

    override func contentStep(dt: CGFloat, bounds: CGRect, speedMultiplier: CGFloat) {
        guard let surface, let screenshotCIImage else { return }

        let slowMotionDiv = (Float(settings.slowMotion) + 1) * (Float(settings.slowMotion) + 1)
        simTime += Float(dt) * Float(speedMultiplier) / slowMotionDiv

        if isReturning {
            returningElapsed += dt
        } else {
            scheduleDrips(surface: surface)
        }

        surface.calculateSurface(atTime: simTime)
        render(surface: surface, screenshot: screenshotCIImage)
    }

    /// Ports the original's drip-scheduling ramp: gaps between drops start
    /// wide and settle toward a steady interval set by the Rainfall
    /// setting (0 = light, 1 = heavy).
    private func scheduleDrips(surface: WaterSurface) {
        let rainfall = Float(settings.rainfall)
        let raintime = 4 * 0.9 * (rainfall - 1) * (rainfall - 1) + 0.1

        while simTime > nextDripTime {
            let x0 = Float.random(in: 0...1) * surface.lx
            let y0 = Float.random(in: 0...1) * surface.ly
            surface.addDrip(x0: x0, y0: y0, atTime: nextDripTime)
            nextDripTime += (5 - raintime) * exp(-nextDripTime / 10) + raintime
        }
    }

    private func render(surface: WaterSurface, screenshot: CIImage) {
        let waterDepth = 0.2 + Float(settings.depth) * Float(settings.depth) * 4 * 1.8

        guard let fieldMap = WaterFieldMapBuilder.build(surface: surface, waterW: waterW, waterH: waterH, waterDepth: waterDepth,
                                                         pixelWidth: pixelWidth, pixelHeight: pixelHeight) else { return }

        let fullExtent = CGRect(x: 0, y: 0, width: CGFloat(pixelWidth), height: CGFloat(pixelHeight))
        let scale = CGAffineTransform(scaleX: CGFloat(pixelWidth) / CGFloat(surface.w),
                                       y: CGFloat(pixelHeight) / CGFloat(surface.h))
        // The field map is *data*, not a picture: it must reach the kernel
        // byte-for-byte. Tagging it with no color space (NSNull) stops Core
        // Image from "linearizing" it into the working space — which was
        // the real cause of the long-standing whole-image shift: the
        // neutral value 127/255 decoded as ~0.21 instead of 0.5, i.e. a
        // uniform ~-40px offset on every pixel even on perfectly calm water.
        //
        // clampedToExtent() before scaling keeps the bilinear upsample from
        // blending the outermost texels with transparent black (rg = 0,
        // i.e. a max negative offset) along the screen edges.
        let scaledFieldImage = CIImage(cgImage: fieldMap, options: [.colorSpace: NSNull()])
            .clampedToExtent()
            .transformed(by: scale)
            .cropped(to: fullExtent)

        let output = WaterRefractionKernel.apply(to: screenshot, fieldMap: scaledFieldImage,
                                                 maxPixelOffset: CGFloat(WaterFieldMapBuilder.maxPixelOffset))

        // Bake the kernel's output to a real CGImage before displaying it,
        // the same way bakedFieldImage above already is — screenshotCIImage
        // (known-good, per the isolation test) is also CGImage-backed, not
        // a lazily-evaluated kernel graph, so this makes `output` the same
        // *kind* of CIImage rather than a fundamentally different one.
        guard let bakedOutputCGImage = ciContext.createCGImage(output, from: fullExtent) else { return }
        waterCanvas.currentImage = CIImage(cgImage: bakedOutputCGImage)
        waterCanvas.needsDisplay = true
    }
}
