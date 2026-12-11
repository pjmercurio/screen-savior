import Cocoa

/// The "Photo Tower" screensaver module: assembles photos from a
/// user-chosen folder into a rotating skyscraper, scattering and
/// reassembling periodically.
final class PhotoTowerScreensaver: Screensaver {

    let kind: ScreensaverKind = .photoTower
    let hasConfigureSheet = true
    let needsScreenRecordingPermission = false

    private let settings = PhotoTowerSettings.shared

    func makeConfigureWindow(onSave: @escaping () -> Void) -> NSWindow? {
        PhotoTowerConfigureSheetController.shared.makeWindow(onSave: onSave)
    }

    func makeOverlayView(frame: NSRect) -> ScreensaverOverlayView {
        PhotoTowerOverlayView(frame: frame)
    }

    func configureAndStart(_ view: ScreensaverOverlayView, screen: NSScreen) async throws {
        guard let view = view as? PhotoTowerOverlayView else { return }

        await MainActor.run {
            view.speedMultiplier = settings.speedMultiplier
            view.setBackgroundGradient(colors: PhotoTowerOverlayView.backgroundGradientColors)
            view.configure(screenFrame: screen.frame)
        }
    }
}
