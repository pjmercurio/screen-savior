import Cocoa
import UniformTypeIdentifiers

/// Builds and owns Flying Objects' "Options…" window, entirely in code:
/// a live preview at the top that follows every control as it changes,
/// which object flies, the user's own images, direction, and sliders for
/// speed, density, size, falloff, spin and motion blur. Settings are only
/// written when Save is clicked; images added with "Add Images…" are
/// copied into the folder right away.
final class FlyingObjectsConfigureSheetController: NSObject, NSWindowDelegate, NSTextFieldDelegate {

    static let shared = FlyingObjectsConfigureSheetController()

    private typealias Settings = FlyingObjectsSettings

    private var window: NSWindow?
    private var objectPopup: NSPopUpButton!
    private var previewView: FlyingObjectsPreviewView!
    private var directionPopup: NSPopUpButton!
    private var speedSlider: NSSlider!
    private var densitySlider: NSSlider!
    private var sizeSlider: NSSlider!
    private var falloffSlider: NSSlider!
    private var spinSlider: NSSlider!
    private var motionBlurSlider: NSSlider!
    private var valueLabels: [NSSlider: (NSTextField, (Double) -> String)] = [:]
    private var backgroundWell: NSColorWell!
    private var emojiField: NSTextField!
    private var emojiCaption: NSTextField!
    private var imageButtons: [NSButton] = []

    private var onSave: (() -> Void)?
    private let settings = FlyingObjectsSettings.shared

    /// Pop-up entries, in order; nil marks a separator.
    private let choices: [Settings.Choice?] = FlyingObjectsKind.allCases.map { Settings.Choice.builtIn($0) }
        + [.emojis, nil, .mix, .myImages]

    func makeWindow(onSave: @escaping () -> Void) -> NSWindow {
        self.onSave = onSave
        if let existing = window { return existing }

        let width: CGFloat = 440
        let height: CGFloat = 674

        let newWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                                 styleMask: [.titled, .closable], backing: .buffered, defer: false)
        newWindow.title = "Flying Objects Options"
        newWindow.isReleasedWhenClosed = false
        newWindow.delegate = self
        newWindow.center()

        let content = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        newWindow.contentView = content

        let titleLabel = NSTextField(labelWithString: "Flying Objects")
        titleLabel.font = NSFont.boldSystemFont(ofSize: 15)
        titleLabel.frame = NSRect(x: 20, y: height - 42, width: width - 40, height: 22)
        content.addSubview(titleLabel)

        previewView = FlyingObjectsPreviewView(frame: NSRect(x: 20, y: height - 236, width: width - 40, height: 180))
        content.addSubview(previewView)

        let controlX: CGFloat = 130
        var y = height - 272

        addCaption("Object:", to: content, y: y)
        objectPopup = NSPopUpButton(frame: NSRect(x: controlX - 3, y: y - 3, width: 190, height: 26), pullsDown: false)
        for choice in choices {
            guard let choice else {
                objectPopup.menu?.addItem(.separator())
                continue
            }
            objectPopup.addItem(withTitle: title(for: choice))
            objectPopup.lastItem?.representedObject = choice.rawValue
        }
        objectPopup.target = self
        objectPopup.action = #selector(objectChanged)
        objectPopup.toolTip = "What flies. \"My Images\" uses the pictures in your Flying Objects folder."
        content.addSubview(objectPopup)

        // The row under Object: an emoji field when Emojis is picked,
        // otherwise the buttons for the user's own images.
        y -= 36
        let addButton = NSButton(title: "Add Images…", target: self, action: #selector(addImagesClicked))
        addButton.bezelStyle = .rounded
        addButton.sizeToFit()
        addButton.frame = NSRect(x: controlX - 6, y: y - 6, width: addButton.frame.width + 16, height: 28)
        addButton.toolTip = "Copies pictures (PNG, JPEG, HEIC, PDF, SVG…) into your Flying Objects folder "
            + "and switches to \"My Images\". Pictures with transparent backgrounds look best."
        content.addSubview(addButton)

        let folderButton = NSButton(title: "Show Folder", target: self, action: #selector(showFolderClicked))
        folderButton.bezelStyle = .rounded
        folderButton.sizeToFit()
        folderButton.frame = NSRect(x: addButton.frame.maxX + 4, y: y - 6, width: folderButton.frame.width + 16, height: 28)
        folderButton.toolTip = "Opens your Flying Objects folder, to add or remove pictures by hand."
        content.addSubview(folderButton)
        imageButtons = [addButton, folderButton]

        emojiCaption = NSTextField(labelWithString: "Emojis:")
        emojiCaption.frame = NSRect(x: 20, y: y, width: 105, height: 20)
        content.addSubview(emojiCaption)
        emojiField = NSTextField(string: "")
        emojiField.font = NSFont.systemFont(ofSize: 15)
        emojiField.frame = NSRect(x: controlX, y: y - 3, width: width - controlX - 20, height: 26)
        emojiField.placeholderString = "Type or paste emojis (⌃⌘Space)"
        emojiField.toolTip = "Every emoji typed here flies, picked at random. Anything that isn't an emoji is ignored."
        emojiField.delegate = self
        content.addSubview(emojiField)

        y -= 44
        addCaption("Direction:", to: content, y: y)
        directionPopup = NSPopUpButton(frame: NSRect(x: controlX - 3, y: y - 3, width: 160, height: 26), pullsDown: false)
        for direction in Settings.Direction.allCases {
            directionPopup.addItem(withTitle: direction.title)
            directionPopup.lastItem?.representedObject = direction.rawValue
        }
        directionPopup.target = self
        directionPopup.action = #selector(controlChanged)
        content.addSubview(directionPopup)

        y -= 40
        speedSlider = addSlider("Speed:", to: content, y: &y, range: Settings.speedRange,
                                toolTip: "How fast the objects fly.") { String(format: "%.2f×", $0) }
        densitySlider = addSlider("Density:", to: content, y: &y, range: Settings.densityRange,
                                  toolTip: "How many objects are in flight at once.") { "\(Int($0.rounded()))" }
        sizeSlider = addSlider("Size:", to: content, y: &y, range: Settings.sizeRange,
                               toolTip: "How big the objects are.") { String(format: "%.2f×", $0) }
        falloffSlider = addSlider("Falloff:", to: content, y: &y, range: Settings.falloffRange,
                                  toolTip: "How quickly distant objects fade into the background. "
                                    + "At 0 every object is fully bright.") { "\(Int(($0 * 100).rounded()))%" }
        spinSlider = addSlider("Spin:", to: content, y: &y, range: Settings.spinRange,
                               toolTip: "How much the objects tumble as they fly.") { "\(Int(($0 * 100).rounded()))%" }
        motionBlurSlider = addSlider("Motion Blur:", to: content, y: &y, range: Settings.motionBlurRange,
                                     toolTip: "How far each object streaks behind it as it moves. "
                                        + "At 0 they're sharp.") { "\(Int(($0 * 100).rounded()))%" }

        addCaption("Background:", to: content, y: y)
        backgroundWell = NSColorWell(frame: NSRect(x: controlX, y: y - 2, width: 44, height: 24))
        backgroundWell.toolTip = "The color behind the objects."
        backgroundWell.target = self
        backgroundWell.action = #selector(controlChanged)
        content.addSubview(backgroundWell)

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

        load(choice: settings.choice, direction: settings.direction, speed: settings.speed, density: settings.density,
             size: settings.size, falloff: settings.falloff, spin: settings.spin, motionBlur: settings.motionBlur,
             background: settings.background, emojis: settings.emojis)

        window = newWindow
        return newWindow
    }

    // MARK: Building

    private func title(for choice: Settings.Choice) -> String {
        switch choice {
        case .builtIn(let kind): return kind.title
        case .emojis: return "Emojis"
        case .mix: return "Mix of Everything"
        case .myImages: return "My Images"
        }
    }

    private func addCaption(_ text: String, to content: NSView, y: CGFloat) {
        let caption = NSTextField(labelWithString: text)
        caption.frame = NSRect(x: 20, y: y, width: 105, height: 20)
        content.addSubview(caption)
    }

    private func addSlider(_ title: String, to content: NSView, y: inout CGFloat, range: ClosedRange<Double>,
                           toolTip: String, format: @escaping (Double) -> String) -> NSSlider {
        addCaption(title, to: content, y: y)
        let slider = NSSlider(value: range.lowerBound, minValue: range.lowerBound, maxValue: range.upperBound,
                              target: self, action: #selector(sliderChanged(_:)))
        slider.frame = NSRect(x: 130, y: y - 2, width: 220, height: 24)
        slider.toolTip = toolTip
        content.addSubview(slider)

        let label = NSTextField(labelWithString: "")
        label.frame = NSRect(x: 360, y: y, width: 64, height: 20)
        content.addSubview(label)
        valueLabels[slider] = (label, format)

        y -= 36
        return slider
    }

    // MARK: Values

    private func load(choice: Settings.Choice, direction: Settings.Direction, speed: Double, density: Double,
                      size: Double, falloff: Double, spin: Double, motionBlur: Double, background: NSColor,
                      emojis: String) {
        if let index = objectPopup.itemArray.firstIndex(where: { $0.representedObject as? String == choice.rawValue }) {
            objectPopup.selectItem(at: index)
        }
        if let index = directionPopup.itemArray.firstIndex(where: { $0.representedObject as? String == direction.rawValue }) {
            directionPopup.selectItem(at: index)
        }
        speedSlider.doubleValue = speed
        densitySlider.doubleValue = density
        sizeSlider.doubleValue = size
        falloffSlider.doubleValue = falloff
        spinSlider.doubleValue = spin
        motionBlurSlider.doubleValue = motionBlur
        backgroundWell.color = background
        emojiField.stringValue = emojis
        valueLabels.keys.forEach { sliderChanged($0) }
        updatePreview()
    }

    private var selectedChoice: Settings.Choice {
        (objectPopup.selectedItem?.representedObject as? String).flatMap(Settings.Choice.init(rawValue:))
            ?? Settings.defaultChoice
    }

    private var selectedDirection: Settings.Direction {
        (directionPopup.selectedItem?.representedObject as? String).flatMap(Settings.Direction.init(rawValue:))
            ?? Settings.defaultDirection
    }

    /// The renderer settings as the controls stand now (saved or not).
    private var currentConfig: FlyingObjectsRenderer.Config {
        var config = FlyingObjectsRenderer.Config(settings)
        config.direction = selectedDirection
        config.speed = Float(speedSlider.doubleValue)
        config.count = Int(densitySlider.doubleValue.rounded())
        config.size = Float(sizeSlider.doubleValue)
        config.falloff = Float(falloffSlider.doubleValue)
        config.spin = Float(spinSlider.doubleValue)
        config.motionBlur = Float(motionBlurSlider.doubleValue)
        config.background = FlyingObjectsRenderer.Config.clearColor(backgroundWell.color)
        return config
    }

    private func updatePreview() {
        let emojiMode = selectedChoice == .emojis
        emojiCaption.isHidden = !emojiMode
        emojiField.isHidden = !emojiMode
        imageButtons.forEach { $0.isHidden = emojiMode }
        previewView.show(selectedChoice, emojis: emojiField.stringValue, config: currentConfig)
    }

    // MARK: Actions

    @objc private func sliderChanged(_ slider: NSSlider) {
        guard let (label, format) = valueLabels[slider] else { return }
        label.stringValue = format(slider.doubleValue)
        updatePreview()
    }

    @objc private func objectChanged() {
        updatePreview()
    }

    @objc private func controlChanged() {
        updatePreview()
    }

    func controlTextDidChange(_ obj: Notification) {
        updatePreview()
    }

    @objc private func addImagesClicked() {
        guard let window else { return }
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.image, .pdf, .svg]
        panel.prompt = "Add"
        panel.message = "Choose pictures to fly. Ones with transparent backgrounds look best."
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let self else { return }
            do {
                if try FlyingObjectsImages.add(panel.urls) > 0,
                   let index = self.objectPopup.itemArray.firstIndex(where: {
                       $0.representedObject as? String == Settings.Choice.myImages.rawValue }) {
                    self.objectPopup.selectItem(at: index)
                }
                self.updatePreview()
                self.previewView.reloadImages()
            } catch {
                NSAlert(error: error).beginSheetModal(for: window)
            }
        }
    }

    @objc private func showFolderClicked() {
        let folder = FlyingObjectsImages.folder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        NSWorkspace.shared.activateFileViewerSelecting([folder])
    }

    @objc private func defaultsClicked() {
        load(choice: Settings.defaultChoice, direction: Settings.defaultDirection, speed: Settings.defaultSpeed,
             density: Settings.defaultDensity, size: Settings.defaultSize, falloff: Settings.defaultFalloff,
             spin: Settings.defaultSpin, motionBlur: Settings.defaultMotionBlur, background: Settings.defaultBackground,
             emojis: Settings.defaultEmojis)
    }

    @objc private func saveClicked() {
        settings.choice = selectedChoice
        settings.direction = selectedDirection
        settings.speed = speedSlider.doubleValue
        settings.density = densitySlider.doubleValue
        settings.size = sizeSlider.doubleValue
        settings.falloff = falloffSlider.doubleValue
        settings.spin = spinSlider.doubleValue
        settings.motionBlur = motionBlurSlider.doubleValue
        settings.emojis = emojiField.stringValue
        settings.background = backgroundWell.color
        onSave?()
        dismiss()
    }

    @objc private func cancelClicked() {
        dismiss()
    }

    private func dismiss() {
        backgroundWell.deactivate()
        previewView.stop()
        window?.orderOut(nil)
        window = nil
    }

    /// Closing with the title bar's close button is a Cancel; also stops
    /// the preview, which would otherwise keep animating offscreen.
    func windowWillClose(_ notification: Notification) {
        guard (notification.object as? NSWindow) === window else { return }
        backgroundWell.deactivate()
        previewView.stop()
        window = nil
    }
}
