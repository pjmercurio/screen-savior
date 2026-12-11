import Cocoa

/// Builds and owns Lotsa Water's "Options…" window, entirely in code (no
/// .xib) — same approach as `PhotoTowerConfigureSheetController`. Slider
/// ranges/captions match the original LotsaWater's config sheet.
final class LotsaWaterConfigureSheetController: NSObject {

    static let shared = LotsaWaterConfigureSheetController()

    private var window: NSWindow?
    private var detailSlider: NSSlider!
    private var detailLabel: NSTextField!
    private var accuracySlider: NSSlider!
    private var accuracyLabel: NSTextField!
    private var slowMotionSlider: NSSlider!
    private var slowMotionLabel: NSTextField!
    private var rainfallSlider: NSSlider!
    private var rainfallLabel: NSTextField!
    private var depthSlider: NSSlider!
    private var depthLabel: NSTextField!

    private var onSave: (() -> Void)?
    private let settings = LotsaWaterSettings.shared

    func makeWindow(onSave: @escaping () -> Void) -> NSWindow {
        self.onSave = onSave

        let width: CGFloat = 420
        let height: CGFloat = 406

        let newWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                                  styleMask: [.titled, .closable],
                                  backing: .buffered,
                                  defer: false)
        newWindow.title = "Lotsa Water Options"
        newWindow.isReleasedWhenClosed = false
        newWindow.center()

        let content = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        newWindow.contentView = content

        let titleLabel = NSTextField(labelWithString: "Lotsa Water Settings")
        titleLabel.font = NSFont.boldSystemFont(ofSize: 15)
        titleLabel.frame = NSRect(x: 20, y: height - 42, width: width - 40, height: 22)
        content.addSubview(titleLabel)

        // Detail (simulation grid resolution)
        let detailCaption = NSTextField(labelWithString: "Detail:")
        detailCaption.frame = NSRect(x: 20, y: height - 80, width: 150, height: 20)
        content.addSubview(detailCaption)

        let detailSlider = NSSlider(value: Double(settings.detail), minValue: 0, maxValue: 5,
                                     target: self, action: #selector(detailChanged))
        detailSlider.numberOfTickMarks = 6
        detailSlider.allowsTickMarkValuesOnly = true
        detailSlider.frame = NSRect(x: 170, y: height - 82, width: 170, height: 24)
        content.addSubview(detailSlider)
        self.detailSlider = detailSlider

        let detailLabel = NSTextField(labelWithString: "\(settings.gridSize)\u{00D7}\(settings.gridSize)")
        detailLabel.frame = NSRect(x: 348, y: height - 80, width: 60, height: 20)
        content.addSubview(detailLabel)
        self.detailLabel = detailLabel

        // Accuracy (Fourier wave mode count)
        let accuracyCaption = NSTextField(labelWithString: "Accuracy:")
        accuracyCaption.frame = NSRect(x: 20, y: height - 114, width: 150, height: 20)
        content.addSubview(accuracyCaption)

        let accuracySlider = NSSlider(value: Double(settings.accuracy), minValue: 0, maxValue: 4,
                                       target: self, action: #selector(accuracyChanged))
        accuracySlider.numberOfTickMarks = 5
        accuracySlider.allowsTickMarkValuesOnly = true
        accuracySlider.frame = NSRect(x: 170, y: height - 116, width: 170, height: 24)
        content.addSubview(accuracySlider)
        self.accuracySlider = accuracySlider

        let accuracyLabel = NSTextField(labelWithString: "\(settings.maxModes) modes")
        accuracyLabel.frame = NSRect(x: 348, y: height - 114, width: 64, height: 20)
        content.addSubview(accuracyLabel)
        self.accuracyLabel = accuracyLabel

        // Slow motion
        let slowMotionCaption = NSTextField(labelWithString: "Slow motion:")
        slowMotionCaption.frame = NSRect(x: 20, y: height - 148, width: 150, height: 20)
        content.addSubview(slowMotionCaption)

        let slowMotionSlider = NSSlider(value: Double(settings.slowMotion), minValue: 0, maxValue: 1,
                                         target: self, action: #selector(slowMotionChanged))
        slowMotionSlider.frame = NSRect(x: 170, y: height - 150, width: 170, height: 24)
        content.addSubview(slowMotionSlider)
        self.slowMotionSlider = slowMotionSlider

        let slowMotionLabel = NSTextField(labelWithString: "\(Int(settings.slowMotion * 100))%")
        slowMotionLabel.frame = NSRect(x: 348, y: height - 148, width: 50, height: 20)
        content.addSubview(slowMotionLabel)
        self.slowMotionLabel = slowMotionLabel

        // Rainfall
        let rainfallCaption = NSTextField(labelWithString: "Rainfall:")
        rainfallCaption.frame = NSRect(x: 20, y: height - 182, width: 150, height: 20)
        content.addSubview(rainfallCaption)

        let rainfallSlider = NSSlider(value: Double(settings.rainfall), minValue: 0, maxValue: 1,
                                       target: self, action: #selector(rainfallChanged))
        rainfallSlider.frame = NSRect(x: 170, y: height - 184, width: 170, height: 24)
        content.addSubview(rainfallSlider)
        self.rainfallSlider = rainfallSlider

        let rainfallLabel = NSTextField(labelWithString: "\(Int(settings.rainfall * 100))%")
        rainfallLabel.frame = NSRect(x: 348, y: height - 182, width: 50, height: 20)
        content.addSubview(rainfallLabel)
        self.rainfallLabel = rainfallLabel

        // Water depth
        let depthCaption = NSTextField(labelWithString: "Water depth:")
        depthCaption.frame = NSRect(x: 20, y: height - 216, width: 150, height: 20)
        content.addSubview(depthCaption)

        let depthSlider = NSSlider(value: Double(settings.depth), minValue: 0, maxValue: 1,
                                    target: self, action: #selector(depthChanged))
        depthSlider.frame = NSRect(x: 170, y: height - 218, width: 170, height: 24)
        content.addSubview(depthSlider)
        self.depthSlider = depthSlider

        let depthLabel = NSTextField(labelWithString: "\(Int(settings.depth * 100))%")
        depthLabel.frame = NSRect(x: 348, y: height - 216, width: 50, height: 20)
        content.addSubview(depthLabel)
        self.depthLabel = depthLabel

        let note = NSTextField(wrappingLabelWithString:
            "Takes a screenshot of your screen exactly as it looks right now, then ripples it like the surface of a pool with drops falling in. Detail and Accuracy trade visual quality for CPU cost — lower them if it looks choppy.")
        note.frame = NSRect(x: 20, y: 44, width: width - 40, height: 60)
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

    @objc private func detailChanged() {
        settings.detail = Int(detailSlider.doubleValue.rounded())
        detailLabel.stringValue = "\(settings.gridSize)\u{00D7}\(settings.gridSize)"
    }

    @objc private func accuracyChanged() {
        settings.accuracy = Int(accuracySlider.doubleValue.rounded())
        accuracyLabel.stringValue = "\(settings.maxModes) modes"
    }

    @objc private func slowMotionChanged() {
        let value = CGFloat(slowMotionSlider.doubleValue)
        settings.slowMotion = value
        slowMotionLabel.stringValue = "\(Int(value * 100))%"
    }

    @objc private func rainfallChanged() {
        let value = CGFloat(rainfallSlider.doubleValue)
        settings.rainfall = value
        rainfallLabel.stringValue = "\(Int(value * 100))%"
    }

    @objc private func depthChanged() {
        let value = CGFloat(depthSlider.doubleValue)
        settings.depth = value
        depthLabel.stringValue = "\(Int(value * 100))%"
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
