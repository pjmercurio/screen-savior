import Cocoa

/// Builds and owns Lattice's "Options…" window, entirely in code, same
/// pattern as the other modules.
final class LatticeConfigureSheetController: NSObject {

    static let shared = LatticeConfigureSheetController()

    private var window: NSWindow?
    private var longitudeSlider: NSSlider!
    private var longitudeLabel: NSTextField!
    private var latitudeSlider: NSSlider!
    private var latitudeLabel: NSTextField!
    private var thicknessSlider: NSSlider!
    private var thicknessLabel: NSTextField!
    private var densitySlider: NSSlider!
    private var densityLabel: NSTextField!
    private var depthSlider: NSSlider!
    private var depthLabel: NSTextField!
    private var fovSlider: NSSlider!
    private var fovLabel: NSTextField!
    private var pathRandomnessSlider: NSSlider!
    private var pathRandomnessLabel: NSTextField!
    private var speedSlider: NSSlider!
    private var speedLabel: NSTextField!
    private var texturePopup: NSPopUpButton!
    private var smoothCheckbox: NSButton!
    private var fogCheckbox: NSButton!

    private var onSave: (() -> Void)?
    private let settings = LatticeSettings.shared

    private let textureNames = ["None (solid color)", "Ind", "Crystal", "Chrome", "Brass", "Shiny", "Ghostly", "Circuit", "Dough"]

    func makeWindow(onSave: @escaping () -> Void) -> NSWindow {
        self.onSave = onSave

        let width: CGFloat = 440
        let height: CGFloat = 520

        let newWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                                  styleMask: [.titled, .closable],
                                  backing: .buffered,
                                  defer: false)
        newWindow.title = "Lattice Options"
        newWindow.isReleasedWhenClosed = false
        newWindow.center()

        let content = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        newWindow.contentView = content

        let titleLabel = NSTextField(labelWithString: "Lattice Settings")
        titleLabel.font = NSFont.boldSystemFont(ofSize: 15)
        titleLabel.frame = NSRect(x: 20, y: height - 42, width: width - 40, height: 22)
        content.addSubview(titleLabel)

        var y = height - 80

        (longitudeSlider, longitudeLabel) = addRow(to: content, y: &y, title: "Longitude:",
                                                    value: Double(settings.longitude), min: 3, max: 32,
                                                    action: #selector(longitudeChanged), format: "%.0f")
        (latitudeSlider, latitudeLabel) = addRow(to: content, y: &y, title: "Latitude:",
                                                  value: Double(settings.latitude), min: 3, max: 32,
                                                  action: #selector(latitudeChanged), format: "%.0f")
        (thicknessSlider, thicknessLabel) = addRow(to: content, y: &y, title: "Thickness:",
                                                    value: Double(settings.thickness), min: 5, max: 200,
                                                    action: #selector(thicknessChanged), format: "%.0f")
        (densitySlider, densityLabel) = addRow(to: content, y: &y, title: "Density:",
                                                value: Double(settings.density), min: 0, max: 100,
                                                action: #selector(densityChanged), format: "%.0f")
        (depthSlider, depthLabel) = addRow(to: content, y: &y, title: "Depth:",
                                            value: Double(settings.depth), min: 2, max: 15,
                                            action: #selector(depthChanged), format: "%.0f")
        (fovSlider, fovLabel) = addRow(to: content, y: &y, title: "Field of View:",
                                        value: Double(settings.fov), min: 30, max: 150,
                                        action: #selector(fovChanged), format: "%.0f")
        (pathRandomnessSlider, pathRandomnessLabel) = addRow(to: content, y: &y, title: "Path Randomness:",
                                                              value: Double(settings.pathRandomness), min: 0, max: 10,
                                                              action: #selector(pathRandomnessChanged), format: "%.0f")
        (speedSlider, speedLabel) = addRow(to: content, y: &y, title: "Speed:",
                                            value: Double(settings.speed), min: 1, max: 50,
                                            action: #selector(speedChanged), format: "%.0f")

        y -= 6
        let textureCaption = NSTextField(labelWithString: "Texture:")
        textureCaption.frame = NSRect(x: 20, y: y, width: 130, height: 20)
        content.addSubview(textureCaption)

        let texturePopup = NSPopUpButton(frame: NSRect(x: 150, y: y - 4, width: width - 220, height: 26))
        texturePopup.addItems(withTitles: textureNames)
        texturePopup.selectItem(at: settings.texture)
        texturePopup.target = self
        texturePopup.action = #selector(textureChanged)
        content.addSubview(texturePopup)
        self.texturePopup = texturePopup
        y -= 36

        let smoothCheckbox = NSButton(checkboxWithTitle: "Smooth Shading", target: self, action: #selector(smoothChanged))
        smoothCheckbox.frame = NSRect(x: 20, y: y, width: width - 40, height: 20)
        smoothCheckbox.state = settings.smooth ? .on : .off
        content.addSubview(smoothCheckbox)
        self.smoothCheckbox = smoothCheckbox
        y -= 26

        let fogCheckbox = NSButton(checkboxWithTitle: "Fog", target: self, action: #selector(fogChanged))
        fogCheckbox.frame = NSRect(x: 20, y: y, width: width - 40, height: 20)
        fogCheckbox.state = settings.fog ? .on : .off
        content.addSubview(fogCheckbox)
        self.fogCheckbox = fogCheckbox

        let note = NSTextField(wrappingLabelWithString: "All settings take effect the next time Lattice starts.")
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

        y -= 32
        return (slider, label)
    }

    @objc private func longitudeChanged() {
        settings.longitude = Int(longitudeSlider.doubleValue.rounded())
        longitudeLabel.stringValue = "\(settings.longitude)"
    }
    @objc private func latitudeChanged() {
        settings.latitude = Int(latitudeSlider.doubleValue.rounded())
        latitudeLabel.stringValue = "\(settings.latitude)"
    }
    @objc private func thicknessChanged() {
        settings.thickness = Int(thicknessSlider.doubleValue.rounded())
        thicknessLabel.stringValue = "\(settings.thickness)"
    }
    @objc private func densityChanged() {
        settings.density = Int(densitySlider.doubleValue.rounded())
        densityLabel.stringValue = "\(settings.density)"
    }
    @objc private func depthChanged() {
        settings.depth = Int(depthSlider.doubleValue.rounded())
        depthLabel.stringValue = "\(settings.depth)"
    }
    @objc private func fovChanged() {
        settings.fov = Int(fovSlider.doubleValue.rounded())
        fovLabel.stringValue = "\(settings.fov)"
    }
    @objc private func pathRandomnessChanged() {
        settings.pathRandomness = Int(pathRandomnessSlider.doubleValue.rounded())
        pathRandomnessLabel.stringValue = "\(settings.pathRandomness)"
    }
    @objc private func speedChanged() {
        settings.speed = Int(speedSlider.doubleValue.rounded())
        speedLabel.stringValue = "\(settings.speed)"
    }
    @objc private func textureChanged() {
        settings.texture = texturePopup.indexOfSelectedItem
    }
    @objc private func smoothChanged() {
        settings.smooth = (smoothCheckbox.state == .on)
    }
    @objc private func fogChanged() {
        settings.fog = (fogCheckbox.state == .on)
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
