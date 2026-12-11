import Cocoa

/// The "Water Tank" screensaver module: takes one screenshot of the screen
/// exactly as it looks right now and fills it, like a glass tank, with
/// clear water poured in from above: waves, caustics, bubbles and the
/// screen bent by the water, then drains it and fills it again.
final class WaterTankScreensaver: Screensaver {

    let kind: ScreensaverKind = .waterTank
    let hasConfigureSheet = true
    let needsScreenRecordingPermission = true

    func makeConfigureWindow(onSave: @escaping () -> Void) -> NSWindow? {
        WaterTankConfigureSheetController.shared.makeWindow(onSave: onSave)
    }

    func makeOverlayView(frame: NSRect) -> ScreensaverOverlayView {
        WaterTankOverlayView(frame: frame)
    }

    func configureAndStart(_ view: ScreensaverOverlayView, screen: NSScreen) async throws {
        guard let view = view as? WaterTankOverlayView else { return }

        guard let screenshot = await DesktopBackgroundCapture.captureExactScreen(for: screen) else {
            throw ScreensaverError.nothingToShow
        }

        await MainActor.run {
            view.configure(screenshot: screenshot, notch: ChristmasLightsScreensaver.notch(of: screen))
        }
    }
}
