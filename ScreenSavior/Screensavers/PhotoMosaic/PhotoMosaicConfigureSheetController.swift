import Cocoa
import Photos

/// Builds and owns Photo Mosaic's "Options…" window, entirely in code:
/// Photos access, the state of the photo database (with a Rebuild button
/// and its size), and the Tiles across, Tint and Speed sliders, with ⓘ
/// explanations (see `PhotoMosaicInfo`). Slider changes are only
/// written when Save is clicked; access and rebuilding act immediately.
final class PhotoMosaicConfigureSheetController: NSObject {

    static let shared = PhotoMosaicConfigureSheetController()

    private var window: NSWindow?
    private var accessLabel: NSTextField!
    private var accessButton: NSButton!
    private var databaseLabel: NSTextField!
    private var progress: NSProgressIndicator!
    private var rebuildButton: NSButton!
    private var sizeSlider: NSSlider!
    private var sizeValueLabel: NSTextField!
    private var tilesSlider: NSSlider!
    private var tilesValueLabel: NSTextField!
    private var tintSlider: NSSlider!
    private var speedSlider: NSSlider!
    private var observer: NSObjectProtocol?

    /// Where the controls start, right of the captions.
    private let controlX: CGFloat = 176

    private var onSave: (() -> Void)?
    private let settings = PhotoMosaicSettings.shared
    private let library = PhotoMosaicLibrary.shared

    func makeWindow(onSave: @escaping () -> Void) -> NSWindow {
        self.onSave = onSave
        library.refreshIfNeeded()

        if let existing = window {
            updateStatus()
            return existing
        }

        let width: CGFloat = 480
        let height: CGFloat = 494

        let newWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                                 styleMask: [.titled, .closable],
                                 backing: .buffered,
                                 defer: false)
        newWindow.title = "Photo Mosaic Options"
        newWindow.isReleasedWhenClosed = false
        newWindow.center()

        let content = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        newWindow.contentView = content

        let titleLabel = NSTextField(labelWithString: "Photo Mosaic Settings")
        titleLabel.font = NSFont.boldSystemFont(ofSize: 15)
        titleLabel.frame = NSRect(x: 20, y: height - 42, width: width - 40, height: 22)
        content.addSubview(titleLabel)

        // Photos access.
        var y = height - 80
        addCaption("Photos:", to: content, y: y)
        accessLabel = NSTextField(wrappingLabelWithString: "")
        accessLabel.frame = NSRect(x: controlX, y: y - 16, width: width - controlX - 20, height: 36)
        content.addSubview(accessLabel)
        y -= 34
        accessButton = NSButton(title: "Allow Access to Photos…", target: self, action: #selector(accessClicked))
        accessButton.frame = NSRect(x: controlX - 6, y: y - 6, width: 220, height: 28)
        accessButton.bezelStyle = .rounded
        content.addSubview(accessButton)

        // The photo database.
        y -= 44
        addCaption("Photo database:", to: content, y: y)
        databaseLabel = NSTextField(wrappingLabelWithString: "")
        // Room for two lines of status, so the button below never crowds it.
        databaseLabel.frame = NSRect(x: controlX, y: y - 16, width: width - controlX - 20, height: 36)
        content.addSubview(databaseLabel)
        y -= 42
        progress = NSProgressIndicator(frame: NSRect(x: controlX, y: y - 4, width: width - controlX - 20, height: 12))
        progress.isIndeterminate = false
        progress.minValue = 0
        progress.maxValue = 1
        progress.style = .bar
        content.addSubview(progress)
        rebuildButton = NSButton(title: "Rebuild with New Photos", target: self, action: #selector(rebuildClicked))
        rebuildButton.frame = NSRect(x: controlX - 6, y: y - 10, width: 220, height: 28)
        rebuildButton.bezelStyle = .rounded
        rebuildButton.toolTip = "Pick a fresh random sample of photos now (it also refreshes itself weekly)."
        content.addSubview(rebuildButton)

        y -= 46
        let sizeRange = PhotoMosaicSettings.databaseSizeRange
        sizeSlider = addSliderRow(to: content, y: &y, title: "Photo Database Size:",
                                  min: Double(sizeRange.lowerBound), max: Double(sizeRange.upperBound),
                                  minLabel: "Fewer", maxLabel: "More",
                                  toolTip: "How many photos the database samples from your library.",
                                  info: { [weak self] in
                                      PhotoMosaicInfo.databaseSize(photos: self?.sizeSlider.integerValue
                                                                   ?? PhotoMosaicSettings.defaultDatabaseSize)
                                  })
        sizeSlider.numberOfTickMarks = (sizeRange.upperBound - sizeRange.lowerBound) / PhotoMosaicSettings.databaseSizeStep + 1
        sizeSlider.allowsTickMarkValuesOnly = true
        sizeSlider.target = self
        sizeSlider.action = #selector(sizeChanged)
        sizeValueLabel = NSTextField(labelWithString: "")
        sizeValueLabel.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        sizeValueLabel.alignment = .center
        sizeValueLabel.frame = NSRect(x: controlX, y: y + 32, width: width - controlX - 20, height: 14)
        content.addSubview(sizeValueLabel)

        y -= 10
        let separator = NSBox(frame: NSRect(x: 20, y: y + 30, width: width - 40, height: 1))
        separator.boxType = .separator
        content.addSubview(separator)

        tilesSlider = addSliderRow(to: content, y: &y, title: "Tiles across:",
                                   min: Double(PhotoMosaicSettings.tilesAcrossRange.lowerBound),
                                   max: Double(PhotoMosaicSettings.tilesAcrossRange.upperBound),
                                   minLabel: "Fewer, bigger", maxLabel: "More, smaller",
                                   toolTip: "How many photos across (and down) each mosaic is made of.",
                                   info: PhotoMosaicInfo.tilesAcross)
        tilesSlider.target = self
        tilesSlider.action = #selector(tilesChanged)
        tilesValueLabel = NSTextField(labelWithString: "")
        tilesValueLabel.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        tilesValueLabel.alignment = .center
        tilesValueLabel.frame = NSRect(x: controlX, y: y + 32, width: width - controlX - 20, height: 14)
        content.addSubview(tilesValueLabel)
        tintSlider = addSliderRow(to: content, y: &y, title: "Tint:",
                                  min: PhotoMosaicSettings.tintRange.lowerBound,
                                  max: PhotoMosaicSettings.tintRange.upperBound,
                                  minLabel: "None", maxLabel: "Strong",
                                  toolTip: "How much each tile is tinted towards the colour it stands in for.",
                                  info: PhotoMosaicInfo.tint)
        speedSlider = addSliderRow(to: content, y: &y, title: "Speed:",
                                   min: PhotoMosaicSettings.speedRange.lowerBound,
                                   max: PhotoMosaicSettings.speedRange.upperBound,
                                   minLabel: "Slow", maxLabel: "Fast",
                                   toolTip: "The pace of the whole cycle: holding, zooming out and dissolving.")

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

        load(tilesAcross: settings.tilesAcross, tint: settings.tint, speed: settings.speed,
             databaseSize: settings.databaseSize)
        observer = NotificationCenter.default.addObserver(forName: PhotoMosaicLibrary.didChangeNotification,
                                                          object: nil, queue: .main) { [weak self] _ in
            self?.updateStatus()
        }
        updateStatus()

        self.window = newWindow
        return newWindow
    }

    /// A caption, optionally followed by an ⓘ that shows `info` on hover.
    private func addCaption(_ title: String, to content: NSView, y: CGFloat, info: (() -> NSView)? = nil) {
        let caption = NSTextField(labelWithString: title)
        caption.sizeToFit()
        caption.setFrameOrigin(NSPoint(x: 20, y: y + (20 - caption.frame.height) / 2))
        content.addSubview(caption)
        if let info {
            let button = HoverInfoButton(accessibilityLabel: "About \(title.dropLast())", makeContent: info)
            button.setFrameOrigin(NSPoint(x: caption.frame.maxX + 3, y: y + 1))
            content.addSubview(button)
        }
    }

    private func addSliderRow(to content: NSView, y: inout CGFloat, title: String, min: Double, max: Double,
                              minLabel: String, maxLabel: String, toolTip: String,
                              info: (() -> NSView)? = nil) -> NSSlider {
        let width = content.frame.width
        addCaption(title, to: content, y: y, info: info)

        let slider = NSSlider(value: min, minValue: min, maxValue: max, target: nil, action: nil)
        slider.frame = NSRect(x: controlX, y: y - 2, width: width - controlX - 20, height: 24)
        slider.toolTip = toolTip
        content.addSubview(slider)

        let small = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        let low = NSTextField(labelWithString: minLabel)
        low.font = small
        low.frame = NSRect(x: controlX, y: y - 20, width: 120, height: 14)
        content.addSubview(low)
        let high = NSTextField(labelWithString: maxLabel)
        high.font = small
        high.alignment = .right
        high.frame = NSRect(x: width - 140, y: y - 20, width: 120, height: 14)
        content.addSubview(high)

        y -= 52
        return slider
    }

    private func load(tilesAcross: Int, tint: Double, speed: Double, databaseSize: Int) {
        tilesSlider.integerValue = tilesAcross
        tintSlider.doubleValue = tint
        speedSlider.doubleValue = speed
        sizeSlider.integerValue = databaseSize
        tilesChanged()
        sizeChanged()
    }

    private func updateStatus() {
        guard accessLabel != nil else { return }
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        switch status {
        case .authorized:
            accessLabel.stringValue = "Full access granted."
        case .limited:
            accessLabel.stringValue = "Limited access — only the photos you've allowed are used."
        case .denied, .restricted:
            accessLabel.stringValue = "No access. Allow it in System Settings → Privacy & Security → Photos."
        default:
            accessLabel.stringValue = "Photo Mosaic needs access to your Photos library."
        }
        accessButton.title = status == .notDetermined ? "Allow Access to Photos…" : "Open Privacy Settings…"
        accessButton.isHidden = status == .authorized || status == .limited

        switch library.status {
        case .notBuilt:
            databaseLabel.stringValue = PhotoMosaicLibrary.hasPhotosAccess
                ? "Not built yet." : "Built once Photos access is allowed."
            progress.isHidden = true
        case .building(let done, let total):
            databaseLabel.stringValue = "Building… \(done.formatted()) of \(total.formatted()) photos."
                + (library.isUsable ? " Already usable." : "")
            progress.isHidden = false
            progress.doubleValue = total > 0 ? Double(done) / Double(total) : 0
        case .ready(let count, let built):
            let formatter = RelativeDateTimeFormatter()
            formatter.unitsStyle = .full
            databaseLabel.stringValue = "\(count.formatted()) photos ready (sampled \(formatter.localizedString(for: built, relativeTo: Date())))."
            progress.isHidden = true
        }
        rebuildButton.isHidden = !progress.isHidden
        rebuildButton.isEnabled = PhotoMosaicLibrary.hasPhotosAccess
    }

    @objc private func sizeChanged() {
        sizeValueLabel.stringValue = "\(sizeSlider.integerValue.formatted()) photos"
    }

    @objc private func tilesChanged() {
        let n = tilesSlider.integerValue
        tilesValueLabel.stringValue = "\(n) × \(n) = \((n * n).formatted()) tiles"
    }

    @objc private func accessClicked() {
        if PHPhotoLibrary.authorizationStatus(for: .readWrite) == .notDetermined {
            PHPhotoLibrary.requestAuthorization(for: .readWrite) { _ in
                DispatchQueue.main.async { [weak self] in
                    self?.updateStatus()
                    PhotoMosaicLibrary.shared.refreshIfNeeded()
                }
            }
        } else if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Photos") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func rebuildClicked() {
        library.rebuild()
    }

    @objc private func defaultsClicked() {
        load(tilesAcross: PhotoMosaicSettings.defaultTilesAcross, tint: PhotoMosaicSettings.defaultTint,
             speed: PhotoMosaicSettings.defaultSpeed, databaseSize: PhotoMosaicSettings.defaultDatabaseSize)
    }

    @objc private func saveClicked() {
        settings.tilesAcross = tilesSlider.integerValue
        settings.tint = tintSlider.doubleValue
        settings.speed = speedSlider.doubleValue
        settings.databaseSize = sizeSlider.integerValue
        library.refreshIfNeeded() // trims or adds photos if the size changed
        onSave?()
        dismiss()
    }

    @objc private func cancelClicked() {
        dismiss()
    }

    private func dismiss() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        window?.orderOut(nil)
        window = nil
    }
}
