import Cocoa
import ServiceManagement

/// "Open at Login", shared by every screensaver's Options window: a
/// checkbox along the bottom that registers the app as a login item
/// through `SMAppService` the moment it's clicked (it isn't part of the
/// window's Save/Cancel).
enum OpenAtLogin {

    static var isEnabled: Bool {
        switch SMAppService.mainApp.status {
        case .enabled, .requiresApproval: return true
        default: return false
        }
    }

    private static let stripHeight: CGFloat = 36
    private static let checkboxID = NSUserInterfaceItemIdentifier("openAtLoginCheckbox")

    /// Grows `window` by a strip along the bottom, moves its content up,
    /// and puts the checkbox in the strip. Some Options windows are
    /// reused: one that already has it just gets its state refreshed.
    static func addCheckbox(to window: NSWindow) {
        guard let content = window.contentView else { return }
        if let existing = content.subviews.first(where: { $0.identifier == checkboxID }) as? NSButton {
            existing.state = isEnabled ? .on : .off
            return
        }

        // Move everything up by hand, with autoresizing off so the resize
        // doesn't move anything a second time.
        let autoresizes = content.autoresizesSubviews
        content.autoresizesSubviews = false
        for view in content.subviews { view.frame.origin.y += stripHeight }
        var frame = window.frame
        frame.size.height += stripHeight
        frame.origin.y -= stripHeight
        window.setFrame(frame, display: false)
        content.autoresizesSubviews = autoresizes

        let separator = NSBox(frame: NSRect(x: 20, y: stripHeight - 1, width: content.bounds.width - 40, height: 1))
        separator.boxType = .separator
        separator.autoresizingMask = [.width]
        content.addSubview(separator)

        let checkbox = NSButton(checkboxWithTitle: "Open Screen Savior at login",
                                target: Handler.shared, action: #selector(Handler.toggled(_:)))
        checkbox.identifier = checkboxID
        checkbox.state = isEnabled ? .on : .off
        checkbox.sizeToFit()
        checkbox.frame.origin = NSPoint(x: 20, y: (stripHeight - checkbox.frame.height) / 2)
        content.addSubview(checkbox)
    }

    private final class Handler: NSObject {
        static let shared = Handler()

        @objc func toggled(_ sender: NSButton) {
            let service = SMAppService.mainApp
            do {
                if sender.state == .on {
                    try service.register()
                } else {
                    try service.unregister()
                }
            } catch {
                let alert = NSAlert(error: error)
                alert.messageText = sender.state == .on
                    ? "Screen Savior couldn't be added to your login items."
                    : "Screen Savior couldn't be removed from your login items."
                alert.runModal()
            }
            if service.status == .requiresApproval {
                // macOS wants the user to allow it in System Settings first.
                SMAppService.openSystemSettingsLoginItems()
            }
            sender.state = OpenAtLogin.isEnabled ? .on : .off
        }
    }
}
