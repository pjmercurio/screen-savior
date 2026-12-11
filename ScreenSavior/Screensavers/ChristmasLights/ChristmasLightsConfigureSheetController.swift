import Cocoa
import MetalKit

/// Builds and owns Christmas Lights' "Options…" window, entirely in code:
/// blinking pattern, bulb shape and colors, screen dimming, glow strength
/// and bulb size, with a live preview of the bulbs underneath that follows
/// the controls as they change. Changes are only written when Save is clicked.
final class ChristmasLightsConfigureSheetController: NSObject, NSWindowDelegate {

    static let shared = ChristmasLightsConfigureSheetController()

    private var window: NSWindow?
    private var patternPopup: NSPopUpButton!
    private var stylePopup: NSPopUpButton!
    private var colorPopup: NSPopUpButton!
    private var dimSlider: NSSlider!
    private var dimLabel: NSTextField!
    private var glowSlider: NSSlider!
    private var glowLabel: NSTextField!
    private var sizeSlider: NSSlider!
    private var sizeLabel: NSTextField!

    private var previewView: MTKView?
    private var previewRenderer: ChristmasLightsRenderer?

    private var onSave: (() -> Void)?
    private let settings = ChristmasLightsSettings.shared

    func makeWindow(onSave: @escaping () -> Void) -> NSWindow {
        self.onSave = onSave

        if let existing = window {
            return existing
        }

        let width: CGFloat = 400
        let height: CGFloat = 498

        let newWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                                 styleMask: [.titled, .closable],
                                 backing: .buffered,
                                 defer: false)
        newWindow.title = "Christmas Lights Options"
        newWindow.isReleasedWhenClosed = false
        newWindow.delegate = self
        newWindow.center()

        let content = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        newWindow.contentView = content

        let titleLabel = NSTextField(labelWithString: "Christmas Lights Settings")
        titleLabel.font = NSFont.boldSystemFont(ofSize: 15)
        titleLabel.frame = NSRect(x: 20, y: height - 42, width: width - 40, height: 22)
        content.addSubview(titleLabel)

        var y = height - 82

        let patternCaption = NSTextField(labelWithString: "Pattern:")
        patternCaption.frame = NSRect(x: 20, y: y, width: 120, height: 20)
        content.addSubview(patternCaption)

        patternPopup = NSPopUpButton(frame: NSRect(x: 150, y: y - 4, width: 140, height: 26), pullsDown: false)
        patternPopup.addItems(withTitles: ChristmasLightsSettings.Pattern.allCases.map(\.title))
        patternPopup.toolTip = "How the bulbs blink."
        patternPopup.target = self
        patternPopup.action = #selector(updatePreview)
        content.addSubview(patternPopup)
        y -= 36

        let styleCaption = NSTextField(labelWithString: "Bulbs:")
        styleCaption.frame = NSRect(x: 20, y: y, width: 120, height: 20)
        content.addSubview(styleCaption)

        stylePopup = NSPopUpButton(frame: NSRect(x: 150, y: y - 4, width: 140, height: 26), pullsDown: false)
        stylePopup.addItems(withTitles: ChristmasLightsSettings.BulbStyle.allCases.map(\.title))
        stylePopup.toolTip = "What kind of bulbs are on the string."
        stylePopup.target = self
        stylePopup.action = #selector(styleChanged)
        content.addSubview(stylePopup)
        y -= 36

        let colorCaption = NSTextField(labelWithString: "Color:")
        colorCaption.frame = NSRect(x: 20, y: y, width: 120, height: 20)
        content.addSubview(colorCaption)

        colorPopup = NSPopUpButton(frame: NSRect(x: 150, y: y - 4, width: 140, height: 26), pullsDown: false)
        colorPopup.addItems(withTitles: ChristmasLightsSettings.BulbColor.allCases.map(\.title))
        colorPopup.toolTip = "Multicolored, warm white, or all red, blue or green. (Tomatoes are always red.)"
        colorPopup.target = self
        colorPopup.action = #selector(updatePreview)
        content.addSubview(colorPopup)
        y -= 36

        let dimRange = ChristmasLightsSettings.dimRange
        (dimSlider, dimLabel) = addSliderRow(to: content, y: &y, width: width, title: "Screen brightness:",
                                             min: Double(dimRange.lowerBound), max: Double(dimRange.upperBound),
                                             toolTip: "How bright the screen stays underneath the lights.")
        let glowRange = ChristmasLightsSettings.glowRange
        (glowSlider, glowLabel) = addSliderRow(to: content, y: &y, width: width, title: "Glow:",
                                               min: Double(glowRange.lowerBound), max: Double(glowRange.upperBound),
                                               toolTip: "How strongly the bulbs light up the screen around them.")
        let sizeRange = ChristmasLightsSettings.bulbSizeRange
        (sizeSlider, sizeLabel) = addSliderRow(to: content, y: &y, width: width, title: "Bulb size:",
                                               min: Double(sizeRange.lowerBound), max: Double(sizeRange.upperBound),
                                               toolTip: "How big the bulbs are (smaller bulbs means more of them).")

        addPreview(to: content, frame: NSRect(x: 20, y: 54, width: width - 40, height: y - 54 + 6))

        let defaultsButton = NSButton(title: "Default Settings", target: self, action: #selector(defaultsClicked))
        defaultsButton.frame = NSRect(x: 14, y: 12, width: 130, height: 28)
        defaultsButton.bezelStyle = .rounded
        content.addSubview(defaultsButton)

        let cancelButton = NSButton(title: "Cancel", target: self, action: #selector(cancelClicked))
        cancelButton.frame = NSRect(x: width - 190, y: 12, width: 84, height: 28)
        cancelButton.bezelStyle = .rounded
        cancelButton.keyEquivalent = "\u{1b}"
        content.addSubview(cancelButton)

        let saveButton = NSButton(title: "Save", target: self, action: #selector(saveClicked))
        saveButton.frame = NSRect(x: width - 98, y: 12, width: 78, height: 28)
        saveButton.bezelStyle = .rounded
        saveButton.keyEquivalent = "\r"
        content.addSubview(saveButton)

        load(pattern: settings.pattern, style: settings.bulbStyle, color: settings.bulbColor, dim: settings.dim, glow: settings.glow, size: settings.bulbSize)

        self.window = newWindow
        return newWindow
    }

    /// A small live view of the lights over a dark stand-in screen, drawn
    /// by the screensaver's own renderer with the window's unsaved choices.
    private func addPreview(to content: NSView, frame: NSRect) {
        guard let device = MTLCreateSystemDefaultDevice(),
              let renderer = ChristmasLightsRenderer(device: device) else { return }
        renderer.isPreview = true
        renderer.setScreenshot(Self.previewBackground(aspect: frame.height / frame.width))

        let view = MTKView(frame: frame, device: device)
        view.colorPixelFormat = .bgra8Unorm
        view.preferredFramesPerSecond = 60
        view.delegate = renderer
        view.wantsLayer = true
        view.layer?.cornerRadius = 8
        view.layer?.masksToBounds = true
        view.toolTip = "Preview"
        content.addSubview(view)
        previewView = view
        previewRenderer = renderer
    }

    /// A stand-in for the screen for the bulbs' light to fall on: a
    /// screenshot of a macOS desktop (Finder, Stickies and Calculator
    /// windows), filling the preview and lined up with its top so the menu
    /// bar sits under the string. Falls back to a plain backdrop if the picture is missing.
    private static func previewBackground(aspect: CGFloat) -> CGImage? {
        let width = 840, height = max(1, Int(840 * aspect))
        if let url = Bundle.main.url(forResource: "christmaslights_preview", withExtension: "png"),
           let source = CGImageSourceCreateWithURL(url as CFURL, nil),
           let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
           let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                   space: CGColorSpaceCreateDeviceRGB(),
                                   bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
            let scale = max(CGFloat(width) / CGFloat(image.width), CGFloat(height) / CGFloat(image.height))
            let drawn = CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: (CGFloat(width) - drawn.width) / 2, y: CGFloat(height) - drawn.height,
                                           width: drawn.width, height: drawn.height))
            return context.makeImage()
        }
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let colors = [CGColor(srgbRed: 0.20, green: 0.23, blue: 0.30, alpha: 1),
                      CGColor(srgbRed: 0.42, green: 0.45, blue: 0.52, alpha: 1)] as CFArray
        if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
            context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: height), options: [])
        }
        context.setFillColor(CGColor(gray: 0.9, alpha: 1))
        context.addPath(CGPath(roundedRect: CGRect(x: 150, y: 0, width: 380, height: 150), cornerWidth: 10, cornerHeight: 10, transform: nil))
        context.fillPath()
        context.setFillColor(CGColor(gray: 0.62, alpha: 1))
        for i in 0..<4 {
            context.fill(CGRect(x: 180, y: 112 - i * 26, width: 260 + (i * 47 % 80), height: 8))
        }
        return context.makeImage()
    }

    /// Shows the controls' current (unsaved) values in the preview.
    @objc private func updatePreview() {
        tintSliders()
        guard previewRenderer != nil else { return }
        previewRenderer?.previewLook = ChristmasLightsLook(
            pattern: ChristmasLightsSettings.Pattern(rawValue: patternPopup.indexOfSelectedItem) ?? ChristmasLightsSettings.defaultPattern,
            bulbStyle: ChristmasLightsSettings.BulbStyle(rawValue: stylePopup.indexOfSelectedItem) ?? ChristmasLightsSettings.defaultBulbStyle,
            bulbColor: ChristmasLightsSettings.BulbColor(rawValue: colorPopup.indexOfSelectedItem) ?? ChristmasLightsSettings.defaultBulbColor,
            dim: Float(dimSlider.doubleValue),
            glow: Float(glowSlider.doubleValue),
            bulbSize: Float(sizeSlider.doubleValue))
    }

    /// Fills the sliders' tracks with the chosen bulbs' colors: one color
    /// (soft white), shades of it (red, blue, tomatoes), or for rainbow the
    /// shape's colors spread across the track in hue order.
    private func tintSliders() {
        let style = ChristmasLightsSettings.BulbStyle(rawValue: stylePopup.indexOfSelectedItem) ?? ChristmasLightsSettings.defaultBulbStyle
        let color = ChristmasLightsSettings.BulbColor(rawValue: colorPopup.indexOfSelectedItem) ?? ChristmasLightsSettings.defaultBulbColor
        let colors = ChristmasLightsLayout.colors(for: style, color: color)
            .map { NSColor(srgbRed: CGFloat($0.x), green: CGFloat($0.y), blue: CGFloat($0.z), alpha: 1) }
            .sorted { $0.hueComponent < $1.hueComponent }
        for slider in [dimSlider, glowSlider, sizeSlider] {
            (slider?.cell as? TintedSliderCell)?.fillColors = colors
        }
    }

    func windowWillClose(_ notification: Notification) {
        // Closed with the close button: build a fresh window (and preview) next time.
        stopPreview()
        window = nil
    }

    private func stopPreview() {
        previewView?.isPaused = true
        previewView?.delegate = nil
        previewView = nil
        previewRenderer = nil
    }

    private func addSliderRow(to content: NSView, y: inout CGFloat, width: CGFloat, title: String,
                              min: Double, max: Double, toolTip: String) -> (NSSlider, NSTextField) {
        let caption = NSTextField(labelWithString: title)
        caption.frame = NSRect(x: 20, y: y, width: 128, height: 20)
        content.addSubview(caption)

        let slider = NSSlider(frame: .zero)
        // Track filled in the bulbs' colors rather than the system accent color.
        slider.cell = TintedSliderCell()
        slider.minValue = min
        slider.maxValue = max
        slider.doubleValue = min
        slider.isContinuous = true
        slider.target = self
        slider.action = #selector(slidersChanged)
        slider.frame = NSRect(x: 150, y: y - 2, width: width - 230, height: 24)
        slider.toolTip = toolTip
        content.addSubview(slider)

        let label = NSTextField(labelWithString: "")
        label.frame = NSRect(x: width - 72, y: y, width: 60, height: 20)
        content.addSubview(label)

        y -= 36
        return (slider, label)
    }

    private func load(pattern: ChristmasLightsSettings.Pattern, style: ChristmasLightsSettings.BulbStyle,
                      color: ChristmasLightsSettings.BulbColor, dim: Float, glow: Float, size: Float) {
        patternPopup.selectItem(at: pattern.rawValue)
        stylePopup.selectItem(at: style.rawValue)
        colorPopup.selectItem(at: color.rawValue)
        styleChanged()
        dimSlider.doubleValue = Double(dim)
        glowSlider.doubleValue = Double(glow)
        sizeSlider.doubleValue = Double(size)
        slidersChanged()
    }

    /// Tomatoes are only red: the color choice is greyed out for them.
    @objc private func styleChanged() {
        let style = ChristmasLightsSettings.BulbStyle(rawValue: stylePopup.indexOfSelectedItem) ?? .c9
        colorPopup.isEnabled = style.hasColorChoice
        updatePreview()
    }

    @objc private func slidersChanged() {
        dimLabel.stringValue = "\(Int((dimSlider.doubleValue * 100).rounded()))%"
        glowLabel.stringValue = String(format: "%.2f×", glowSlider.doubleValue)
        sizeLabel.stringValue = String(format: "%.2f×", sizeSlider.doubleValue)
        updatePreview()
    }

    @objc private func defaultsClicked() {
        load(pattern: ChristmasLightsSettings.defaultPattern, style: ChristmasLightsSettings.defaultBulbStyle,
             color: ChristmasLightsSettings.defaultBulbColor, dim: ChristmasLightsSettings.defaultDim,
             glow: ChristmasLightsSettings.defaultGlow, size: ChristmasLightsSettings.defaultBulbSize)
    }

    @objc private func saveClicked() {
        settings.pattern = ChristmasLightsSettings.Pattern(rawValue: patternPopup.indexOfSelectedItem) ?? ChristmasLightsSettings.defaultPattern
        settings.bulbStyle = ChristmasLightsSettings.BulbStyle(rawValue: stylePopup.indexOfSelectedItem) ?? ChristmasLightsSettings.defaultBulbStyle
        settings.bulbColor = ChristmasLightsSettings.BulbColor(rawValue: colorPopup.indexOfSelectedItem) ?? ChristmasLightsSettings.defaultBulbColor
        settings.dim = Float(dimSlider.doubleValue)
        settings.glow = Float(glowSlider.doubleValue)
        settings.bulbSize = Float(sizeSlider.doubleValue)
        onSave?()
        dismiss()
    }

    @objc private func cancelClicked() {
        dismiss()
    }

    private func dismiss() {
        stopPreview()
        window?.orderOut(nil)
        window = nil
    }
}

/// A horizontal slider cell whose filled part of the track (left of the
/// knob) is drawn in a chosen color or left-to-right gradient, instead of
/// the system accent color. The knob is the standard one.
private final class TintedSliderCell: NSSliderCell {
    /// One color for a solid fill, several for a gradient across the filled part.
    var fillColors: [NSColor] = [.controlAccentColor] {
        didSet { controlView?.needsDisplay = true }
    }

    override func drawBar(inside rect: NSRect, flipped: Bool) {
        let height: CGFloat = 4
        let bar = NSRect(x: rect.minX, y: rect.midY - height / 2, width: rect.width, height: height)
        let radius = height / 2
        NSColor.labelColor.withAlphaComponent(0.13).setFill()
        NSBezierPath(roundedRect: bar, xRadius: radius, yRadius: radius).fill()

        let knobX = knobRect(flipped: flipped).midX
        let filled = NSRect(x: bar.minX, y: bar.minY, width: max(0, knobX - bar.minX), height: bar.height)
        guard filled.width > 0 else { return }
        let alpha: CGFloat = isEnabled ? 1 : 0.4
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: filled, xRadius: radius, yRadius: radius).addClip()
        if fillColors.count > 1, let gradient = NSGradient(colors: fillColors.map { $0.withAlphaComponent(alpha) }) {
            gradient.draw(in: filled, angle: 0)
        } else {
            (fillColors.first ?? .controlAccentColor).withAlphaComponent(alpha).setFill()
            filled.fill()
        }
        NSGraphicsContext.restoreGraphicsState()
    }
}
