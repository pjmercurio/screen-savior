import Cocoa
import ScreenCaptureKit

final class AppDelegate: NSObject, NSApplicationDelegate {

    private var statusItemController: StatusItemController!
    private var idleMonitor: IdleMonitor!

    /// One overlay per display while the screensaver is showing.
    private struct OverlaySession {
        let window: OverlayWindow
        let view: ScreensaverOverlayView
        let screen: NSScreen
    }

    private var sessions: [OverlaySession] = []
    private var hasWoken = false
    private var sessionsStillReturning = 0
    /// Whichever app was frontmost right before the screensaver took over,
    /// so `releaseControlImmediately` can hand keyboard focus straight
    /// back to it on wake instead of leaving the (now-decorative) overlay
    /// window as key.
    private var previousFrontmostApp: NSRunningApplication?
    /// Any key press ends the screensaver at once: a local monitor while the
    /// overlay is key, plus a poll of the system's last-keystroke time (no
    /// Input Monitoring permission needed) in case another app kept focus.
    private var keyMonitor: Any?
    private var keyPollTimer: Timer?
    private var shownAt: CFTimeInterval = 0
    private var isDismissing = false
    /// Debug screenshot mode: wake input is ignored until the capture is saved.
    private var isCapturing = false
    /// Command-key handling (see `pollKeys`): a lone tap ends the
    /// screensaver, a combination such as ⌘⇧3 never does, and holding it
    /// alone for `pinHoldSeconds` pins the screensaver up (for taking
    /// screenshots) until the next lone tap.
    private var commandDownSince: CFTimeInterval?
    /// Another key or modifier was pressed while Command was down.
    private var commandChord = false
    /// After a chord, until its other modifiers are released too.
    private var chordTail = false
    private var isPinned = false
    /// Key events at or before this time don't end the screensaver.
    private var keyBaseline: CFTimeInterval = 0
    private static let pinHoldSeconds: CFTimeInterval = 1.0
    private static let chordModifiers: NSEvent.ModifierFlags = [.shift, .control, .option]

    /// True while input should be ignored instead of ending the screensaver.
    private var inputSuppressed: Bool {
        isCapturing || isPinned || chordTail || NSEvent.modifierFlags.contains(.command)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory) // no Dock icon, no app menu (belt-and-suspenders with LSUIElement)

        #if DEBUG
        // `-exportFish <folder>` writes Water Tank's built-in fish out as 3D
        // files and quits (see scripts/fish_browser.py).
        if let folder = UserDefaults.standard.string(forKey: "exportFish") {
            do {
                try WaterTankFishExport.export(to: URL(fileURLWithPath: folder))
                exit(0)
            } catch {
                NSLog("Screen Savior: fish export failed: \(error)")
                exit(1)
            }
        }
        #endif

        statusItemController = StatusItemController()
        statusItemController.onStartNow = { [weak self] in self?.beginScreensaver() }
        statusItemController.onQuit = { NSApp.terminate(nil) }
        statusItemController.onIdleTimeoutChanged = { [weak self] seconds in
            self?.idleMonitor.updateThreshold(seconds)
        }
        statusItemController.onOptionsClicked = { [weak self] in self?.showOptions() }

        idleMonitor = IdleMonitor(thresholdSeconds: AppSettings.shared.idleTimeoutSeconds)
        idleMonitor.onIdleThresholdReached = { [weak self] in self?.beginScreensaver() }
        idleMonitor.start()

        // Keep Photo Mosaic's photo database fresh in the background if it
        // might be shown (never prompts for Photos access).
        if AppSettings.shared.randomScreensaver || AppSettings.shared.selectedScreensaver == .photoMosaic {
            PhotoMosaicLibrary.shared.refreshIfNeeded()
        }

        #if DEBUG
        startCaptureIfRequested()
        snapshotOptionsIfRequested()
        #endif
    }

    #if DEBUG
    /// For README screenshots, debug builds only:
    /// `-selectedScreensaver <kind> -randomScreensaver NO -captureOutput <file.png> [-captureDelay <seconds>]`
    /// starts that screensaver at once, saves the main display as a PNG
    /// after the delay, and quits. Launch arguments don't touch saved settings.
    private func startCaptureIfRequested() {
        guard let output = UserDefaults.standard.string(forKey: "captureOutput") else { return }
        let delay = UserDefaults.standard.object(forKey: "captureDelay") == nil
            ? 8 : UserDefaults.standard.double(forKey: "captureDelay")
        isCapturing = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            self?.beginScreensaver()
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                Task { @MainActor in
                    if let screen = NSScreen.screens.first(where: { $0.frame.origin == .zero }) ?? NSScreen.main,
                       let image = await DesktopBackgroundCapture.captureExactScreen(for: screen),
                       let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) {
                        try? data.write(to: URL(fileURLWithPath: output))
                    } else {
                        NSLog("Screen Savior: capture failed")
                    }
                    exit(0)
                }
            }
        }
    }

    /// For checking layouts, debug builds only:
    /// `-selectedScreensaver <kind> -optionsSnapshot <file.png>` opens that
    /// screensaver's Options window, saves its contents as a PNG, and quits.
    private func snapshotOptionsIfRequested() {
        guard let output = UserDefaults.standard.string(forKey: "optionsSnapshot") else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.showOptions()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                if let content = NSApp.windows.first(where: { $0.isVisible && $0.title.contains("Options") || $0.isKeyWindow })?.contentView,
                   let rep = content.bitmapImageRepForCachingDisplay(in: content.bounds) {
                    content.cacheDisplay(in: content.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: output))
                } else {
                    NSLog("Screen Savior: no Options window to snapshot")
                }
                exit(0)
            }
        }
    }
    #endif

    // MARK: Permission

    private func ensureScreenRecordingPermission() {
        guard !CGPreflightScreenCaptureAccess() else { return }

        let granted = CGRequestScreenCaptureAccess()
        guard !granted else { return }

        let alert = NSAlert()
        alert.messageText = "Screen Recording Permission Needed"
        alert.informativeText = "Screen Savior needs Screen Recording access to capture your screen and open windows "
            + "(for Bouncing Windows, Bulge, Lotsa Water and others). "
            + "Grant it in System Settings → Privacy & Security → Screen Recording, then quit and reopen Screen Savior."
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Later")
        if alert.runModal() == .alertFirstButtonReturn {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
        }
    }

    // MARK: Options

    private func showOptions() {
        let module = ScreensaverRegistry.module(for: AppSettings.shared.selectedScreensaver)
        guard let window = module.makeConfigureWindow(onSave: {}) else { return }
        OpenAtLogin.addCheckbox(to: window)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    // MARK: Screensaver lifecycle

    private func beginScreensaver() {
        guard sessions.isEmpty else { return } // already showing

        let kind = screensaverKindForThisSession()
        let module = ScreensaverRegistry.module(for: kind)

        // Only screensavers that actually capture the screen need this —
        // don't prompt for it if the user only ever uses one that doesn't.
        if module.needsScreenRecordingPermission, !CGPreflightScreenCaptureAccess() {
            ensureScreenRecordingPermission()
            return
        }

        guard let primary = NSScreen.screens.first(where: { $0.frame.origin == .zero }) ?? NSScreen.main else { return }
        let screens = AppSettings.shared.allDisplays
            ? [primary] + NSScreen.screens.filter { $0 != primary }
            : [primary]

        previousFrontmostApp = NSWorkspace.shared.frontmostApplication
        hasWoken = false

        // View construction happens synchronously, on the main thread,
        // right here — only the data setup below (`configureAndStart`) is
        // async, keeping all NSView/CALayer work on the main thread. Every
        // display runs its own copy of the same screensaver.
        sessions = screens.map { screen in
            let window = OverlayWindow(screen: screen)
            window.acceptsMouseMovedEvents = true
            let view = module.makeOverlayView(frame: NSRect(origin: .zero, size: screen.frame.size))
            window.contentView = view
            return OverlaySession(window: window, view: view, screen: screen)
        }
        let pending = sessions

        Task { @MainActor in
            // One display at a time, and none shown until all are ready, so
            // screensavers that capture the screen never capture an overlay.
            var ready: [OverlaySession] = []
            for session in pending {
                do {
                    try await module.configureAndStart(session.view, screen: session.screen)
                    ready.append(session)
                } catch {
                    NSLog("Screen Savior: could not start \(kind.displayName) on \(session.screen.localizedName): \(error)")
                }
            }
            self.show(ready, of: pending)
        }
    }

    private func show(_ ready: [OverlaySession], of all: [OverlaySession]) {
        let readyViews = Set(ready.map { ObjectIdentifier($0.view) })
        for session in all where !readyViews.contains(ObjectIdentifier(session.view)) {
            session.window.orderOut(nil)
        }
        sessions = ready
        guard let main = ready.first else {
            idleMonitor.resetIdleTracking()
            return
        }

        sessionsStillReturning = ready.count
        for session in ready {
            session.view.onWake = { [weak self] in self?.wakeAll() }
            session.view.onFinishedReturning = { [weak self] in self?.sessionFinishedReturning() }
        }
        NSApp.activate(ignoringOtherApps: true)
        for session in ready { session.window.orderFrontRegardless() }
        main.window.makeKeyAndOrderFront(nil)
        main.window.makeFirstResponder(main.view)
        CursorHider.hide()
        startKeyWatch()
    }

    // MARK: Key press → end immediately

    private func startKeyWatch() {
        stopKeyWatch()
        shownAt = CACurrentMediaTime()
        keyBaseline = shownAt
        commandDownSince = nil
        commandChord = false
        chordTail = false
        isPinned = false
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self] event in
            guard let self, !self.sessions.isEmpty else { return event }
            // Modifier changes are left to the poll, which tells a lone
            // tap from a ⌘ combination or hold.
            if event.type == .keyDown && !self.inputSuppressed { self.killAll() }
            return nil
        }
        keyPollTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            self?.pollKeys()
        }
    }

    /// Ends the screensaver on any key press since it appeared, except for
    /// Command:
    /// - Held: everything is ignored.
    /// - Tapped on its own (released within `pinHoldSeconds`): it ends.
    /// - Used in a combination (⌘⇧3 and so on): never ends it, including
    ///   the other modifiers' release afterwards.
    /// - Held on its own for `pinHoldSeconds`: pinned, and everything is
    ///   ignored until the next lone tap.
    private func pollKeys() {
        let now = CACurrentMediaTime()
        let flags = NSEvent.modifierFlags
        let lastKeyDown = now - CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown)

        if flags.contains(.command) {
            if commandDownSince == nil {
                commandDownSince = now
                commandChord = false
            }
            if let since = commandDownSince {
                if !flags.isDisjoint(with: Self.chordModifiers) || lastKeyDown > since { commandChord = true }
                if !commandChord && now - since >= Self.pinHoldSeconds { isPinned = true }
            }
            keyBaseline = now
            return
        }
        if let since = commandDownSince {
            commandDownSince = nil
            if !commandChord && now - since < Self.pinHoldSeconds {
                killAll()
                return
            }
            chordTail = commandChord
        }
        if chordTail {
            if flags.isDisjoint(with: Self.chordModifiers) { chordTail = false }
            keyBaseline = now
            return
        }
        if isPinned || isCapturing {
            keyBaseline = now
            return
        }
        let lastKey = max(lastKeyDown,
                          now - CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .flagsChanged))
        if lastKey > keyBaseline + 0.05 { killAll() }
    }

    private func stopKeyWatch() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        keyPollTimer?.invalidate()
        keyPollTimer = nil
    }

    /// Ends the screensaver on every display right away, skipping any wrap-up animation.
    private func killAll() {
        if isCapturing { return }
        isPinned = false
        chordTail = false
        stopKeyWatch()
        guard !sessions.isEmpty else { return }
        if !hasWoken {
            hasWoken = true
            releaseControlImmediately()
            for session in sessions { session.view.triggerReturn() }
        }
        dismissOverlay()
    }

    /// Waking on any display wakes them all.
    private func wakeAll() {
        if inputSuppressed { return }
        guard !hasWoken else { return }
        hasWoken = true
        releaseControlImmediately()
        for session in sessions { session.view.triggerReturn() }
    }

    private func sessionFinishedReturning() {
        sessionsStillReturning -= 1
        if sessionsStillReturning <= 0 { dismissOverlay() }
    }

    /// The selected screensaver, or — in Random mode — a random one. Random
    /// skips screensavers needing Screen Recording access while it hasn't
    /// been granted (so it doesn't keep interrupting with the permission
    /// prompt), unless that would leave nothing to pick from.
    private func screensaverKindForThisSession() -> ScreensaverKind {
        guard AppSettings.shared.randomScreensaver else { return AppSettings.shared.selectedScreensaver }

        let hasScreenRecording = CGPreflightScreenCaptureAccess()
        let usable = ScreensaverKind.visibleCases.filter {
            let module = ScreensaverRegistry.module(for: $0)
            return module.isReadyToShow && (hasScreenRecording || !module.needsScreenRecordingPermission)
        }
        return (usable.isEmpty ? ScreensaverKind.visibleCases : usable).randomElement() ?? AppSettings.shared.selectedScreensaver
    }

    /// Hands control of the system back the instant the user wakes the
    /// screensaver, rather than making them wait out whatever wrap-up
    /// animation the active screensaver plays (e.g. Photo Tower's tiles
    /// flying off-screen, which can take a couple of seconds to look
    /// right). The overlay window stops blocking clicks and reveals
    /// whatever's behind it immediately, and keyboard focus returns to
    /// whichever app was frontmost before the screensaver started — only
    /// the now-harmless decorative animation keeps running until
    /// `dismissOverlay` tears the (fresh, opaque-again-next-time) window
    /// down for good.
    private func releaseControlImmediately() {
        guard !sessions.isEmpty else { return }
        CursorHider.show()
        for session in sessions {
            session.window.ignoresMouseEvents = true
            session.window.isOpaque = false
            session.window.backgroundColor = .clear
            session.view.revealThroughBackground()
        }
        idleMonitor.resetIdleTracking()
        previousFrontmostApp?.activate(options: [])
    }

    private func dismissOverlay() {
        stopKeyWatch()
        let windows = sessions.map(\.window)
        guard !windows.isEmpty, !isDismissing else { return }
        isDismissing = true

        CursorHider.show()

        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.5
            for window in windows { window.animator().alphaValue = 0 }
        }, completionHandler: { [weak self] in
            for window in windows {
                window.orderOut(nil)
                window.alphaValue = 1 // reset for next time
            }
            self?.sessions = []
            self?.isDismissing = false
            self?.idleMonitor.resetIdleTracking()
        })
    }
}

/// Hides the cursor while a screensaver runs, even if Screen Savior can't
/// become the active app. `NSCursor.hide()` only works for the active app,
/// and macOS sometimes refuses to activate a menu bar app that starts a
/// screensaver from the background, which left the cursor showing. The
/// window server's "SetsCursorInBackground" connection property lets the
/// hide work either way; if it ever goes away, this falls back to the
/// ordinary hide, which still works whenever activation succeeds.
///
/// macOS also shows the cursor again whenever another app comes to the
/// front, which a notification or another app can do mid-screensaver, so
/// each switch hides it again.
enum CursorHider {
    private static var hidden = false
    private static var appSwitchObserver: NSObjectProtocol?

    static func hide() {
        guard !hidden else { return }
        hidden = true
        allowHidingInBackground()
        CGDisplayHideCursor(CGMainDisplayID())
        appSwitchObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { _ in
            // Show then hide, so the hide count stays at one.
            CGDisplayShowCursor(CGMainDisplayID())
            CGDisplayHideCursor(CGMainDisplayID())
        }
    }

    static func show() {
        guard hidden else { return }
        hidden = false
        if let appSwitchObserver { NSWorkspace.shared.notificationCenter.removeObserver(appSwitchObserver) }
        appSwitchObserver = nil
        CGDisplayShowCursor(CGMainDisplayID())
    }

    private static let allowHidingInBackground: () -> Void = {
        typealias DefaultConnection = @convention(c) () -> Int32
        typealias SetConnectionProperty = @convention(c) (Int32, Int32, CFString, CFTypeRef) -> Int32
        let handle = UnsafeMutableRawPointer(bitPattern: -2) // RTLD_DEFAULT
        guard let connectionSymbol = dlsym(handle, "_CGSDefaultConnection"),
              let setSymbol = dlsym(handle, "CGSSetConnectionProperty") else { return {} }
        let connection = unsafeBitCast(connectionSymbol, to: DefaultConnection.self)()
        let setProperty = unsafeBitCast(setSymbol, to: SetConnectionProperty.self)
        var done = false
        return {
            guard !done else { return }
            done = true
            _ = setProperty(connection, connection, "SetsCursorInBackground" as CFString, kCFBooleanTrue)
        }
    }()
}
