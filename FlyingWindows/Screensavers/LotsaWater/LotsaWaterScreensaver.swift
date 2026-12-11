import Cocoa

/// The "Lotsa Water" screensaver module: takes one screenshot of the
/// screen exactly as currently displayed, then ripples it like the
/// surface of a pool — random drips landing over time, refracting and
/// shading the screenshot underneath. Ported from the original LotsaWater
/// screensaver's real wave-equation solver — see `WaterSurface`.
final class LotsaWaterScreensaver: Screensaver {

    let kind: ScreensaverKind = .lotsaWater
    let hasConfigureSheet = true
    let needsScreenRecordingPermission = true

    func makeConfigureWindow(onSave: @escaping () -> Void) -> NSWindow? {
        LotsaWaterConfigureSheetController.shared.makeWindow(onSave: onSave)
    }

    func makeOverlayView(frame: NSRect) -> ScreensaverOverlayView {
        LotsaWaterOverlayView(frame: frame)
    }

    func configureAndStart(_ view: ScreensaverOverlayView, screen: NSScreen) async throws {
        guard let view = view as? LotsaWaterOverlayView else { return }

        guard let screenshot = await DesktopBackgroundCapture.captureExactScreen(for: screen) else {
            throw ScreensaverError.nothingToShow
        }

        await MainActor.run {
            view.configure(screenshot: screenshot, screenFrame: screen.frame)
        }
    }
}
