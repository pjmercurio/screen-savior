import Cocoa

/// The "Maze" screensaver module: a first-person walk through random
/// brick mazes, with spinning items along the way and a smiley at the exit.
final class MazeScreensaver: Screensaver {

    let kind: ScreensaverKind = .maze
    let hasConfigureSheet = true
    let needsScreenRecordingPermission = false

    func makeConfigureWindow(onSave: @escaping () -> Void) -> NSWindow? {
        MazeConfigureSheetController.shared.makeWindow(onSave: onSave)
    }

    func makeOverlayView(frame: NSRect) -> ScreensaverOverlayView {
        MazeOverlayView(frame: frame)
    }

    func configureAndStart(_ view: ScreensaverOverlayView, screen: NSScreen) async throws {
        guard let view = view as? MazeOverlayView else { return }
        await MainActor.run { view.configure() }
    }
}
