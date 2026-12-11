import Cocoa

/// Builds and owns Bulge's "Options…" window, entirely in code (no .xib) —
/// same approach as `PhotoTowerConfigureSheetController`.
final class BulgeConfigureSheetController: NSObject {

    static let shared = BulgeConfigureSheetController()

    private var window: NSWindow?
    private var bulgeSizeSlider: NSSlider!
    private var bulgeSizeLabel: NSTextField!
    private var bulgeAmountSlider: NSSlider!
    private var bulgeAmountLabel: NSTextField!
    private var speedSlider: NSSlider!
    private var speedLabel: NSTextField!

    private var onSave: (() -> Void)?
    private let settings = BulgeSettings.shared

    func makeWindow(onSave: @escaping () -> Void) -> NSWindow {
        self.onSave = onSave

        let width: CGFloat = 420
        let height: CGFloat = 300

        let newWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                                  styleMask: [.titled, .closable],
                                  backing: .buffered,
                                  defer: false)
        newWindow.title = "Bulge Options"
        newWindow.isReleasedWhenClosed = false
        newWindow.center()

        let content = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        newWindow.contentView = content

        let titleLabel = NSTextField(labelWithString: "Bulge Settings")
        titleLabel.font = NSFont.boldSystemFont(ofSize: 15)
        titleLabel.frame = NSRect(x: 20, y: height - 42, width: width - 40, height: 22)
        content.addSubview(titleLabel)

        // Bulge size
        let sizeCaption = NSTextField(labelWithString: "Bulge size:")
        sizeCaption.frame = NSRect(x: 20, y: height - 80, width: 150, height: 20)
        content.addSubview(sizeCaption)

        let bulgeSizeSlider = NSSlider(value: Double(settings.bulgeSize), minValue: 40, maxValue: 320,
                                        target: self, action: #selector(bulgeSizeChanged))
        bulgeSizeSlider.frame = NSRect(x: 170, y: height - 82, width: 170, height: 24)
        content.addSubview(bulgeSizeSlider)
        self.bulgeSizeSlider = bulgeSizeSlider

        let bulgeSizeLabel = NSTextField(labelWithString: "\(Int(settings.bulgeSize))pt")
        bulgeSizeLabel.frame = NSRect(x: 348, y: height - 80, width: 50, height: 20)
        content.addSubview(bulgeSizeLabel)
        self.bulgeSizeLabel = bulgeSizeLabel

        // Bulge amount
        let amountCaption = NSTextField(labelWithString: "Bulge amount:")
        amountCaption.frame = NSRect(x: 20, y: height - 118, width: 150, height: 20)
        content.addSubview(amountCaption)

        let bulgeAmountSlider = NSSlider(value: Double(settings.bulgeAmount), minValue: 0.1, maxValue: 1.0,
                                          target: self, action: #selector(bulgeAmountChanged))
        bulgeAmountSlider.frame = NSRect(x: 170, y: height - 120, width: 170, height: 24)
        content.addSubview(bulgeAmountSlider)
        self.bulgeAmountSlider = bulgeAmountSlider

        let bulgeAmountLabel = NSTextField(labelWithString: String(format: "%.0f%%", settings.bulgeAmount * 100))
        bulgeAmountLabel.frame = NSRect(x: 348, y: height - 118, width: 50, height: 20)
        content.addSubview(bulgeAmountLabel)
        self.bulgeAmountLabel = bulgeAmountLabel

        // Speed
        let speedCaption = NSTextField(labelWithString: "Speed:")
        speedCaption.frame = NSRect(x: 20, y: height - 156, width: 150, height: 20)
        content.addSubview(speedCaption)

        let speedSlider = NSSlider(value: Double(settings.speedMultiplier), minValue: 0.25, maxValue: 2.5,
                                    target: self, action: #selector(speedChanged))
        speedSlider.frame = NSRect(x: 170, y: height - 158, width: 170, height: 24)
        content.addSubview(speedSlider)
        self.speedSlider = speedSlider

        let speedLabel = NSTextField(labelWithString: String(format: "%.2f\u{00D7}", settings.speedMultiplier))
        speedLabel.frame = NSRect(x: 348, y: height - 156, width: 44, height: 20)
        content.addSubview(speedLabel)
        self.speedLabel = speedLabel

        let note = NSTextField(wrappingLabelWithString:
            "Takes a screenshot of your screen exactly as it looks right now, then bounces a lens-like bulge across it, as if a ball were rolling underneath.")
        note.frame = NSRect(x: 20, y: 44, width: width - 40, height: 50)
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

    @objc private func bulgeSizeChanged() {
        let value = CGFloat(bulgeSizeSlider.doubleValue)
        settings.bulgeSize = value
        bulgeSizeLabel.stringValue = "\(Int(value))pt"
    }

    @objc private func bulgeAmountChanged() {
        let value = CGFloat(bulgeAmountSlider.doubleValue)
        settings.bulgeAmount = value
        bulgeAmountLabel.stringValue = String(format: "%.0f%%", value * 100)
    }

    @objc private func speedChanged() {
        let value = CGFloat(speedSlider.doubleValue)
        settings.speedMultiplier = value
        speedLabel.stringValue = String(format: "%.2f\u{00D7}", value)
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
