import Cocoa

/// Builds and owns Hills' "Options…" window, entirely in code (no .xib),
/// same pattern as the other modules' configure sheets.
final class HillsConfigureSheetController: NSObject {

    static let shared = HillsConfigureSheetController()

    private var window: NSWindow?
    private var speedSlider: NSSlider!
    private var speedLabel: NSTextField!
    private var hillsHeightSlider: NSSlider!
    private var hillsHeightLabel: NSTextField!
    private var lookAheadSlider: NSSlider!
    private var lookAheadLabel: NSTextField!
    private var cameraHeightSlider: NSSlider!
    private var cameraHeightLabel: NSTextField!
    private var fogDensitySlider: NSSlider!
    private var fogDensityLabel: NSTextField!
    private var fogColorLabel: NSTextField!
    private var fogColorWell: NSColorWell!
    private var gridSizeSlider: NSSlider!
    private var gridSizeLabel: NSTextField!
    private var wireframeCheckbox: NSButton!

    private var onSave: (() -> Void)?
    private let settings = HillsSettings.shared

    /// Returns the existing window if Options is already open — asking
    /// for it twice without closing the first one should bring that one
    /// forward, not spawn a duplicate — otherwise builds a brand new one.
    func makeWindow(onSave: @escaping () -> Void) -> NSWindow {
        self.onSave = onSave

        if let existing = window {
            return existing
        }

        let width: CGFloat = 420
        let height: CGFloat = 420

        let newWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                                  styleMask: [.titled, .closable],
                                  backing: .buffered,
                                  defer: false)
        newWindow.title = "Hills Options"
        newWindow.isReleasedWhenClosed = false
        newWindow.center()

        let content = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        newWindow.contentView = content

        let titleLabel = NSTextField(labelWithString: "Hills Settings")
        titleLabel.font = NSFont.boldSystemFont(ofSize: 15)
        titleLabel.frame = NSRect(x: 20, y: height - 42, width: width - 40, height: 22)
        content.addSubview(titleLabel)

        var y = height - 80

        (speedSlider, speedLabel) = addRow(to: content, y: &y, title: "Speed:",
                                            value: settings.speed, min: 1, max: 40,
                                            action: #selector(speedChanged), format: "%.1f")

        (hillsHeightSlider, hillsHeightLabel) = addRow(to: content, y: &y, title: "Hills Height:",
                                                        value: settings.hillsHeight, min: 0.5, max: 10,
                                                        action: #selector(hillsHeightChanged), format: "%.2f")

        (lookAheadSlider, lookAheadLabel) = addRow(to: content, y: &y, title: "Look Ahead:",
                                                    value: settings.lookAhead, min: 0, max: 20,
                                                    action: #selector(lookAheadChanged), format: "%.1f")

        (cameraHeightSlider, cameraHeightLabel) = addRow(to: content, y: &y, title: "Camera Height:",
                                                          value: settings.cameraHeight, min: 0.2, max: 10,
                                                          action: #selector(cameraHeightChanged), format: "%.2f")

        (gridSizeSlider, gridSizeLabel) = addRow(to: content, y: &y, title: "Terrain Detail:",
                                                  value: Double(settings.gridSize), min: 32, max: 300,
                                                  action: #selector(gridSizeChanged), format: "%.0f")
        
        (fogDensitySlider, fogDensityLabel) = addRow(to: content, y: &y, title: "Fog Density:",
                                                      value: settings.fogDensity, min: 0, max: 0.05,
                                                      action: #selector(fogDensityChanged), format: "%.3f")

        self.fogColorLabel = NSTextField(labelWithString: "Fog Color:")
        fogColorLabel.frame = NSRect(x: 20, y: y, width: 80, height: 20)

        self.fogColorWell = NSColorWell()
        fogColorWell.frame = NSRect(x: 100, y: y, width: 44, height: 24)
        fogColorWell.color = settings.fogColor
        fogColorWell.target = self
        fogColorWell.action = #selector(fogColorChanged)
        fogColorWell.isEnabled = true
        content.addSubview(fogColorWell)
        content.addSubview(fogColorLabel)

        y -= 36
        let wireframeCheckbox = NSButton(checkboxWithTitle: "Wireframe", target: self, action: #selector(wireframeChanged))
        wireframeCheckbox.frame = NSRect(x: 20, y: y, width: width - 40, height: 20)
        wireframeCheckbox.state = settings.wireframe ? .on : .off
        content.addSubview(wireframeCheckbox)
        self.wireframeCheckbox = wireframeCheckbox

        let note = NSTextField(wrappingLabelWithString:
            "Terrain Detail and Wireframe take effect the next time Hills starts.")
        note.frame = NSRect(x: 20, y: 44, width: width - 40, height: 34)
        note.font = NSFont.systemFont(ofSize: 11)
        note.textColor = .secondaryLabelColor
        content.addSubview(note)

        let cancelButton = NSButton(title: "Cancel", target: self, action: #selector(cancelClicked))
        cancelButton.frame = NSRect(x: width - 190, y: 12, width: 84, height: 28)
        cancelButton.bezelStyle = .rounded
        content.addSubview(cancelButton)

        let okButton = NSButton(title: "OK", target: self, action: #selector(okClicked))
        okButton.frame = NSRect(x: width - 98, y: 12, width: 78, height: 28)
        okButton.bezelStyle = .rounded
        okButton.keyEquivalent = "\r"
        content.addSubview(okButton)

        self.window = newWindow
        return newWindow
    }

    /// Adds a "caption — slider — value" row and steps `y` up for the
    /// next one. Returns the slider/label so the caller can wire them
    /// into its own stored properties.
    private func addRow(to content: NSView, y: inout CGFloat, title: String,
                         value: Double, min: Double, max: Double,
                         action: Selector, format: String) -> (NSSlider, NSTextField) {
        let width = content.frame.width

        let caption = NSTextField(labelWithString: title)
        caption.frame = NSRect(x: 20, y: y, width: 130, height: 20)
        content.addSubview(caption)

        let slider = NSSlider(value: value, minValue: min, maxValue: max, target: self, action: action)
        slider.frame = NSRect(x: 150, y: y - 2, width: width - 220, height: 24)
        content.addSubview(slider)

        let label = NSTextField(labelWithString: String(format: format, value))
        label.frame = NSRect(x: width - 60, y: y, width: 44, height: 20)
        content.addSubview(label)

        y -= 34
        return (slider, label)
    }

    @objc private func speedChanged() {
        settings.speed = speedSlider.doubleValue
        speedLabel.stringValue = String(format: "%.1f", settings.speed)
    }

    @objc private func hillsHeightChanged() {
        settings.hillsHeight = hillsHeightSlider.doubleValue
        hillsHeightLabel.stringValue = String(format: "%.2f", settings.hillsHeight)
    }

    @objc private func lookAheadChanged() {
        settings.lookAhead = lookAheadSlider.doubleValue
        lookAheadLabel.stringValue = String(format: "%.1f", settings.lookAhead)
    }

    @objc private func cameraHeightChanged() {
        settings.cameraHeight = cameraHeightSlider.doubleValue
        cameraHeightLabel.stringValue = String(format: "%.2f", settings.cameraHeight)
    }

    @objc private func fogDensityChanged() {
        settings.fogDensity = fogDensitySlider.doubleValue
        fogDensityLabel.stringValue = String(format: "%.3f", settings.fogDensity)
    }
    
    @objc private func fogColorChanged() {
        let color = NSColor(red: CGFloat(fogColorWell.color.redComponent),
                            green: CGFloat(fogColorWell.color.greenComponent),
                            blue: CGFloat(fogColorWell.color.blueComponent),
                            alpha: 1)
        settings.fogColor = color
    }

    @objc private func gridSizeChanged() {
        let value = Int(gridSizeSlider.doubleValue.rounded())
        settings.gridSize = value
        gridSizeLabel.stringValue = "\(value)"
    }

    @objc private func wireframeChanged() {
        settings.wireframe = (wireframeCheckbox.state == .on)
    }

    @objc private func okClicked() {
        onSave?()
        dismiss()
    }

    @objc private func cancelClicked() {
        dismiss()
    }

    private func dismiss() {
        window?.orderOut(nil)
        window = nil
    }
}
