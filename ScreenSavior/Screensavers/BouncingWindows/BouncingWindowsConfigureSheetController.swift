import Cocoa

/// Builds and owns Bouncing Windows' "Options…" window, entirely in code (no
/// .xib) — same approach as `PhotoTowerConfigureSheetController`.
final class BouncingWindowsConfigureSheetController: NSObject {

    static let shared = BouncingWindowsConfigureSheetController()

    private var window: NSWindow?
    private var speedSlider: NSSlider!
    private var speedLabel: NSTextField!
    private var desktopRadio: NSButton!
    private var colorRadio: NSButton!
    private var colorWell: NSColorWell!

    private var onSave: (() -> Void)?
    private let settings = BouncingWindowsSettings.shared

    /// Builds a brand new window every time it's requested, rather than
    /// caching/reusing one — cheap, and avoids any chance of a stale
    /// window from a previous show.
    func makeWindow(onSave: @escaping () -> Void) -> NSWindow {
        self.onSave = onSave

        let width: CGFloat = 420
        let height: CGFloat = 300

        let newWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height),
                                  styleMask: [.titled, .closable],
                                  backing: .buffered,
                                  defer: false)
        newWindow.title = "Bouncing Windows Options"
        newWindow.isReleasedWhenClosed = false
        newWindow.center()

        let content = NSView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        newWindow.contentView = content

        let titleLabel = NSTextField(labelWithString: "Bouncing Windows Settings")
        titleLabel.font = NSFont.boldSystemFont(ofSize: 15)
        titleLabel.frame = NSRect(x: 20, y: height - 42, width: width - 40, height: 22)
        content.addSubview(titleLabel)

        // Speed
        let speedCaption = NSTextField(labelWithString: "Speed:")
        speedCaption.frame = NSRect(x: 20, y: height - 80, width: 150, height: 20)
        content.addSubview(speedCaption)

        let speedSlider = NSSlider(value: Double(settings.speedMultiplier), minValue: 0.25, maxValue: 2.5,
                                    target: self, action: #selector(speedChanged))
        speedSlider.frame = NSRect(x: 170, y: height - 82, width: 170, height: 24)
        content.addSubview(speedSlider)
        self.speedSlider = speedSlider

        let speedLabel = NSTextField(labelWithString: String(format: "%.2f\u{00D7}", settings.speedMultiplier))
        speedLabel.frame = NSRect(x: 348, y: height - 80, width: 44, height: 20)
        content.addSubview(speedLabel)
        self.speedLabel = speedLabel

        // Background — the two radio buttons share this view as their
        // immediate superview, which is what makes AppKit treat them as a
        // mutually exclusive group with no extra plumbing needed.
        let backgroundCaption = NSTextField(labelWithString: "Background:")
        backgroundCaption.frame = NSRect(x: 20, y: height - 120, width: 150, height: 20)
        content.addSubview(backgroundCaption)

        let desktopRadio = NSButton(radioButtonWithTitle: "Desktop screenshot", target: self, action: #selector(backgroundModeChanged))
        desktopRadio.frame = NSRect(x: 170, y: height - 122, width: 200, height: 20)
        content.addSubview(desktopRadio)
        self.desktopRadio = desktopRadio

        let colorRadio = NSButton(radioButtonWithTitle: "Solid color", target: self, action: #selector(backgroundModeChanged))
        colorRadio.frame = NSRect(x: 170, y: height - 148, width: 140, height: 20)
        content.addSubview(colorRadio)
        self.colorRadio = colorRadio

        let colorWell = NSColorWell(frame: NSRect(x: 316, y: height - 150, width: 44, height: 24))
        colorWell.color = settings.backgroundColor
        colorWell.target = self
        colorWell.action = #selector(colorChanged)
        content.addSubview(colorWell)
        self.colorWell = colorWell

        switch settings.backgroundMode {
        case .desktop:
            desktopRadio.state = .on
            colorRadio.state = .off
        case .color:
            desktopRadio.state = .off
            colorRadio.state = .on
        }
        colorWell.isEnabled = settings.backgroundMode == .color

        let note = NSTextField(wrappingLabelWithString:
            "Desktop screenshot shows your real wallpaper behind the bouncing windows. Solid color uses a plain backdrop instead.")
        note.frame = NSRect(x: 20, y: 44, width: width - 40, height: 50)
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

    @objc private func speedChanged() {
        let value = CGFloat(speedSlider.doubleValue)
        settings.speedMultiplier = value
        speedLabel.stringValue = String(format: "%.2f\u{00D7}", value)
    }

    @objc private func backgroundModeChanged() {
        let mode: BouncingWindowsSettings.BackgroundMode = colorRadio.state == .on ? .color : .desktop
        settings.backgroundMode = mode
        colorWell.isEnabled = mode == .color
    }

    @objc private func colorChanged() {
        settings.backgroundColor = colorWell.color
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
