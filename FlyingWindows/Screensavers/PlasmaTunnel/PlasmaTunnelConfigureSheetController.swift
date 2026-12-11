import Cocoa
import simd

/// Builds and owns Plasma Tunnel's "Options…" window, entirely in code,
/// laid out after the original's own configure sheet: Wall Color, Fog
/// Color, a Near…Far Fog Start slider, Randomize Settings (which disables
/// the other three, as it did in the original) and Default Settings.
/// Changes are only written when Save is clicked.
final class PlasmaTunnelConfigureSheetController: NSObject {

    static let shared = PlasmaTunnelConfigureSheetController()

    private var window: NSWindow?
    private var wallColorWell: NSColorWell!
    private var fogColorWell: NSColorWell!
    private var fogStartSlider: NSSlider!
    private var randomizeCheckbox: NSButton!
    private var speedSlider: NSSlider!
    private var speedLabel: NSTextField!

    private var onSave: (() -> Void)?
    private let settings = PlasmaTunnelSettings.shared

    /// Returns the existing window if Options is already open, otherwise
    /// builds a new one.
    func makeWindow(onSave: @escaping () -> Void) -> NSWindow {
        self.onSave = onSave

        if let existing = window {
            return existing
        }

        let width: CGFloat = 360
        let height: CGFloat = 306

        let newWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                                  styleMask: [.titled, .closable],
                                  backing: .buffered,
                                  defer: false)
        newWindow.title = "Plasma Tunnel Options"
        newWindow.isReleasedWhenClosed = false
        newWindow.center()

        let content = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        newWindow.contentView = content

        let titleLabel = NSTextField(labelWithString: "Tunnel Settings")
        titleLabel.font = NSFont.boldSystemFont(ofSize: 15)
        titleLabel.frame = NSRect(x: 20, y: height - 42, width: width - 40, height: 22)
        content.addSubview(titleLabel)

        var y = height - 82

        wallColorWell = addColorRow(to: content, y: &y, title: "Wall Color:",
                                    toolTip: "Customize the color of the tunnel wall.")
        fogColorWell = addColorRow(to: content, y: &y, title: "Fog Color:",
                                   toolTip: "Customize the color of the fog.")

        let fogCaption = NSTextField(labelWithString: "Fog Start:")
        fogCaption.frame = NSRect(x: 20, y: y, width: 100, height: 20)
        content.addSubview(fogCaption)

        let range = PlasmaTunnelSettings.fogStartRange
        fogStartSlider = NSSlider(value: Double(range.lowerBound), minValue: Double(range.lowerBound),
                                  maxValue: Double(range.upperBound), target: nil, action: nil)
        fogStartSlider.frame = NSRect(x: 160, y: y - 2, width: width - 230, height: 24)
        fogStartSlider.toolTip = "Customize where the fog begins."
        content.addSubview(fogStartSlider)

        let nearLabel = NSTextField(labelWithString: "Near")
        nearLabel.font = NSFont.systemFont(ofSize: 10)
        nearLabel.textColor = .secondaryLabelColor
        nearLabel.frame = NSRect(x: 128, y: y + 1, width: 30, height: 16)
        content.addSubview(nearLabel)

        let farLabel = NSTextField(labelWithString: "Far")
        farLabel.font = NSFont.systemFont(ofSize: 10)
        farLabel.textColor = .secondaryLabelColor
        farLabel.frame = NSRect(x: width - 64, y: y + 1, width: 30, height: 16)
        content.addSubview(farLabel)

        y -= 36

        let speedCaption = NSTextField(labelWithString: "Speed:")
        speedCaption.frame = NSRect(x: 20, y: y, width: 100, height: 20)
        content.addSubview(speedCaption)

        let speedRange = PlasmaTunnelSettings.speedRange
        speedSlider = NSSlider(value: Double(PlasmaTunnelSettings.defaultSpeed), minValue: Double(speedRange.lowerBound),
                               maxValue: Double(speedRange.upperBound), target: self, action: #selector(speedChanged))
        speedSlider.frame = NSRect(x: 160, y: y - 2, width: width - 230, height: 24)
        speedSlider.toolTip = "How fast the tunnel flies by. 1× is the original speed."
        content.addSubview(speedSlider)

        speedLabel = NSTextField(labelWithString: "")
        speedLabel.frame = NSRect(x: width - 64, y: y, width: 50, height: 20)
        content.addSubview(speedLabel)

        y -= 40

        randomizeCheckbox = NSButton(checkboxWithTitle: "Randomize Settings", target: self, action: #selector(randomizeChanged))
        randomizeCheckbox.frame = NSRect(x: 20, y: y, width: width - 40, height: 20)
        randomizeCheckbox.toolTip = "Get a random tunnel appearance as time passes by."
        content.addSubview(randomizeCheckbox)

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

        load(wallColor: settings.wallColor, fogColor: settings.fogColor,
             fogStart: settings.fogStart, randomize: settings.randomize, speed: settings.speed)

        self.window = newWindow
        return newWindow
    }

    private func addColorRow(to content: NSView, y: inout CGFloat, title: String, toolTip: String) -> NSColorWell {
        let caption = NSTextField(labelWithString: title)
        caption.frame = NSRect(x: 20, y: y, width: 100, height: 20)
        content.addSubview(caption)

        let well = NSColorWell()
        well.frame = NSRect(x: 160, y: y - 2, width: 44, height: 24)
        well.toolTip = toolTip
        content.addSubview(well)

        y -= 36
        return well
    }

    /// Puts values into the controls without saving them.
    private func load(wallColor: SIMD3<Float>, fogColor: SIMD3<Float>, fogStart: Float, randomize: Bool, speed: Float) {
        wallColorWell.color = Self.nsColor(wallColor)
        fogColorWell.color = Self.nsColor(fogColor)
        fogStartSlider.doubleValue = Double(fogStart)
        randomizeCheckbox.state = randomize ? .on : .off
        speedSlider.doubleValue = Double(speed)
        speedChanged()
        updateEnabledState()
    }

    @objc private func speedChanged() {
        speedLabel.stringValue = String(format: "%.2f×", speedSlider.doubleValue)
    }

    private func updateEnabledState() {
        let manual = randomizeCheckbox.state == .off
        wallColorWell.isEnabled = manual
        fogColorWell.isEnabled = manual
        fogStartSlider.isEnabled = manual
        if !manual {
            wallColorWell.deactivate()
            fogColorWell.deactivate()
        }
    }

    @objc private func randomizeChanged() {
        updateEnabledState()
    }

    @objc private func defaultsClicked() {
        load(wallColor: PlasmaTunnelSettings.defaultWallColor, fogColor: PlasmaTunnelSettings.defaultFogColor,
             fogStart: PlasmaTunnelSettings.defaultFogStart, randomize: false,
             speed: PlasmaTunnelSettings.defaultSpeed)
    }

    @objc private func saveClicked() {
        settings.wallColor = Self.simdColor(wallColorWell.color)
        settings.fogColor = Self.simdColor(fogColorWell.color)
        settings.fogStart = Float(fogStartSlider.doubleValue)
        settings.randomize = randomizeCheckbox.state == .on
        settings.speed = Float(speedSlider.doubleValue)
        onSave?()
        dismiss()
    }

    @objc private func cancelClicked() {
        dismiss()
    }

    private func dismiss() {
        wallColorWell.deactivate()
        fogColorWell.deactivate()
        window?.orderOut(nil)
        window = nil
    }

    private static func nsColor(_ c: SIMD3<Float>) -> NSColor {
        NSColor(deviceRed: CGFloat(c.x), green: CGFloat(c.y), blue: CGFloat(c.z), alpha: 1)
    }

    /// The renderer uses these as raw device RGB, like the original did.
    private static func simdColor(_ color: NSColor) -> SIMD3<Float> {
        let c = color.usingColorSpace(.deviceRGB) ?? color
        return SIMD3<Float>(Float(c.redComponent), Float(c.greenComponent), Float(c.blueComponent))
    }
}
