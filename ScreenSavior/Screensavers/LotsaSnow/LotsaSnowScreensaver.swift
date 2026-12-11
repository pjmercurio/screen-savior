import Cocoa

/// The "Lotsa Snow" screensaver module: a Metal port of the classic
/// LotsaSnow screensaver from c3.cx — every snowflake is grown by a real
/// crystal-growth simulation before it falls, over a coloured sky or,
/// optionally, the desktop itself.
final class LotsaSnowScreensaver: Screensaver {

    let kind: ScreensaverKind = .lotsaSnow
    let hasConfigureSheet = true

    /// Only "Snow falling on desktop" captures the screen.
    var needsScreenRecordingPermission: Bool {
        LotsaSnowSettings.shared.useDesktop
    }

    func makeConfigureWindow(onSave: @escaping () -> Void) -> NSWindow? {
        LotsaSnowConfigureSheetController.shared.makeWindow(onSave: onSave)
    }

    func makeOverlayView(frame: NSRect) -> ScreensaverOverlayView {
        LotsaSnowOverlayView(frame: frame)
    }

    func configureAndStart(_ view: ScreensaverOverlayView, screen: NSScreen) async throws {
        guard let view = view as? LotsaSnowOverlayView else { return }

        // If the screenshot can't be taken, snow over the sky instead.
        var desktop: CGImage?
        if LotsaSnowSettings.shared.useDesktop {
            desktop = await DesktopBackgroundCapture.captureExactScreen(for: screen)
        }

        await MainActor.run {
            view.configure(desktop: desktop)
        }
    }
}
