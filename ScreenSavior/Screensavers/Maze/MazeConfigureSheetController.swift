import Cocoa

/// Builds and owns Maze's "Options…" window, entirely in code: wall style,
/// maze size, walking speed and whether items appear. Changes are only
/// written when Save is clicked.
final class MazeConfigureSheetController: NSObject {

    static let shared = MazeConfigureSheetController()

    private typealias Settings = MazeSettings

    private var window: NSWindow?
    private var wallPopup: NSPopUpButton!
    private var sizeSlider: NSSlider!
    private var sizeLabel: NSTextField!
    private var speedSlider: NSSlider!
    private var speedLabel: NSTextField!
    private var itemsCheckbox: NSButton!

    private var onSave: (() -> Void)?
    private let settings = MazeSettings.shared

    func makeWindow(onSave: @escaping () -> Void) -> NSWindow {
        self.onSave = onSave
        if let existing = window { return existing }

        let width: CGFloat = 400
        let height: CGFloat = 262

        let newWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                                 styleMask: [.titled, .closable], backing: .buffered, defer: false)
        newWindow.title = "Maze Options"
        newWindow.isReleasedWhenClosed = false
        newWindow.center()

        let content = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        newWindow.contentView = content

        let titleLabel = NSTextField(labelWithString: "Maze")
        titleLabel.font = NSFont.boldSystemFont(ofSize: 15)
        titleLabel.frame = NSRect(x: 20, y: height - 42, width: width - 40, height: 22)
        content.addSubview(titleLabel)

        let controlX: CGFloat = 120
        var y = height - 82

        addCaption("Walls:", to: content, y: y)
        wallPopup = NSPopUpButton(frame: NSRect(x: controlX - 3, y: y - 3, width: 140, height: 26), pullsDown: false)
        for style in Settings.WallStyle.allCases {
            wallPopup.addItem(withTitle: style.title)
            wallPopup.lastItem?.representedObject = style.rawValue
        }
        wallPopup.toolTip = "What the maze is built of."
        content.addSubview(wallPopup)

        y -= 38
        addCaption("Maze Size:", to: content, y: y)
        sizeSlider = NSSlider(value: Settings.defaultSize, minValue: Settings.sizeRange.lowerBound,
                              maxValue: Settings.sizeRange.upperBound, target: self, action: #selector(slidersChanged))
        sizeSlider.frame = NSRect(x: controlX, y: y - 2, width: 190, height: 24)
        sizeSlider.toolTip = "Cells along each side. Bigger mazes take longer to solve."
        content.addSubview(sizeSlider)
        sizeLabel = NSTextField(labelWithString: "")
        sizeLabel.frame = NSRect(x: controlX + 200, y: y, width: 70, height: 20)
        content.addSubview(sizeLabel)

        y -= 36
        addCaption("Speed:", to: content, y: y)
        speedSlider = NSSlider(value: Settings.defaultSpeed, minValue: Settings.speedRange.lowerBound,
                               maxValue: Settings.speedRange.upperBound, target: self, action: #selector(slidersChanged))
        speedSlider.frame = NSRect(x: controlX, y: y - 2, width: 190, height: 24)
        speedSlider.toolTip = "How fast you walk and turn."
        content.addSubview(speedSlider)
        speedLabel = NSTextField(labelWithString: "")
        speedLabel.frame = NSRect(x: controlX + 200, y: y, width: 70, height: 20)
        content.addSubview(speedLabel)

        y -= 38
        itemsCheckbox = NSButton(checkboxWithTitle: "Items along the way", target: nil, action: nil)
        itemsCheckbox.frame = NSRect(x: controlX, y: y, width: width - controlX - 20, height: 20)
        itemsCheckbox.toolTip = "Spinning items in the corridors: walking through a purple one turns the world "
            + "upside down (or back), a glowing blue one speeds you up for a few seconds."
        content.addSubview(itemsCheckbox)

        let defaultsButton = NSButton(title: "Restore Defaults", target: self, action: #selector(defaultsClicked))
        defaultsButton.frame = NSRect(x: 14, y: 12, width: 140, height: 28)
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

        load(wallStyle: settings.wallStyle, size: Double(settings.size), speed: settings.speed,
             showsItems: settings.showsItems)

        window = newWindow
        return newWindow
    }

    private func addCaption(_ text: String, to content: NSView, y: CGFloat) {
        let caption = NSTextField(labelWithString: text)
        caption.frame = NSRect(x: 20, y: y, width: 95, height: 20)
        content.addSubview(caption)
    }

    private func load(wallStyle: Settings.WallStyle, size: Double, speed: Double, showsItems: Bool) {
        if let index = wallPopup.itemArray.firstIndex(where: { $0.representedObject as? String == wallStyle.rawValue }) {
            wallPopup.selectItem(at: index)
        }
        sizeSlider.doubleValue = size
        speedSlider.doubleValue = speed
        itemsCheckbox.state = showsItems ? .on : .off
        slidersChanged()
    }

    @objc private func slidersChanged() {
        let size = Int(sizeSlider.doubleValue.rounded())
        sizeLabel.stringValue = "\(size) × \(size)"
        speedLabel.stringValue = String(format: "%.2f×", speedSlider.doubleValue)
    }

    @objc private func defaultsClicked() {
        load(wallStyle: Settings.defaultWallStyle, size: Settings.defaultSize, speed: Settings.defaultSpeed,
             showsItems: Settings.defaultShowsItems)
    }

    @objc private func saveClicked() {
        settings.wallStyle = (wallPopup.selectedItem?.representedObject as? String)
            .flatMap(Settings.WallStyle.init(rawValue:)) ?? Settings.defaultWallStyle
        settings.size = Int(sizeSlider.doubleValue.rounded())
        settings.speed = speedSlider.doubleValue
        settings.showsItems = itemsCheckbox.state == .on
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
