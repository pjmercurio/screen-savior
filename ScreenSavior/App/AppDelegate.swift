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
    /// Holding Option keeps the screensaver up; held for `pinHoldSeconds`
    /// it stays up after release ("pinned", e.g. for taking screenshots)
    /// until Option is pressed again.
    private var optionDownSince: CFTimeInterval?
    private var isPinned = false
    /// Key events at or before this time don't end the screensaver.
    private var keyBaseline: CFTimeInterval = 0
    private static let pinHoldSeconds: CFTimeInterval = 1.0

    /// True while input should be ignored instead of ending the screensaver.
    private var inputSuppressed: Bool {
        isCapturing || isPinned || NSEvent.modifierFlags.contains(.option)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory) // no Dock icon, no app menu (belt-and-suspenders with LSUIElement)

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
        NSCursor.hide()
        startKeyWatch()
    }

    // MARK: Key press → end immediately

    private func startKeyWatch() {
        stopKeyWatch()
        shownAt = CACurrentMediaTime()
        keyBaseline = shownAt
        optionDownSince = nil
        isPinned = false
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self] event in
            guard let self, !self.sessions.isEmpty else { return event }
            // Option itself is handled by the poll (hold to pin, tap to end).
            let isOption = event.type == .flagsChanged && (event.keyCode == 58 || event.keyCode == 61)
            if !isOption && !self.inputSuppressed { self.killAll() }
            return nil
        }
        keyPollTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            self?.pollKeys()
        }
    }

    /// Ends the screensaver on any key press since it appeared, except
    /// while Option holds or pins it:
    /// - Option held: everything is ignored.
    /// - Released within `pinHoldSeconds`: a plain key press, so it ends.
    /// - Held longer: pinned, and everything is ignored until Option is
    ///   pressed again, which ends it.
    private func pollKeys() {
        let now = CACurrentMediaTime()
        if NSEvent.modifierFlags.contains(.option) {
            if optionDownSince == nil {
                if isPinned { killAll(); return }
                optionDownSince = now
            }
            if let since = optionDownSince, now - since >= Self.pinHoldSeconds { isPinned = true }
            keyBaseline = now
            return
        }
        if let since = optionDownSince {
            optionDownSince = nil
            if !isPinned && now - since < Self.pinHoldSeconds { killAll(); return }
        }
        if isPinned || isCapturing {
            keyBaseline = now
            return
        }
        let sinceKey = min(CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown),
                           CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .flagsChanged))
        if now - sinceKey > keyBaseline + 0.05 { killAll() }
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
        NSCursor.unhide()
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

        NSCursor.unhide()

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
