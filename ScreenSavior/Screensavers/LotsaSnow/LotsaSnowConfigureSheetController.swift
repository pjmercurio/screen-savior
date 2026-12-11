import Cocoa

/// The original's sample flake beside the colour wells
/// (`LSShadowedImageView`): a freshly grown flake, white with a soft black
/// shadow.
private final class LotsaSnowFlakePreview: NSView {

    var image: NSImage? {
        didSet { needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let image else { return }
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowBlurRadius = 4
        shadow.shadowColor = .black
        shadow.set()
        NSGraphicsContext.current?.imageInterpolation = .high
        image.draw(in: bounds.insetBy(dx: 2, dy: 2))
        NSGraphicsContext.restoreGraphicsState()
    }

    /// Grows a new flake the way the original's `makeNewSnowFlake:` did.
    static func makeFlakeImage() -> NSImage? {
        let grower = LotsaSnowGrower(size: LotsaSnowScene.flakeGridSize, seed: UInt32.random(in: .min ... .max))
        var steps = 0
        repeat {
            grower.randomWalkParameters()
            grower.grow()
            steps += 1
        } while steps < LotsaSnowScene.maximumGrowthSteps && !grower.isOvergrown

        // White, with the coverage as (premultiplied) alpha.
        let coverage = grower.makeImage()
        var rgba = [UInt8](repeating: 0, count: coverage.count * 4)
        for (index, value) in coverage.enumerated() {
            rgba[index * 4] = value
            rgba[index * 4 + 1] = value
            rgba[index * 4 + 2] = value
            rgba[index * 4 + 3] = value
        }
        guard let provider = CGDataProvider(data: Data(rgba) as CFData),
              let cgImage = CGImage(width: grower.imageWidth, height: grower.imageHeight, bitsPerComponent: 8,
                                    bitsPerPixel: 32, bytesPerRow: grower.imageWidth * 4,
                                    space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                    provider: provider, decode: nil, shouldInterpolate: true,
                                    intent: .defaultIntent) else {
            return nil
        }
        return NSImage(cgImage: cgImage, size: NSSize(width: grower.imageWidth, height: grower.imageHeight))
    }
}

/// Builds and owns Lotsa Snow's "Options…" window, entirely in code, with
/// the original configure sheet's controls: Growth rate, the sky's three
/// colours, "Snow falling on desktop" with its Fade down level, and the
/// Clock pop-up. Changes are only written when Save is clicked.
final class LotsaSnowConfigureSheetController: NSObject {

    static let shared = LotsaSnowConfigureSheetController()

    private var window: NSWindow?
    private var growthSlider: NSSlider!
    private var topWell: NSColorWell!
    private var bottomWell: NSColorWell!
    private var glareWell: NSColorWell!
    private var desktopCheckbox: NSButton!
    private var fadeSlider: NSSlider!
    private var clockPopUp: NSPopUpButton!
    private var colorControls: [NSControl] = []

    private var onSave: (() -> Void)?
    private let settings = LotsaSnowSettings.shared

    func makeWindow(onSave: @escaping () -> Void) -> NSWindow {
        self.onSave = onSave

        if let existing = window {
            return existing
        }

        let width: CGFloat = 400
        let height: CGFloat = 430

        let newWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                                 styleMask: [.titled, .closable],
                                 backing: .buffered,
                                 defer: false)
        newWindow.title = "Lotsa Snow Options"
        newWindow.isReleasedWhenClosed = false
        newWindow.center()

        let content = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        newWindow.contentView = content

        let titleLabel = NSTextField(labelWithString: "Lotsa Snow Settings")
        titleLabel.font = NSFont.boldSystemFont(ofSize: 15)
        titleLabel.frame = NSRect(x: 20, y: height - 42, width: width - 40, height: 22)
        content.addSubview(titleLabel)

        var y = height - 86
        growthSlider = addSliderRow(to: content, y: &y, title: "Growth rate:",
                                    range: LotsaSnowSettings.growthRateRange, minLabel: "Low", maxLabel: "High",
                                    toolTip: "How fast the snowflakes grow — faster means more snow.")
        addSeparator(to: content, y: y + 14)

        // Colours, with a freshly grown sample flake beside them.
        y -= 16
        let colorsCaption = NSTextField(labelWithString: "Colours:")
        colorsCaption.frame = NSRect(x: 20, y: y, width: 110, height: 20)
        content.addSubview(colorsCaption)

        let preview = LotsaSnowFlakePreview(frame: NSRect(x: 20, y: y - 104, width: 90, height: 78))
        preview.image = LotsaSnowFlakePreview.makeFlakeImage()
        preview.toolTip = "A freshly grown snowflake — every flake is different."
        content.addSubview(preview)

        topWell = addColorWell(to: content, y: y, title: "Top of screen")
        bottomWell = addColorWell(to: content, y: y - 32, title: "Bottom of screen")
        glareWell = addColorWell(to: content, y: y - 64, title: "Glare")
        y -= 100

        desktopCheckbox = NSButton(checkboxWithTitle: "Snow falling on desktop", target: self,
                                   action: #selector(desktopToggled))
        desktopCheckbox.frame = NSRect(x: 136, y: y, width: 240, height: 20)
        desktopCheckbox.toolTip = "Let the snow fall over the desktop instead of the coloured sky (needs Screen Recording access)."
        content.addSubview(desktopCheckbox)
        y -= 40

        fadeSlider = addSliderRow(to: content, y: &y, title: "Fade down:",
                                  range: LotsaSnowSettings.desktopFadeRange, minLabel: "Dark", maxLabel: "Normal",
                                  toolTip: "How bright the desktop stays behind the snow.")
        addSeparator(to: content, y: y + 14)
        y -= 12

        let clockCaption = NSTextField(labelWithString: "Clock:")
        clockCaption.frame = NSRect(x: 20, y: y, width: 110, height: 20)
        content.addSubview(clockCaption)
        clockPopUp = NSPopUpButton(frame: NSRect(x: 136, y: y - 4, width: 150, height: 26), pullsDown: false)
        clockPopUp.addItems(withTitles: LotsaSnowSettings.ClockSize.allCases.map(\.title))
        clockPopUp.toolTip = "Show the time in the top-right corner."
        content.addSubview(clockPopUp)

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

        load(growthRate: settings.growthRate, top: settings.topColor, bottom: settings.bottomColor,
             glare: settings.glareColor, useDesktop: settings.useDesktop, desktopFade: settings.desktopFade,
             clockSize: settings.clockSize)

        self.window = newWindow
        return newWindow
    }

    private func addSliderRow(to content: NSView, y: inout CGFloat, title: String, range: ClosedRange<Double>,
                              minLabel: String, maxLabel: String, toolTip: String) -> NSSlider {
        let width = content.frame.width

        let caption = NSTextField(labelWithString: title)
        caption.frame = NSRect(x: 20, y: y, width: 110, height: 20)
        content.addSubview(caption)

        let slider = NSSlider(value: range.lowerBound, minValue: range.lowerBound, maxValue: range.upperBound,
                              target: nil, action: nil)
        slider.frame = NSRect(x: 136, y: y - 2, width: width - 156, height: 24)
        slider.numberOfTickMarks = 11
        slider.allowsTickMarkValuesOnly = false
        slider.toolTip = toolTip
        content.addSubview(slider)

        let small = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        let low = NSTextField(labelWithString: minLabel)
        low.font = small
        low.frame = NSRect(x: 136, y: y - 20, width: 100, height: 14)
        content.addSubview(low)
        let high = NSTextField(labelWithString: maxLabel)
        high.font = small
        high.alignment = .right
        high.frame = NSRect(x: width - 120, y: y - 20, width: 100, height: 14)
        content.addSubview(high)

        y -= 52
        return slider
    }

    private func addColorWell(to content: NSView, y: CGFloat, title: String) -> NSColorWell {
        let well = NSColorWell(frame: NSRect(x: 136, y: y - 2, width: 52, height: 24))
        content.addSubview(well)
        let label = NSTextField(labelWithString: title)
        label.frame = NSRect(x: 196, y: y, width: 180, height: 20)
        content.addSubview(label)
        colorControls += [well, label]
        return well
    }

    private func addSeparator(to content: NSView, y: CGFloat) {
        let separator = NSBox(frame: NSRect(x: 20, y: y, width: content.frame.width - 40, height: 1))
        separator.boxType = .separator
        content.addSubview(separator)
    }

    private func load(growthRate: Double, top: LotsaSnowSettings.Color, bottom: LotsaSnowSettings.Color,
                      glare: LotsaSnowSettings.Color, useDesktop: Bool, desktopFade: Double,
                      clockSize: LotsaSnowSettings.ClockSize) {
        growthSlider.doubleValue = growthRate
        topWell.color = Self.nsColor(top)
        bottomWell.color = Self.nsColor(bottom)
        glareWell.color = Self.nsColor(glare)
        desktopCheckbox.state = useDesktop ? .on : .off
        fadeSlider.doubleValue = desktopFade
        clockPopUp.selectItem(at: clockSize.rawValue)
        updateEnabledState()
    }

    /// The sky's colours only apply without the desktop, and the fade only with it.
    private func updateEnabledState() {
        let useDesktop = desktopCheckbox.state == .on
        colorControls.forEach { $0.isEnabled = !useDesktop }
        fadeSlider.isEnabled = useDesktop
    }

    private static func nsColor(_ color: LotsaSnowSettings.Color) -> NSColor {
        NSColor(srgbRed: color.red, green: color.green, blue: color.blue, alpha: 1)
    }

    private static func settingsColor(_ color: NSColor) -> LotsaSnowSettings.Color {
        let srgb = color.usingColorSpace(.sRGB) ?? color
        return LotsaSnowSettings.Color(red: Double(srgb.redComponent), green: Double(srgb.greenComponent),
                                       blue: Double(srgb.blueComponent))
    }

    @objc private func desktopToggled() {
        updateEnabledState()
    }

    @objc private func defaultsClicked() {
        load(growthRate: LotsaSnowSettings.defaultGrowthRate, top: LotsaSnowSettings.defaultTopColor,
             bottom: LotsaSnowSettings.defaultBottomColor, glare: LotsaSnowSettings.defaultGlareColor,
             useDesktop: LotsaSnowSettings.defaultUseDesktop, desktopFade: LotsaSnowSettings.defaultDesktopFade,
             clockSize: LotsaSnowSettings.defaultClockSize)
    }

    @objc private func saveClicked() {
        settings.growthRate = growthSlider.doubleValue
        settings.topColor = Self.settingsColor(topWell.color)
        settings.bottomColor = Self.settingsColor(bottomWell.color)
        settings.glareColor = Self.settingsColor(glareWell.color)
        settings.useDesktop = desktopCheckbox.state == .on
        settings.desktopFade = fadeSlider.doubleValue
        settings.clockSize = LotsaSnowSettings.ClockSize(rawValue: clockPopUp.indexOfSelectedItem) ?? .none
        onSave?()
        dismiss()
    }

    @objc private func cancelClicked() {
        dismiss()
    }

    private func dismiss() {
        NSColorPanel.shared.orderOut(nil)
        window?.orderOut(nil)
        window = nil
    }
}
