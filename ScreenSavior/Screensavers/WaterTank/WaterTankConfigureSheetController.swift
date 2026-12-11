import Cocoa

/// Builds and owns Water Tank's "Options…" window, entirely in code: fill
/// level, fill time, how many fish swim in and which, caustics and tint. Changes
/// are only written when Save is clicked.
final class WaterTankConfigureSheetController: NSObject {

    static let shared = WaterTankConfigureSheetController()

    private var window: NSWindow?
    private var levelSlider: NSSlider!
    private var levelLabel: NSTextField!
    private var fillSlider: NSSlider!
    private var fillLabel: NSTextField!
    private var causticsSlider: NSSlider!
    private var causticsLabel: NSTextField!
    private var tintSlider: NSSlider!
    private var tintLabel: NSTextField!
    private var fishSlider: NSSlider!
    private var fishLabel: NSTextField!
    private var fishSourcePopup: NSPopUpButton!
    /// The pop-up's choices, in order: (setting value, title).
    private var fishSources: [(value: String, title: String)] = []

    private var onSave: (() -> Void)?
    private let settings = WaterTankSettings.shared

    func makeWindow(onSave: @escaping () -> Void) -> NSWindow {
        self.onSave = onSave

        if let existing = window {
            return existing
        }

        let width: CGFloat = 380
        let height: CGFloat = 378

        let newWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                                 styleMask: [.titled, .closable],
                                 backing: .buffered,
                                 defer: false)
        newWindow.title = "Water Tank Options"
        newWindow.isReleasedWhenClosed = false
        newWindow.center()

        let content = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        newWindow.contentView = content

        let titleLabel = NSTextField(labelWithString: "Water Tank Settings")
        titleLabel.font = NSFont.boldSystemFont(ofSize: 15)
        titleLabel.frame = NSRect(x: 20, y: height - 42, width: width - 40, height: 22)
        content.addSubview(titleLabel)

        var y = height - 82

        let levelRange = WaterTankSettings.fillLevelRange
        (levelSlider, levelLabel) = addSliderRow(to: content, y: &y, width: width, title: "Fill level:",
                                                 min: Double(levelRange.lowerBound), max: Double(levelRange.upperBound),
                                                 toolTip: "How far up the screen the water rises before the tap shuts off.")
        let fillRange = WaterTankSettings.fillTimeRange
        (fillSlider, fillLabel) = addSliderRow(to: content, y: &y, width: width, title: "Time to fill:",
                                               min: Double(fillRange.lowerBound), max: Double(fillRange.upperBound),
                                               toolTip: "How long the stream would take to fill the whole screen; a lower fill level finishes sooner.")
        let fishRange = WaterTankSettings.fishCountRange
        (fishSlider, fishLabel) = addSliderRow(to: content, y: &y, width: width, title: "Fish:",
                                               min: Double(fishRange.lowerBound), max: Double(fishRange.upperBound),
                                               toolTip: "How many fish swim in once the tank is full.")
        fishSourcePopup = addFishSourceRow(to: content, y: &y, width: width)
        let causticsRange = WaterTankSettings.causticsRange
        (causticsSlider, causticsLabel) = addSliderRow(to: content, y: &y, width: width, title: "Caustics:",
                                                       min: Double(causticsRange.lowerBound), max: Double(causticsRange.upperBound),
                                                       toolTip: "How strongly rippling light plays over the screen underwater.")
        let tintRange = WaterTankSettings.tintRange
        (tintSlider, tintLabel) = addSliderRow(to: content, y: &y, width: width, title: "Water tint:",
                                               min: Double(tintRange.lowerBound), max: Double(tintRange.upperBound),
                                               toolTip: "0% is perfectly clear water; higher gives it a blue-green cast.")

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

        fishSourcePopup.selectItem(at: fishSources.firstIndex(where: { $0.value == settings.fishSource }) ?? 0)
        load(fillLevel: settings.fillLevel, fillTime: settings.fillTime, fish: settings.fishCount, caustics: settings.caustics, tint: settings.tint)

        self.window = newWindow
        return newWindow
    }

    private func addSliderRow(to content: NSView, y: inout CGFloat, width: CGFloat, title: String,
                              min: Double, max: Double, toolTip: String) -> (NSSlider, NSTextField) {
        let caption = NSTextField(labelWithString: title)
        caption.frame = NSRect(x: 20, y: y, width: 128, height: 20)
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

    /// "Fish type:" pop-up, plus a button that opens the folder for the user's own models.
    private func addFishSourceRow(to content: NSView, y: inout CGFloat, width: CGFloat) -> NSPopUpButton {
        fishSources = [(WaterTankSettings.FishSource.all, "All Fish"),
                       (WaterTankSettings.FishSource.builtIn, "Built-in Fish"),
                       (WaterTankSettings.FishSource.custom, "My Fish (from folder)")]
            + WaterTankFishSources.extra.map { ($0.name, $0.name) }

        let caption = NSTextField(labelWithString: "Fish type:")
        caption.frame = NSRect(x: 20, y: y, width: 128, height: 20)
        content.addSubview(caption)

        let popup = NSPopUpButton(frame: NSRect(x: 148, y: y - 4, width: width - 168, height: 26), pullsDown: false)
        popup.addItems(withTitles: fishSources.map(\.title))
        popup.toolTip = "Which fish swim in. \"My Fish\" uses the models in your fish folder; "
            + "if it's empty (or a choice has no fish), the built-in fish swim instead."
        content.addSubview(popup)
        y -= 32

        let folderButton = NSButton(title: "Show Fish Folder", target: self, action: #selector(showFishFolder))
        folderButton.bezelStyle = .rounded
        folderButton.frame = NSRect(x: 144, y: y - 4, width: 150, height: 28)
        folderButton.toolTip = "Opens the folder for your own fish models: .usdz or .obj files, facing +x (or +z). "
            + "Add \"[size 2]\" or \"[speed 0.5]\" to a file's name to change how big or fast it is."
        content.addSubview(folderButton)
        y -= 40
        return popup
    }

    @objc private func showFishFolder() {
        let folder = WaterTankFishSources.customFolder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        NSWorkspace.shared.activateFileViewerSelecting([folder])
    }

    private func load(fillLevel: Float, fillTime: Float, fish: Int, caustics: Float, tint: Float) {
        levelSlider.doubleValue = Double(fillLevel)
        fillSlider.doubleValue = Double(fillTime)
        fishSlider.doubleValue = Double(fish)
        causticsSlider.doubleValue = Double(caustics)
        tintSlider.doubleValue = Double(tint)
        slidersChanged()
    }

    @objc private func slidersChanged() {
        levelLabel.stringValue = "\(Int((levelSlider.doubleValue * 100).rounded()))%"
        let seconds = Int(fillSlider.doubleValue.rounded())
        fillLabel.stringValue = seconds >= 60 ? String(format: "%d:%02d", seconds / 60, seconds % 60) : "\(seconds) s"
        fishLabel.stringValue = "\(Int(fishSlider.doubleValue.rounded()))"
        causticsLabel.stringValue = String(format: "%.2f×", causticsSlider.doubleValue)
        tintLabel.stringValue = "\(Int((tintSlider.doubleValue * 100).rounded()))%"
    }

    @objc private func defaultsClicked() {
        fishSourcePopup.selectItem(at: 0)
        load(fillLevel: WaterTankSettings.defaultFillLevel, fillTime: WaterTankSettings.defaultFillTime, fish: WaterTankSettings.defaultFishCount,
             caustics: WaterTankSettings.defaultCaustics, tint: WaterTankSettings.defaultTint)
    }

    @objc private func saveClicked() {
        settings.fillLevel = Float(levelSlider.doubleValue)
        settings.fillTime = Float(fillSlider.doubleValue)
        settings.caustics = Float(causticsSlider.doubleValue)
        settings.tint = Float(tintSlider.doubleValue)
        settings.fishCount = Int(fishSlider.doubleValue.rounded())
        let choice = fishSourcePopup.indexOfSelectedItem
        if fishSources.indices.contains(choice) { settings.fishSource = fishSources[choice].value }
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
