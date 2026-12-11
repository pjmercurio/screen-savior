import Cocoa

/// The "Hills" screensaver module: a Metal-rendered flythrough over
/// procedural rolling terrain, ported from the classic OpenGL screensaver
/// of the same name.
final class HillsScreensaver: Screensaver {

    let kind: ScreensaverKind = .hills
    let hasConfigureSheet = true
    let needsScreenRecordingPermission = false

    func makeConfigureWindow(onSave: @escaping () -> Void) -> NSWindow? {
        HillsConfigureSheetController.shared.makeWindow(onSave: onSave)
    }

    func makeOverlayView(frame: NSRect) -> ScreensaverOverlayView {
        HillsOverlayView(frame: frame)
    }

    func configureAndStart(_ view: ScreensaverOverlayView, screen: NSScreen) async throws {
        guard let view = view as? HillsOverlayView else { return }
        await MainActor.run {
            view.configure()
        }
    }
}
