import Cocoa

/// Builds and owns Lotsa Glass' "Options…" window, entirely in code, with
/// the original configure sheet's controls: Quality (Low…High), Rate of
/// change (Languid…Hyperactive) and the Clock pop-up. Changes are only
/// written when Save is clicked.
final class LotsaGlassConfigureSheetController: NSObject {

    static let shared = LotsaGlassConfigureSheetController()

    private var window: NSWindow?
    private var qualitySlider: NSSlider!
    private var rateSlider: NSSlider!
    private var clockPopUp: NSPopUpButton!

    private var onSave: (() -> Void)?
    private let settings = LotsaGlassSettings.shared

    func makeWindow(onSave: @escaping () -> Void) -> NSWindow {
        self.onSave = onSave

        if let existing = window {
            return existing
        }

        let width: CGFloat = 400
        let height: CGFloat = 250

        let newWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                                 styleMask: [.titled, .closable],
                                 backing: .buffered,
                                 defer: false)
        newWindow.title = "Lotsa Glass Options"
        newWindow.isReleasedWhenClosed = false
        newWindow.center()

        let content = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        newWindow.contentView = content

        let titleLabel = NSTextField(labelWithString: "Lotsa Glass Settings")
        titleLabel.font = NSFont.boldSystemFont(ofSize: 15)
        titleLabel.frame = NSRect(x: 20, y: height - 42, width: width - 40, height: 22)
        content.addSubview(titleLabel)

        var y = height - 86
        let range = LotsaGlassSettings.qualityRange
        qualitySlider = addSliderRow(to: content, y: &y, title: "Quality:",
                                     min: Double(range.lowerBound), max: Double(range.upperBound),
                                     ticks: range.count, ticksOnly: true, minLabel: "Low", maxLabel: "High",
                                     toolTip: "How finely the glass is tessellated (smoother shapes cost more GPU time).")
        rateSlider = addSliderRow(to: content, y: &y, title: "Rate of change:",
                                  min: LotsaGlassSettings.rateRange.lowerBound, max: LotsaGlassSettings.rateRange.upperBound,
                                  ticks: 11, ticksOnly: false, minLabel: "Languid", maxLabel: "Hyperactive",
                                  toolTip: "How often the glass morphs into a new shape.")

        let clockCaption = NSTextField(labelWithString: "Clock:")
        clockCaption.frame = NSRect(x: 20, y: y, width: 120, height: 20)
        content.addSubview(clockCaption)
        clockPopUp = NSPopUpButton(frame: NSRect(x: 136, y: y - 4, width: 150, height: 26), pullsDown: false)
        clockPopUp.addItems(withTitles: LotsaGlassSettings.ClockSize.allCases.map(\.title))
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

        load(quality: settings.quality, rate: settings.rate, clockSize: settings.clockSize)

        self.window = newWindow
        return newWindow
    }

    private func addSliderRow(to content: NSView, y: inout CGFloat, title: String, min: Double, max: Double,
                              ticks: Int, ticksOnly: Bool, minLabel: String, maxLabel: String,
                              toolTip: String) -> NSSlider {
        let width = content.frame.width

        let caption = NSTextField(labelWithString: title)
        caption.frame = NSRect(x: 20, y: y, width: 120, height: 20)
        content.addSubview(caption)

        let slider = NSSlider(value: min, minValue: min, maxValue: max, target: nil, action: nil)
        slider.frame = NSRect(x: 136, y: y - 2, width: width - 156, height: 24)
        slider.numberOfTickMarks = ticks
        slider.allowsTickMarkValuesOnly = ticksOnly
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

    private func load(quality: Int, rate: Double, clockSize: LotsaGlassSettings.ClockSize) {
        qualitySlider.integerValue = quality
        rateSlider.doubleValue = rate
        clockPopUp.selectItem(at: clockSize.rawValue)
    }

    @objc private func defaultsClicked() {
        load(quality: LotsaGlassSettings.defaultQuality, rate: LotsaGlassSettings.defaultRate,
             clockSize: LotsaGlassSettings.defaultClockSize)
    }

    @objc private func saveClicked() {
        settings.quality = qualitySlider.integerValue
        settings.rate = rateSlider.doubleValue
        settings.clockSize = LotsaGlassSettings.ClockSize(rawValue: clockPopUp.indexOfSelectedItem) ?? .none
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
