import Cocoa

/// Builds and owns Fenêtres Volantes' "Options…" window, entirely in code,
/// with the original configure sheet's controls, ranges and tooltips.
/// Changes are only written when Save is clicked.
final class FenetresVolantesConfigureSheetController: NSObject {

    static let shared = FenetresVolantesConfigureSheetController()

    private var window: NSWindow?
    private var windowsSlider: NSSlider!
    private var windowsLabel: NSTextField!
    private var velocitySlider: NSSlider!
    private var velocityLabel: NSTextField!
    private var startDelaySlider: NSSlider!
    private var startDelayLabel: NSTextField!
    private var backDelaySlider: NSSlider!
    private var backDelayLabel: NSTextField!
    private var gradientCheckbox: NSButton!
    private var backgroundFliesCheckbox: NSButton!
    private var realisticReflectionCheckbox: NSButton!

    private var onSave: (() -> Void)?
    private let settings = FenetresVolantesSettings.shared

    func makeWindow(onSave: @escaping () -> Void) -> NSWindow {
        self.onSave = onSave

        if let existing = window {
            return existing
        }

        let width: CGFloat = 420
        let height: CGFloat = 380

        let newWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                                  styleMask: [.titled, .closable],
                                  backing: .buffered,
                                  defer: false)
        newWindow.title = "Fenêtres Volantes Options"
        newWindow.isReleasedWhenClosed = false
        newWindow.center()

        let content = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        newWindow.contentView = content

        let titleLabel = NSTextField(labelWithString: "Fenêtres Volantes Settings")
        titleLabel.font = NSFont.boldSystemFont(ofSize: 15)
        titleLabel.frame = NSRect(x: 20, y: height - 42, width: width - 40, height: 22)
        content.addSubview(titleLabel)

        var y = height - 82

        let windowsRange = FenetresVolantesSettings.windowsRange
        (windowsSlider, windowsLabel) = addRow(to: content, y: &y, title: "Number of windows:",
                                               min: Double(windowsRange.lowerBound), max: Double(windowsRange.upperBound),
                                               ticks: windowsRange.count, action: #selector(windowsChanged),
                                               toolTip: "Maximum number of windows flying in screen saver.")
        let velocityRange = FenetresVolantesSettings.velocityRange
        (velocitySlider, velocityLabel) = addRow(to: content, y: &y, title: "Velocity:",
                                                 min: Double(velocityRange.lowerBound), max: Double(velocityRange.upperBound),
                                                 ticks: velocityRange.count, action: #selector(velocityChanged),
                                                 toolTip: "How fast the windows fly (slow … fast).")
        (startDelaySlider, startDelayLabel) = addRow(to: content, y: &y, title: "Start delay:",
                                                     min: FenetresVolantesSettings.startDelayRange.lowerBound,
                                                     max: FenetresVolantesSettings.startDelayRange.upperBound,
                                                     ticks: 0, action: #selector(startDelayChanged),
                                                     toolTip: "How long the screen takes to pull back into the scene.")
        (backDelaySlider, backDelayLabel) = addRow(to: content, y: &y, title: "Back delay:",
                                                   min: FenetresVolantesSettings.backDelayRange.lowerBound,
                                                   max: FenetresVolantesSettings.backDelayRange.upperBound,
                                                   ticks: 0, action: #selector(backDelayChanged),
                                                   toolTip: "How long everything takes to fly back into place on wake.")

        y -= 4
        gradientCheckbox = addCheckbox(to: content, y: &y, title: "Display gradient",
                                       toolTip: "Display a gray-to-black gradient in background screen.")
        backgroundFliesCheckbox = addCheckbox(to: content, y: &y, title: "Allow background pictures to fly",
                                              toolTip: "Make fly desktop picture (instead of shrinking it and placing it at center of screen).")
        realisticReflectionCheckbox = addCheckbox(to: content, y: &y, title: "Realistic reflection",
                                                  toolTip: "Reflections drawn under the floor, darkening with depth.")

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

        load(windows: settings.windowsNumber, velocity: settings.velocity, startDelay: settings.startDelay,
             backDelay: settings.backDelay, gradient: settings.displayGradient,
             backgroundFlies: settings.backgroundFlies, realisticReflection: settings.realisticReflection)

        self.window = newWindow
        return newWindow
    }

    private func addRow(to content: NSView, y: inout CGFloat, title: String, min: Double, max: Double,
                        ticks: Int, action: Selector, toolTip: String) -> (NSSlider, NSTextField) {
        let width = content.frame.width

        let caption = NSTextField(labelWithString: title)
        caption.frame = NSRect(x: 20, y: y, width: 140, height: 20)
        content.addSubview(caption)

        let slider = NSSlider(value: min, minValue: min, maxValue: max, target: self, action: action)
        slider.frame = NSRect(x: 160, y: y - 2, width: width - 240, height: 24)
        slider.toolTip = toolTip
        if ticks > 0 {
            slider.numberOfTickMarks = ticks
            slider.allowsTickMarkValuesOnly = true
        }
        content.addSubview(slider)

        let label = NSTextField(labelWithString: "")
        label.frame = NSRect(x: width - 72, y: y, width: 56, height: 20)
        content.addSubview(label)

        y -= 34
        return (slider, label)
    }

    private func addCheckbox(to content: NSView, y: inout CGFloat, title: String, toolTip: String) -> NSButton {
        let checkbox = NSButton(checkboxWithTitle: title, target: nil, action: nil)
        checkbox.frame = NSRect(x: 20, y: y, width: content.frame.width - 40, height: 20)
        checkbox.toolTip = toolTip
        content.addSubview(checkbox)
        y -= 28
        return checkbox
    }

    private func load(windows: Int, velocity: Int, startDelay: Double, backDelay: Double,
                      gradient: Bool, backgroundFlies: Bool, realisticReflection: Bool) {
        windowsSlider.integerValue = windows
        velocitySlider.integerValue = velocity
        startDelaySlider.doubleValue = startDelay
        backDelaySlider.doubleValue = backDelay
        gradientCheckbox.state = gradient ? .on : .off
        backgroundFliesCheckbox.state = backgroundFlies ? .on : .off
        realisticReflectionCheckbox.state = realisticReflection ? .on : .off
        windowsChanged(); velocityChanged(); startDelayChanged(); backDelayChanged()
    }

    @objc private func windowsChanged() { windowsLabel.stringValue = "\(windowsSlider.integerValue)" }
    @objc private func velocityChanged() { velocityLabel.stringValue = "\(velocitySlider.integerValue)" }
    @objc private func startDelayChanged() { startDelayLabel.stringValue = String(format: "%.1f s", startDelaySlider.doubleValue) }
    @objc private func backDelayChanged() { backDelayLabel.stringValue = String(format: "%.2f s", backDelaySlider.doubleValue) }

    @objc private func defaultsClicked() {
        let d = FenetresVolantesSettings.defaultValues
        func value<T>(_ suffix: String) -> T { d["fenetresVolantes." + suffix] as! T }
        load(windows: value("windowsNumber"), velocity: value("velocity"), startDelay: value("startDelay"),
             backDelay: value("backDelay"), gradient: value("displayGradient"),
             backgroundFlies: value("backgroundFlies"), realisticReflection: value("realisticReflection"))
    }

    @objc private func saveClicked() {
        settings.windowsNumber = windowsSlider.integerValue
        settings.velocity = velocitySlider.integerValue
        settings.startDelay = startDelaySlider.doubleValue
        settings.backDelay = backDelaySlider.doubleValue
        settings.displayGradient = gradientCheckbox.state == .on
        settings.backgroundFlies = backgroundFliesCheckbox.state == .on
        settings.realisticReflection = realisticReflectionCheckbox.state == .on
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
