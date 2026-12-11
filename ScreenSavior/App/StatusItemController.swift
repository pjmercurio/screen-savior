import Cocoa

/// The app's entire visible footprint: a menu bar icon with Start Now, a
/// screensaver picker, Options for whichever one is selected, an idle
/// timeout picker, and Quit. No Dock icon, no windows otherwise.
final class StatusItemController {

    private let statusItem: NSStatusItem
    private let idleTimeoutOptions: [(label: String, seconds: TimeInterval)] = [
        ("1 minute", 60), ("3 minutes", 180), ("5 minutes", 300),
        ("10 minutes", 600), ("15 minutes", 900), ("30 minutes", 1800)
    ]

    var onStartNow: (() -> Void)?
    var onQuit: (() -> Void)?
    var onIdleTimeoutChanged: ((TimeInterval) -> Void)?
    var onOptionsClicked: (() -> Void)?

    init() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            // A screen with a swirl on it (one-color template, tinted by the menu bar).
            let icon = NSImage(named: "StatusBarIcon")
            icon?.isTemplate = true
            icon?.accessibilityDescription = "Screen Savior"
            button.image = icon ?? NSImage(systemSymbolName: "rectangle.3.group.bubble.left",
                                           accessibilityDescription: "Screen Savior")
        }
        statusItem.menu = buildMenu()
    }

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()
        // Otherwise AppKit auto-re-enables any item whose target responds
        // to its action, overriding the manual isEnabled below.
        menu.autoenablesItems = false

        let startItem = NSMenuItem(title: "Start Now", action: #selector(startNowClicked), keyEquivalent: "")
        startItem.image = NSImage(systemSymbolName: "play.fill", accessibilityDescription: nil)
        startItem.target = self
        menu.addItem(startItem)
        
        let timeoutParent = NSMenuItem(title: "Start After", action: nil, keyEquivalent: "")
        timeoutParent.image = NSImage(systemSymbolName: "clock", accessibilityDescription: nil)
        let timeoutMenu = NSMenu()
        let currentTimeout = AppSettings.shared.idleTimeoutSeconds
        for option in idleTimeoutOptions {
            let item = NSMenuItem(title: option.label, action: #selector(timeoutClicked(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = option.seconds
            item.state = (option.seconds == currentTimeout) ? .on : .off
            timeoutMenu.addItem(item)
        }
        menu.setSubmenu(timeoutMenu, for: timeoutParent)
        menu.addItem(timeoutParent)

        menu.addItem(.separator())

        // Screensaver picker
        let screensaverParent = NSMenuItem(title: "Screensaver", action: nil, keyEquivalent: "")
        // A monitor with the menu bar icon's swirl on it.
        let screensaverIcon = NSImage(named: "ScreensaverMenuIcon")
        screensaverIcon?.isTemplate = true
        screensaverParent.image = screensaverIcon ?? NSImage(systemSymbolName: "sparkles.tv", accessibilityDescription: nil)
        let screensaverMenu = NSMenu()
        let currentKind = AppSettings.shared.selectedScreensaver
        let isRandom = AppSettings.shared.randomScreensaver
        let alphabetical = ScreensaverKind.visibleCases.sorted {
            $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending
        }
        for kind in alphabetical {
            let item = NSMenuItem(title: kind.displayName, action: #selector(screensaverClicked(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = kind.rawValue
            item.state = (!isRandom && kind == currentKind) ? .on : .off
            item.image = kind.menuIcon
            screensaverMenu.addItem(item)
        }

        screensaverMenu.addItem(.separator())

        let randomItem = NSMenuItem(title: "Random", action: #selector(randomClicked), keyEquivalent: "")
        randomItem.target = self
        randomItem.state = isRandom ? .on : .off
        randomItem.image = NSImage(systemSymbolName: "shuffle", accessibilityDescription: "Random")
        screensaverMenu.addItem(randomItem)
        menu.setSubmenu(screensaverMenu, for: screensaverParent)
        menu.addItem(screensaverParent)

        // Options… — specific to whichever screensaver is currently selected
        let optionsItem = NSMenuItem(title: "Options…", action: #selector(optionsClicked), keyEquivalent: "")
        optionsItem.image = NSImage(systemSymbolName: "gear", accessibilityDescription: nil)
        optionsItem.target = self
        // Options are per-screensaver, so there's nothing to configure for Random.
        optionsItem.isEnabled = !isRandom && ScreensaverRegistry.module(for: currentKind).hasConfigureSheet
        menu.addItem(optionsItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Quit Screen Savior", action: #selector(quitClicked), keyEquivalent: "q")
        quitItem.image = NSImage(systemSymbolName: "x.square", accessibilityDescription: nil)
        quitItem.target = self
        menu.addItem(quitItem)

        return menu
    }

    @objc private func startNowClicked() {
        onStartNow?()
    }

    @objc private func screensaverClicked(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let kind = ScreensaverKind(rawValue: raw) else { return }
        AppSettings.shared.selectedScreensaver = kind
        AppSettings.shared.randomScreensaver = false
        if kind == .photoMosaic {
            PhotoMosaicLibrary.shared.refreshIfNeeded()
        }
        statusItem.menu = buildMenu() // rebuild so the checkmark and Options enabled-state refresh
    }

    @objc private func randomClicked() {
        AppSettings.shared.randomScreensaver = true
        PhotoMosaicLibrary.shared.refreshIfNeeded()
        statusItem.menu = buildMenu()
    }

    @objc private func optionsClicked() {
        onOptionsClicked?()
    }

    @objc private func timeoutClicked(_ sender: NSMenuItem) {
        guard let seconds = sender.representedObject as? TimeInterval else { return }
        AppSettings.shared.idleTimeoutSeconds = seconds
        onIdleTimeoutChanged?(seconds)
        statusItem.menu = buildMenu()
    }

    @objc private func quitClicked() {
        onQuit?()
    }
}
