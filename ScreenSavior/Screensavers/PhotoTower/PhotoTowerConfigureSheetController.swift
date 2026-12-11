import Cocoa

/// Builds and owns Photo Tower's "Options…" window, entirely in code (no
/// .xib). Presented as a standalone window — unlike the earlier
/// screensaver-plugin version, this app has no other window to attach a
/// sheet to. The folder-picker NSOpenPanel inside it is still presented
/// as a sheet, but on this window specifically, which is a legitimate
/// sheet parent once it's on screen.
///
/// The photo source is either a bookmarked folder or the system Photos
/// library — this window is also where the one-time Photos permission
/// prompt gets triggered, so the screensaver itself never has to.
final class PhotoTowerConfigureSheetController: NSObject {

    static let shared = PhotoTowerConfigureSheetController()

    private var window: NSWindow?
    private var folderRadio: NSButton!
    private var photosLibraryRadio: NSButton!
    private var sourceActionButton: NSButton!
    private var sourceStatusLabel: NSTextField!
    private var tileCountSlider: NSSlider!
    private var tileCountLabel: NSTextField!
    private var photoSizeSlider: NSSlider!
    private var photoSizeLabel: NSTextField!
    private var speedSlider: NSSlider!
    private var speedLabel: NSTextField!

    private var onSave: (() -> Void)?
    private let settings = PhotoTowerSettings.shared

    /// Returns the existing window if Options is already open — asking
    /// for it twice without closing the first one should bring that one
    /// forward, not spawn a duplicate — otherwise builds a brand new one.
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
        newWindow.title = "Photo Tower Options"
        newWindow.isReleasedWhenClosed = false
        newWindow.center()

        let content = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        newWindow.contentView = content

        let titleLabel = NSTextField(labelWithString: "Photo Tower Settings")
        titleLabel.font = NSFont.boldSystemFont(ofSize: 15)
        titleLabel.frame = NSRect(x: 20, y: height - 42, width: width - 40, height: 22)
        content.addSubview(titleLabel)

        // Photo source
        let sourceCaption = NSTextField(labelWithString: "Photo source:")
        sourceCaption.frame = NSRect(x: 20, y: height - 76, width: 150, height: 20)
        content.addSubview(sourceCaption)

        let folderRadio = NSButton(radioButtonWithTitle: "Folder", target: self, action: #selector(photoSourceChanged))
        folderRadio.frame = NSRect(x: 170, y: height - 78, width: 90, height: 20)
        content.addSubview(folderRadio)
        self.folderRadio = folderRadio

        let photosLibraryRadio = NSButton(radioButtonWithTitle: "Photos Library", target: self, action: #selector(photoSourceChanged))
        photosLibraryRadio.frame = NSRect(x: 260, y: height - 78, width: 140, height: 20)
        content.addSubview(photosLibraryRadio)
        self.photosLibraryRadio = photosLibraryRadio

        // Shares a row with the action button below — the radios above
        // already claim the full width of the row they're on, so the
        // button can't sit alongside them without overlapping.
        let sourceStatusLabel = NSTextField(labelWithString: "")
        sourceStatusLabel.frame = NSRect(x: 20, y: height - 108, width: 220, height: 18)
        sourceStatusLabel.font = NSFont.systemFont(ofSize: 11)
        sourceStatusLabel.textColor = .secondaryLabelColor
        sourceStatusLabel.lineBreakMode = .byTruncatingMiddle
        content.addSubview(sourceStatusLabel)
        self.sourceStatusLabel = sourceStatusLabel

        let sourceActionButton = NSButton(title: "Choose Folder…", target: self, action: #selector(sourceActionClicked))
        sourceActionButton.frame = NSRect(x: width - 170, y: height - 112, width: 150, height: 26)
        sourceActionButton.bezelStyle = .rounded
        content.addSubview(sourceActionButton)
        self.sourceActionButton = sourceActionButton

        // Tile count
        let countCaption = NSTextField(labelWithString: "Photo tiles:")
        countCaption.frame = NSRect(x: 20, y: height - 144, width: 150, height: 20)
        content.addSubview(countCaption)

        let tileCountSlider = NSSlider(value: Double(settings.tileCount), minValue: 20, maxValue: 250,
                                        target: self, action: #selector(tileCountChanged))
        tileCountSlider.frame = NSRect(x: 170, y: height - 146, width: 170, height: 24)
        content.addSubview(tileCountSlider)
        self.tileCountSlider = tileCountSlider

        let tileCountLabel = NSTextField(labelWithString: "\(settings.tileCount)")
        tileCountLabel.frame = NSRect(x: 348, y: height - 144, width: 40, height: 20)
        content.addSubview(tileCountLabel)
        self.tileCountLabel = tileCountLabel

        // Photo size
        let photoSizeCaption = NSTextField(labelWithString: "Photo size:")
        photoSizeCaption.frame = NSRect(x: 20, y: height - 178, width: 150, height: 20)
        content.addSubview(photoSizeCaption)

        let photoSizeSlider = NSSlider(value: Double(settings.photoSize), minValue: 50, maxValue: 250,
                                        target: self, action: #selector(photoSizeChanged))
        photoSizeSlider.frame = NSRect(x: 170, y: height - 180, width: 170, height: 24)
        content.addSubview(photoSizeSlider)
        self.photoSizeSlider = photoSizeSlider

        let photoSizeLabel = NSTextField(labelWithString: "\(Int(settings.photoSize))pt")
        photoSizeLabel.frame = NSRect(x: 348, y: height - 178, width: 50, height: 20)
        content.addSubview(photoSizeLabel)
        self.photoSizeLabel = photoSizeLabel

        // Speed
        let speedCaption = NSTextField(labelWithString: "Speed:")
        speedCaption.frame = NSRect(x: 20, y: height - 212, width: 150, height: 20)
        content.addSubview(speedCaption)

        let speedSlider = NSSlider(value: Double(settings.speedMultiplier), minValue: 0.25, maxValue: 2.5,
                                    target: self, action: #selector(speedChanged))
        speedSlider.frame = NSRect(x: 170, y: height - 214, width: 170, height: 24)
        content.addSubview(speedSlider)
        self.speedSlider = speedSlider

        let speedLabel = NSTextField(labelWithString: String(format: "%.2f\u{00D7}", settings.speedMultiplier))
        speedLabel.frame = NSRect(x: 348, y: height - 212, width: 44, height: 20)
        content.addSubview(speedLabel)
        self.speedLabel = speedLabel

        updateSourceControls()

        let note = NSTextField(wrappingLabelWithString:
            "Tiles fly free, then assemble into one or two rotating shapes — a tower, pyramid, small city, spheres, mosaic wall, or ring, picked at random — before scattering again.")
        note.frame = NSRect(x: 20, y: 44, width: width - 40, height: 60)
        note.font = NSFont.systemFont(ofSize: 11)
        note.textColor = .secondaryLabelColor
        content.addSubview(note)

        let cancelButton = NSButton(title: "Cancel", target: self, action: #selector(cancelClicked))
        cancelButton.frame = NSRect(x: width - 190, y: 12, width: 84, height: 28)
        cancelButton.bezelStyle = .rounded
        content.addSubview(cancelButton)

        let okButton = NSButton(title: "OK", target: self, action: #selector(okClicked))
        okButton.frame = NSRect(x: width - 98, y: 12, width: 78, height: 28)
        okButton.bezelStyle = .rounded
        okButton.keyEquivalent = "\r"
        content.addSubview(okButton)

        self.window = newWindow
        return newWindow
    }

    /// Handles either radio button — AppKit already took care of making
    /// them mutually exclusive by the time this fires; this just reacts to
    /// whichever one is now on.
    @objc private func photoSourceChanged() {
        if photosLibraryRadio.state == .on {
            activatePhotosLibrarySource()
        } else {
            settings.photoSource = .folder
            updateSourceControls()
        }
    }

    /// The single action button beneath the source radios does different
    /// things depending on which source is selected.
    @objc private func sourceActionClicked() {
        switch settings.photoSource {
        case .folder: chooseFolderClicked()
        case .photosLibrary: activatePhotosLibrarySource()
        }
    }

    private func chooseFolderClicked() {
        guard let window = window else { return }

        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose"
        panel.message = "Choose a folder of photos for Photo Tower to use."

        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            PhotoLibraryProvider.saveBookmark(for: url)
            self?.updateSourceControls()
        }
    }

    /// Switches to the Photos library source, requesting system
    /// permission first if it hasn't been decided yet — the screensaver
    /// itself never prompts, only this Options window does. Falls back to
    /// Folder (with an alert pointing at System Settings) if access is or
    /// becomes denied.
    private func activatePhotosLibrarySource() {
        switch PhotoLibraryProvider.photosLibraryAuthorizationStatus {
        case .authorized, .limited:
            settings.photoSource = .photosLibrary
            updateSourceControls()
        case .notDetermined:
            PhotoLibraryProvider.requestPhotosLibraryAccess { [weak self] status in
                guard let self else { return }
                switch status {
                case .authorized, .limited:
                    self.settings.photoSource = .photosLibrary
                default:
                    self.settings.photoSource = .folder
                    self.showPhotosAccessDeniedAlert()
                }
                self.updateSourceControls()
            }
        default:
            settings.photoSource = .folder
            showPhotosAccessDeniedAlert()
            updateSourceControls()
        }
    }

    private func showPhotosAccessDeniedAlert() {
        let alert = NSAlert()
        alert.messageText = "Photos Access Needed"
        alert.informativeText = "Photo Tower needs access to your Photos library to use it as a source. "
            + "Grant it in System Settings → Privacy & Security → Photos, then select Photos Library again."
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Later")
        if alert.runModal() == .alertFirstButtonReturn {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Photos")!)
        }
    }

    /// Syncs the radio states and the status label/action button to
    /// whatever `settings.photoSource` (and, for Photos, its live
    /// authorization) currently is.
    private func updateSourceControls() {
        let source = settings.photoSource
        folderRadio.state = source == .folder ? .on : .off
        photosLibraryRadio.state = source == .photosLibrary ? .on : .off

        switch source {
        case .folder:
            sourceStatusLabel.stringValue = PhotoLibraryProvider.currentFolderDescription()
            sourceActionButton.title = "Choose Folder…"
            sourceActionButton.isEnabled = true
        case .photosLibrary:
            sourceStatusLabel.stringValue = PhotoLibraryProvider.photosLibraryStatusDescription()
            switch PhotoLibraryProvider.photosLibraryAuthorizationStatus {
            case .authorized, .limited:
                sourceActionButton.title = "Access Granted"
                sourceActionButton.isEnabled = false
            default:
                sourceActionButton.title = "Grant Access…"
                sourceActionButton.isEnabled = true
            }
        }
    }

    @objc private func tileCountChanged() {
        let value = Int(tileCountSlider.doubleValue.rounded())
        settings.tileCount = value
        tileCountLabel.stringValue = "\(value)"
    }

    @objc private func photoSizeChanged() {
        let value = CGFloat(photoSizeSlider.doubleValue)
        settings.photoSize = value
        photoSizeLabel.stringValue = "\(Int(value))pt"
    }

    @objc private func speedChanged() {
        let value = CGFloat(speedSlider.doubleValue)
        settings.speedMultiplier = value
        speedLabel.stringValue = String(format: "%.2f\u{00D7}", value)
    }

    @objc private func okClicked() {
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
