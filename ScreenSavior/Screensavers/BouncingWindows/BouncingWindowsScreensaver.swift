import Cocoa

/// The Bouncing Windows screensaver module: bounces your real open
/// windows around the screen, DVD-logo style.
final class BouncingWindowsScreensaver: Screensaver {

    let kind: ScreensaverKind = .bouncingWindows
    let hasConfigureSheet = true
    let needsScreenRecordingPermission = true

    private let settings = BouncingWindowsSettings.shared

    func makeConfigureWindow(onSave: @escaping () -> Void) -> NSWindow? {
        BouncingWindowsConfigureSheetController.shared.makeWindow(onSave: onSave)
    }

    func makeOverlayView(frame: NSRect) -> ScreensaverOverlayView {
        BouncingWindowsOverlayView(frame: frame)
    }

    func configureAndStart(_ view: ScreensaverOverlayView, screen: NSScreen) async throws {
        guard let view = view as? BouncingWindowsOverlayView else { return }

        let backgroundMode = settings.backgroundMode
        let result = try await WindowCaptureService.captureEverything(for: screen, captureBackground: backgroundMode == .desktop)
        guard !result.windows.isEmpty else { throw ScreensaverError.nothingToShow }

        await MainActor.run {
            view.speedMultiplier = settings.speedMultiplier
            switch backgroundMode {
            case .desktop:
                view.setBackgroundImage(result.backgroundImage)
            case .color:
                view.setBackgroundColor(settings.backgroundColor.cgColor)
            }
            view.configure(with: result.windows, screenFrame: screen.frame)
        }
    }
}
