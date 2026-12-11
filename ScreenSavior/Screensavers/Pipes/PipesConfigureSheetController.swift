import Cocoa

/// Builds and owns Pipes' "Options…" window, entirely in code: speed, how
/// many pipes grow at once, scene length, joint style and 3D Review. Changes are only
/// written when Save is clicked.
final class PipesConfigureSheetController: NSObject {

    static let shared = PipesConfigureSheetController()

    private var window: NSWindow?
    private var speedSlider: NSSlider!
    private var speedLabel: NSTextField!
    private var countSlider: NSSlider!
    private var countLabel: NSTextField!
    private var durationSlider: NSSlider!
    private var durationLabel: NSTextField!
    private var jointPopup: NSPopUpButton!
    private var reviewCheckbox: NSButton!

    private var onSave: (() -> Void)?
    private let settings = PipesSettings.shared

    func makeWindow(onSave: @escaping () -> Void) -> NSWindow {
        self.onSave = onSave

        if let existing = window {
            return existing
        }

        let width: CGFloat = 380
        let height: CGFloat = 296

        let newWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                                 styleMask: [.titled, .closable],
                                 backing: .buffered,
                                 defer: false)
        newWindow.title = "Pipes Options"
        newWindow.isReleasedWhenClosed = false
        newWindow.center()

        let content = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        newWindow.contentView = content

        let titleLabel = NSTextField(labelWithString: "Pipes Settings")
        titleLabel.font = NSFont.boldSystemFont(ofSize: 15)
        titleLabel.frame = NSRect(x: 20, y: height - 42, width: width - 40, height: 22)
        content.addSubview(titleLabel)

        var y = height - 82

        let speedRange = PipesSettings.speedRange
        (speedSlider, speedLabel) = addSliderRow(to: content, y: &y, width: width, title: "Speed:",
                                                 min: Double(speedRange.lowerBound), max: Double(speedRange.upperBound),
                                                 toolTip: "How fast the pipes grow.")

        let countRange = PipesSettings.pipeCountRange
        (countSlider, countLabel) = addSliderRow(to: content, y: &y, width: width, title: "Pipes at once:",
                                                 min: Double(countRange.lowerBound), max: Double(countRange.upperBound),
                                                 toolTip: "How many pipes grow at the same time.")
        countSlider.numberOfTickMarks = countRange.count
        countSlider.allowsTickMarkValuesOnly = true

        let durationRange = PipesSettings.sceneDurationRange
        (durationSlider, durationLabel) = addSliderRow(to: content, y: &y, width: width, title: "Start over after:",
                                                       min: durationRange.lowerBound, max: durationRange.upperBound,
                                                       toolTip: "How long the pipes grow before the screen fades and starts over.")

        let jointCaption = NSTextField(labelWithString: "Joints:")
        jointCaption.frame = NSRect(x: 20, y: y, width: 120, height: 20)
        content.addSubview(jointCaption)

        jointPopup = NSPopUpButton(frame: NSRect(x: 150, y: y - 4, width: 140, height: 26), pullsDown: false)
        jointPopup.addItems(withTitles: PipesSettings.JointStyle.allCases.map(\.title))
        jointPopup.toolTip = "Rounded elbows, ball joints, or a random mix per pipe."
        content.addSubview(jointPopup)

        y -= 36

        reviewCheckbox = NSButton(checkboxWithTitle: "3D Review", target: nil, action: nil)
        reviewCheckbox.frame = NSRect(x: 20, y: y, width: width - 40, height: 20)
        reviewCheckbox.toolTip = "When the pipes finish, turn the whole structure 270° in 3D before starting over."
        content.addSubview(reviewCheckbox)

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

        load(speed: settings.speed, count: settings.pipeCount, duration: settings.sceneDuration,
             joints: settings.jointStyle, review: settings.review3D)

        self.window = newWindow
        return newWindow
    }

    private func addSliderRow(to content: NSView, y: inout CGFloat, width: CGFloat, title: String,
                              min: Double, max: Double, toolTip: String) -> (NSSlider, NSTextField) {
        let caption = NSTextField(labelWithString: title)
        caption.frame = NSRect(x: 20, y: y, width: 120, height: 20)
        content.addSubview(caption)

        let slider = NSSlider(value: min, minValue: min, maxValue: max, target: self, action: #selector(slidersChanged))
        slider.frame = NSRect(x: 150, y: y - 2, width: width - 230, height: 24)
        slider.toolTip = toolTip
        content.addSubview(slider)

        let label = NSTextField(labelWithString: "")
        label.frame = NSRect(x: width - 72, y: y, width: 60, height: 20)
        content.addSubview(label)

        y -= 36
        return (slider, label)
    }

    private func load(speed: Float, count: Int, duration: Double, joints: PipesSettings.JointStyle, review: Bool) {
        speedSlider.doubleValue = Double(speed)
        countSlider.integerValue = count
        durationSlider.doubleValue = duration
        jointPopup.selectItem(at: joints.rawValue)
        reviewCheckbox.state = review ? .on : .off
        slidersChanged()
    }

    @objc private func slidersChanged() {
        speedLabel.stringValue = String(format: "%.2f×", speedSlider.doubleValue)
        countLabel.stringValue = "\(countSlider.integerValue)"
        durationLabel.stringValue = "\(Int(durationSlider.doubleValue.rounded())) s"
    }

    @objc private func defaultsClicked() {
        load(speed: PipesSettings.defaultSpeed, count: PipesSettings.defaultPipeCount,
             duration: PipesSettings.defaultSceneDuration, joints: PipesSettings.defaultJointStyle,
             review: PipesSettings.defaultReview3D)
    }

    @objc private func saveClicked() {
        settings.speed = Float(speedSlider.doubleValue)
        settings.pipeCount = countSlider.integerValue
        settings.sceneDuration = durationSlider.doubleValue.rounded()
        settings.jointStyle = PipesSettings.JointStyle(rawValue: jointPopup.indexOfSelectedItem) ?? PipesSettings.defaultJointStyle
        settings.review3D = reviewCheckbox.state == .on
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
