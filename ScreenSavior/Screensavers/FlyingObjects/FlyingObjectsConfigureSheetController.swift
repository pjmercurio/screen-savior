import Cocoa
import UniformTypeIdentifiers

/// Builds and owns Flying Objects' "Options…" window, entirely in code:
/// which object flies (with a preview), the user's own images, direction,
/// and sliders for speed, density, size, falloff and spin. Settings are
/// only written when Save is clicked; images added with "Add Images…" are
/// copied into the folder right away.
final class FlyingObjectsConfigureSheetController: NSObject {

    static let shared = FlyingObjectsConfigureSheetController()

    private typealias Settings = FlyingObjectsSettings

    private var window: NSWindow?
    private var objectPopup: NSPopUpButton!
    private var previewView: NSImageView!
    private var directionPopup: NSPopUpButton!
    private var speedSlider: NSSlider!
    private var densitySlider: NSSlider!
    private var sizeSlider: NSSlider!
    private var falloffSlider: NSSlider!
    private var spinSlider: NSSlider!
    private var valueLabels: [NSSlider: (NSTextField, (Double) -> String)] = [:]
    private var backgroundWell: NSColorWell!

    private var onSave: (() -> Void)?
    private let settings = FlyingObjectsSettings.shared

    /// Pop-up entries, in order; nil marks a separator.
    private let choices: [Settings.Choice?] = FlyingObjectsKind.allCases.map { Settings.Choice.builtIn($0) }
        + [nil, .mix, .myImages]

    func makeWindow(onSave: @escaping () -> Void) -> NSWindow {
        self.onSave = onSave
        if let existing = window { return existing }

        let width: CGFloat = 440
        let height: CGFloat = 450

        let newWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                                 styleMask: [.titled, .closable], backing: .buffered, defer: false)
        newWindow.title = "Flying Objects Options"
        newWindow.isReleasedWhenClosed = false
        newWindow.center()

        let content = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        newWindow.contentView = content

        let titleLabel = NSTextField(labelWithString: "Flying Objects")
        titleLabel.font = NSFont.boldSystemFont(ofSize: 15)
        titleLabel.frame = NSRect(x: 20, y: height - 42, width: width - 40, height: 22)
        content.addSubview(titleLabel)

        let controlX: CGFloat = 130
        var y = height - 84

        // Object, with a preview on the right.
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

        previewView = NSImageView(frame: NSRect(x: width - 104, y: y - 54, width: 84, height: 84))
        previewView.imageScaling = .scaleProportionallyUpOrDown
        previewView.wantsLayer = true
        previewView.layer?.cornerRadius = 8
        previewView.layer?.backgroundColor = NSColor.black.cgColor
        content.addSubview(previewView)

        y -= 36
        let addButton = NSButton(title: "Add Images…", target: self, action: #selector(addImagesClicked))
        addButton.bezelStyle = .rounded
        addButton.frame = NSRect(x: controlX - 6, y: y - 6, width: 110, height: 28)
        addButton.toolTip = "Copies pictures (PNG, JPEG, HEIC, PDF, SVG…) into your Flying Objects folder "
            + "and switches to \"My Images\". Pictures with transparent backgrounds look best."
        content.addSubview(addButton)

        let folderButton = NSButton(title: "Show Folder", target: self, action: #selector(showFolderClicked))
        folderButton.bezelStyle = .rounded
        folderButton.frame = NSRect(x: controlX + 100, y: y - 6, width: 100, height: 28)
        folderButton.toolTip = "Opens your Flying Objects folder, to add or remove pictures by hand."
        content.addSubview(folderButton)

        y -= 44
        addCaption("Direction:", to: content, y: y)
        directionPopup = NSPopUpButton(frame: NSRect(x: controlX - 3, y: y - 3, width: 160, height: 26), pullsDown: false)
        for direction in Settings.Direction.allCases {
            directionPopup.addItem(withTitle: direction.title)
            directionPopup.lastItem?.representedObject = direction.rawValue
        }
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

        addCaption("Background:", to: content, y: y)
        backgroundWell = NSColorWell(frame: NSRect(x: controlX, y: y - 2, width: 44, height: 24))
        backgroundWell.toolTip = "The color behind the objects."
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
             size: settings.size, falloff: settings.falloff, spin: settings.spin, background: settings.background)

        window = newWindow
        return newWindow
    }

    // MARK: Building

    private func title(for choice: Settings.Choice) -> String {
        switch choice {
        case .builtIn(let kind): return kind.title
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
                      size: Double, falloff: Double, spin: Double, background: NSColor) {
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
        backgroundWell.color = background
        valueLabels.keys.forEach { sliderChanged($0) }
        updatePreview()
    }

    private var selectedChoice: Settings.Choice {
        (objectPopup.selectedItem?.representedObject as? String).flatMap(Settings.Choice.init(rawValue:))
            ?? Settings.defaultChoice
    }

    private func updatePreview() {
        previewView.image = FlyingObjectsImages.previewImage(for: selectedChoice)
    }

    // MARK: Actions

    @objc private func sliderChanged(_ slider: NSSlider) {
        guard let (label, format) = valueLabels[slider] else { return }
        label.stringValue = format(slider.doubleValue)
    }

    @objc private func objectChanged() {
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
             spin: Settings.defaultSpin, background: Settings.defaultBackground)
    }

    @objc private func saveClicked() {
        settings.choice = selectedChoice
        settings.direction = (directionPopup.selectedItem?.representedObject as? String)
            .flatMap(Settings.Direction.init(rawValue:)) ?? Settings.defaultDirection
        settings.speed = speedSlider.doubleValue
        settings.density = densitySlider.doubleValue
        settings.size = sizeSlider.doubleValue
        settings.falloff = falloffSlider.doubleValue
        settings.spin = spinSlider.doubleValue
        settings.background = backgroundWell.color
        onSave?()
        dismiss()
    }

    @objc private func cancelClicked() {
        dismiss()
    }

    private func dismiss() {
        backgroundWell.deactivate()
        window?.orderOut(nil)
        window = nil
    }
}
