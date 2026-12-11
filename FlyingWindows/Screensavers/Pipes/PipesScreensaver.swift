import Cocoa

/// The "Pipes" screensaver module: the classic 3D pipes — lit tubes with
/// rounded elbows growing through a grid of cells in random directions,
/// several colors at a time, fading to black and starting over.
final class PipesScreensaver: Screensaver {

    let kind: ScreensaverKind = .pipes
    let hasConfigureSheet = true
    let needsScreenRecordingPermission = false

    func makeConfigureWindow(onSave: @escaping () -> Void) -> NSWindow? {
        PipesConfigureSheetController.shared.makeWindow(onSave: onSave)
    }

    func makeOverlayView(frame: NSRect) -> ScreensaverOverlayView {
        PipesOverlayView(frame: frame)
    }

    func configureAndStart(_ view: ScreensaverOverlayView, screen: NSScreen) async throws {
        guard let view = view as? PipesOverlayView else { return }
        await MainActor.run {
            view.configure()
        }
    }
}
