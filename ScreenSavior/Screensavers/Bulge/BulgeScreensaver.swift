import Cocoa

/// The "Bulge" screensaver module: takes one screenshot of the screen
/// exactly as currently displayed (every open window included, unlike
/// `DesktopBackgroundCapture`'s deliberately window-free capture), then
/// bounces a lens-like bulge distortion across it.
final class BulgeScreensaver: Screensaver {

    let kind: ScreensaverKind = .bulge
    let hasConfigureSheet = true
    let needsScreenRecordingPermission = true

    private let settings = BulgeSettings.shared

    func makeConfigureWindow(onSave: @escaping () -> Void) -> NSWindow? {
        BulgeConfigureSheetController.shared.makeWindow(onSave: onSave)
    }

    func makeOverlayView(frame: NSRect) -> ScreensaverOverlayView {
        BulgeOverlayView(frame: frame)
    }

    func configureAndStart(_ view: ScreensaverOverlayView, screen: NSScreen) async throws {
        guard let view = view as? BulgeOverlayView else { return }

        guard let screenshot = await DesktopBackgroundCapture.captureExactScreen(for: screen) else {
            throw ScreensaverError.nothingToShow
        }

        await MainActor.run {
            view.speedMultiplier = settings.speedMultiplier
            view.configure(screenshot: screenshot, screenFrame: screen.frame)
        }
    }
}
