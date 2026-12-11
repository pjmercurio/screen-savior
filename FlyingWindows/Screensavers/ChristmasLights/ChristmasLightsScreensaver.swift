import Cocoa

/// The "Christmas Lights" screensaver module: takes one screenshot of the
/// screen exactly as it looks right now, dims it, and strings old-fashioned
/// C9 Christmas lights around the edges whose colored glow lights up the
/// dimmed screen beneath them.
final class ChristmasLightsScreensaver: Screensaver {

    let kind: ScreensaverKind = .christmasLights
    let hasConfigureSheet = true
    let needsScreenRecordingPermission = true

    func makeConfigureWindow(onSave: @escaping () -> Void) -> NSWindow? {
        ChristmasLightsConfigureSheetController.shared.makeWindow(onSave: onSave)
    }

    func makeOverlayView(frame: NSRect) -> ScreensaverOverlayView {
        ChristmasLightsOverlayView(frame: frame)
    }

    func configureAndStart(_ view: ScreensaverOverlayView, screen: NSScreen) async throws {
        guard let view = view as? ChristmasLightsOverlayView else { return }

        guard let screenshot = await DesktopBackgroundCapture.captureExactScreen(for: screen) else {
            throw ScreensaverError.nothingToShow
        }

        await MainActor.run {
            view.configure(screenshot: screenshot, notch: Self.notch(of: screen))
        }
    }

    /// The camera notch, as a fraction of the screen (origin top-left), or
    /// nil for screens without one: the gap between the two usable areas
    /// either side of it, as deep as the top safe-area inset. (Water Tank
    /// uses it too.)
    static func notch(of screen: NSScreen) -> CGRect? {
        let depth = screen.safeAreaInsets.top
        guard depth > 0, let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea else { return nil }
        let frame = screen.frame
        // The left area always starts at the screen's left edge, so measure from there.
        let minX = left.maxX - left.minX, maxX = right.minX - left.minX
        guard maxX > minX, frame.width > 0, frame.height > 0 else { return nil }
        return CGRect(x: minX / frame.width, y: 0, width: (maxX - minX) / frame.width, height: depth / frame.height)
    }
}
