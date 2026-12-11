import Cocoa
import Photos

/// Builds and owns 3D Photos's "Options…" window, entirely in code,
/// with the original's tabs: General (where the photos come from, and an
/// optional background), Adjust (speed, photo count and size, how many move
/// at once, quality, and the text for "Photos form words") and Shapes
/// (which shapes to use). Changes are only written when Save is clicked.
final class MovingPhotos3DConfigureSheetController: NSObject {

    static let shared = MovingPhotos3DConfigureSheetController()

    private var window: NSWindow?
    private var sourcePopUp: NSPopUpButton!
    private var sourceLabel: NSTextField!
    private var chooseFolderButton: NSButton!
    private var accessButton: NSButton!
    private var backgroundLabel: NSTextField!
    private var moveTimeSlider: NSSlider!
    private var gridSizeSlider: NSSlider!
    private var inAirSlider: NSSlider!
    private var qualitySlider: NSSlider!
    private var textField: NSTextField!
    private var shapeCheckboxes: [MovingPhotos3DShape: NSButton] = [:]

    private var folderBookmark: Data?
    private var backgroundBookmark: Data?
    private var onSave: (() -> Void)?
    private let settings = MovingPhotos3DSettings.shared

    private let width: CGFloat = 480
    private let tabHeight: CGFloat = 330

    func makeWindow(onSave: @escaping () -> Void) -> NSWindow {
        self.onSave = onSave
        if let existing = window {
            return existing
        }

        let height: CGFloat = tabHeight + 120
        let newWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                                 styleMask: [.titled, .closable], backing: .buffered, defer: false)
        newWindow.title = "3D Photos Options"
        newWindow.isReleasedWhenClosed = false
        newWindow.center()
        let content = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        newWindow.contentView = content

        let titleLabel = NSTextField(labelWithString: "3D Photos Settings")
        titleLabel.font = NSFont.boldSystemFont(ofSize: 15)
        titleLabel.frame = NSRect(x: 20, y: height - 42, width: width - 40, height: 22)
        content.addSubview(titleLabel)

        let tabs = NSTabView(frame: NSRect(x: 14, y: 56, width: width - 28, height: tabHeight))
        tabs.addTabViewItem(tab("General", makeGeneral()))
        tabs.addTabViewItem(tab("Adjust", makeAdjust()))
        tabs.addTabViewItem(tab("Shapes", makeShapes()))
        content.addSubview(tabs)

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

        loadFromSettings()
        self.window = newWindow
        return newWindow
    }

    private func tab(_ label: String, _ view: NSView) -> NSTabViewItem {
        let item = NSTabViewItem(identifier: label)
        item.label = label
        item.view = view
        return item
    }

    private var pane: NSRect { NSRect(x: 0, y: 0, width: width - 48, height: tabHeight - 40) }

    // MARK: General

    private func makeGeneral() -> NSView {
        let view = NSView(frame: pane)
        var y = pane.height - 40
        view.addSubview(caption("Photos come from:", y: y))
        sourcePopUp = NSPopUpButton(frame: NSRect(x: 150, y: y - 4, width: 200, height: 26), pullsDown: false)
        sourcePopUp.addItems(withTitles: ["Photos Library", "A Folder"])
        sourcePopUp.target = self
        sourcePopUp.action = #selector(sourceChanged)
        view.addSubview(sourcePopUp)
        y -= 34
        sourceLabel = NSTextField(wrappingLabelWithString: "")
        sourceLabel.frame = NSRect(x: 150, y: y - 18, width: pane.width - 160, height: 36)
        sourceLabel.textColor = .secondaryLabelColor
        view.addSubview(sourceLabel)
        y -= 46
        chooseFolderButton = NSButton(title: "Choose Photo Folder…", target: self, action: #selector(chooseFolderClicked))
        chooseFolderButton.frame = NSRect(x: 144, y: y, width: 200, height: 28)
        chooseFolderButton.bezelStyle = .rounded
        view.addSubview(chooseFolderButton)
        accessButton = NSButton(title: "Allow Access to Photos…", target: self, action: #selector(accessClicked))
        accessButton.frame = chooseFolderButton.frame
        accessButton.bezelStyle = .rounded
        view.addSubview(accessButton)

        y -= 60
        view.addSubview(caption("Background:", y: y))
        backgroundLabel = NSTextField(labelWithString: "")
        backgroundLabel.frame = NSRect(x: 150, y: y, width: pane.width - 160, height: 20)
        backgroundLabel.lineBreakMode = .byTruncatingMiddle
        backgroundLabel.textColor = .secondaryLabelColor
        view.addSubview(backgroundLabel)
        y -= 34
        let chooseBackground = NSButton(title: "Choose Background…", target: self, action: #selector(chooseBackgroundClicked))
        chooseBackground.frame = NSRect(x: 144, y: y, width: 170, height: 28)
        chooseBackground.bezelStyle = .rounded
        view.addSubview(chooseBackground)
        let removeBackground = NSButton(title: "Remove", target: self, action: #selector(removeBackgroundClicked))
        removeBackground.frame = NSRect(x: 318, y: y, width: 90, height: 28)
        removeBackground.bezelStyle = .rounded
        view.addSubview(removeBackground)
        return view
    }

    // MARK: Adjust

    private func makeAdjust() -> NSView {
        let view = NSView(frame: pane)
        var y = pane.height - 36
        moveTimeSlider = slider(in: view, y: &y, title: "Speed:", range: MovingPhotos3DSettings.moveTimeRange,
                                ticks: 16, low: "Fast", high: "Slow",
                                toolTip: "How long each photo takes to fly to its place.")
        let grid = MovingPhotos3DSettings.gridSizeRange
        gridSizeSlider = slider(in: view, y: &y, title: "Photos:", range: Double(grid.lowerBound)...Double(grid.upperBound),
                                ticks: grid.count, low: "Fewer", high: "Many",
                                toolTip: "Fewer, bigger photos or more, smaller ones.")
        gridSizeSlider.allowsTickMarkValuesOnly = true
        let inAir = MovingPhotos3DSettings.maxInAirRange
        inAirSlider = slider(in: view, y: &y, title: "Move at once:", range: Double(inAir.lowerBound)...Double(inAir.upperBound),
                             ticks: 16, low: "Few", high: "Many",
                             toolTip: "How many photos may be flying at the same time.")
        let quality = MovingPhotos3DSettings.qualityRange
        qualitySlider = slider(in: view, y: &y, title: "Quality:", range: Double(quality.lowerBound)...Double(quality.upperBound),
                               ticks: quality.count, low: "Lower", high: "Higher",
                               toolTip: "The resolution photos are loaded at (higher uses more memory).")
        qualitySlider.allowsTickMarkValuesOnly = true

        view.addSubview(caption("Text:", y: y + 6))
        textField = NSTextField(frame: NSRect(x: 150, y: y + 2, width: pane.width - 160, height: 24))
        textField.placeholderString = MovingPhotos3DSettings.defaultText
        view.addSubview(textField)
        let note = NSTextField(wrappingLabelWithString: "Used by the \"Photos form words\" shape. Separate several with commas.")
        note.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        note.textColor = .secondaryLabelColor
        note.frame = NSRect(x: 150, y: y - 30, width: pane.width - 160, height: 28)
        view.addSubview(note)
        return view
    }

    // MARK: Shapes

    private func makeShapes() -> NSView {
        let view = NSView(frame: pane)
        let intro = NSTextField(labelWithString: "Shapes the photos form:")
        intro.frame = NSRect(x: 16, y: pane.height - 34, width: pane.width - 32, height: 18)
        view.addSubview(intro)
        let shapes = MovingPhotos3DShape.allCases
        let perColumn = (shapes.count + 1) / 2
        for (index, shape) in shapes.enumerated() {
            let checkbox = NSButton(checkboxWithTitle: shape.title, target: nil, action: nil)
            let column = index / perColumn, row = index % perColumn
            checkbox.frame = NSRect(x: 16 + CGFloat(column) * (pane.width / 2), y: pane.height - 64 - CGFloat(row) * 26,
                                    width: pane.width / 2 - 20, height: 20)
            view.addSubview(checkbox)
            shapeCheckboxes[shape] = checkbox
        }
        return view
    }

    // MARK: Helpers

    private func caption(_ text: String, y: CGFloat) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.alignment = .right
        label.frame = NSRect(x: 0, y: y, width: 140, height: 20)
        return label
    }

    private func slider(in view: NSView, y: inout CGFloat, title: String, range: ClosedRange<Double>, ticks: Int,
                        low: String, high: String, toolTip: String) -> NSSlider {
        view.addSubview(caption(title, y: y))
        let slider = NSSlider(value: range.lowerBound, minValue: range.lowerBound, maxValue: range.upperBound,
                              target: nil, action: nil)
        slider.frame = NSRect(x: 150, y: y - 2, width: pane.width - 160, height: 24)
        slider.numberOfTickMarks = ticks
        slider.toolTip = toolTip
        view.addSubview(slider)
        let small = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        let lowLabel = NSTextField(labelWithString: low)
        lowLabel.font = small
        lowLabel.frame = NSRect(x: 150, y: y - 20, width: 100, height: 14)
        view.addSubview(lowLabel)
        let highLabel = NSTextField(labelWithString: high)
        highLabel.font = small
        highLabel.alignment = .right
        highLabel.frame = NSRect(x: pane.width - 110, y: y - 20, width: 100, height: 14)
        view.addSubview(highLabel)
        y -= 52
        return slider
    }

    private func loadFromSettings() {
        folderBookmark = settings.folderBookmark
        backgroundBookmark = settings.backgroundBookmark
        sourcePopUp.selectItem(at: settings.photoSource.rawValue)
        moveTimeSlider.doubleValue = settings.moveTime
        gridSizeSlider.integerValue = settings.gridSize
        inAirSlider.integerValue = settings.maxInAir
        qualitySlider.integerValue = settings.quality
        textField.stringValue = settings.text
        let excluded = settings.excludedShapes
        for (shape, checkbox) in shapeCheckboxes { checkbox.state = excluded.contains(shape.id) ? .off : .on }
        updateSourceState()
    }

    private func updateSourceState() {
        let source = MovingPhotos3DSettings.PhotoSource(rawValue: sourcePopUp.indexOfSelectedItem) ?? .photosLibrary
        switch source {
        case .photosLibrary:
            let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
            let granted = status == .authorized || status == .limited
            sourceLabel.stringValue = granted ? "Random photos from your Photos library (no videos)."
                : status == .notDetermined ? "3D Photos needs access to your Photos library."
                : "No access. Allow it in System Settings → Privacy & Security → Photos."
            accessButton.isHidden = granted
            accessButton.title = status == .notDetermined ? "Allow Access to Photos…" : "Open Privacy Settings…"
            chooseFolderButton.isHidden = true
        case .folder:
            sourceLabel.stringValue = MovingPhotos3DSettings.resolve(folderBookmark)?.path ?? "No folder chosen yet."
            accessButton.isHidden = true
            chooseFolderButton.isHidden = false
        }
        backgroundLabel.stringValue = MovingPhotos3DSettings.resolve(backgroundBookmark)?.lastPathComponent ?? "None (black)"
    }

    private func chooseFile(directories: Bool, completion: @escaping (Data?) -> Void) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = directories
        panel.canChooseFiles = !directories
        panel.allowsMultipleSelection = false
        if !directories { panel.allowedContentTypes = [.image] }
        guard let window else { return }
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url else { return }
            completion(try? url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil))
        }
    }

    // MARK: Actions

    @objc private func sourceChanged() {
        updateSourceState()
    }

    @objc private func chooseFolderClicked() {
        chooseFile(directories: true) { [weak self] bookmark in
            self?.folderBookmark = bookmark
            self?.updateSourceState()
        }
    }

    @objc private func accessClicked() {
        if PHPhotoLibrary.authorizationStatus(for: .readWrite) == .notDetermined {
            PHPhotoLibrary.requestAuthorization(for: .readWrite) { _ in
                DispatchQueue.main.async { self.updateSourceState() }
            }
        } else if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Photos") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func chooseBackgroundClicked() {
        chooseFile(directories: false) { [weak self] bookmark in
            self?.backgroundBookmark = bookmark
            self?.updateSourceState()
        }
    }

    @objc private func removeBackgroundClicked() {
        backgroundBookmark = nil
        updateSourceState()
    }

    @objc private func defaultsClicked() {
        sourcePopUp.selectItem(at: MovingPhotos3DSettings.PhotoSource.photosLibrary.rawValue)
        moveTimeSlider.doubleValue = MovingPhotos3DSettings.defaultMoveTime
        gridSizeSlider.integerValue = MovingPhotos3DSettings.defaultGridSize
        inAirSlider.integerValue = MovingPhotos3DSettings.defaultMaxInAir
        qualitySlider.integerValue = MovingPhotos3DSettings.defaultQuality
        textField.stringValue = MovingPhotos3DSettings.defaultText
        backgroundBookmark = nil
        for checkbox in shapeCheckboxes.values { checkbox.state = .on }
        updateSourceState()
    }

    @objc private func saveClicked() {
        settings.photoSource = MovingPhotos3DSettings.PhotoSource(rawValue: sourcePopUp.indexOfSelectedItem) ?? .photosLibrary
        settings.folderBookmark = folderBookmark
        settings.backgroundBookmark = backgroundBookmark
        settings.moveTime = moveTimeSlider.doubleValue
        settings.gridSize = gridSizeSlider.integerValue
        settings.maxInAir = inAirSlider.integerValue
        settings.quality = qualitySlider.integerValue
        settings.text = textField.stringValue
        settings.excludedShapes = Set(shapeCheckboxes.filter { $0.value.state == .off }.map { $0.key.id })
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
