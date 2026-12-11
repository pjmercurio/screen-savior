import Cocoa

/// The "Bouncing Windows" screensaver module (`flyingWindows` in code and
/// saved settings, its original name): bounces your real open
/// windows around the screen, DVD-logo style.
final class FlyingWindowsScreensaver: Screensaver {

    let kind: ScreensaverKind = .flyingWindows
    let hasConfigureSheet = true
    let needsScreenRecordingPermission = true

    private let settings = FlyingWindowsSettings.shared

    func makeConfigureWindow(onSave: @escaping () -> Void) -> NSWindow? {
        FlyingWindowsConfigureSheetController.shared.makeWindow(onSave: onSave)
    }

    func makeOverlayView(frame: NSRect) -> ScreensaverOverlayView {
        FlyingWindowsOverlayView(frame: frame)
    }

    func configureAndStart(_ view: ScreensaverOverlayView, screen: NSScreen) async throws {
        guard let view = view as? FlyingWindowsOverlayView else { return }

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
