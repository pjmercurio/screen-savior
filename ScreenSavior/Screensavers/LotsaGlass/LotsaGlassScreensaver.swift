import Cocoa

/// The "Lotsa Glass" screensaver module: a Metal port of the classic
/// LotsaGlass screensaver from c3.cx — a tumbling, morphing blob of
/// refractive glass over black.
final class LotsaGlassScreensaver: Screensaver {

    let kind: ScreensaverKind = .lotsaGlass
    let hasConfigureSheet = true
    let needsScreenRecordingPermission = false

    func makeConfigureWindow(onSave: @escaping () -> Void) -> NSWindow? {
        LotsaGlassConfigureSheetController.shared.makeWindow(onSave: onSave)
    }

    func makeOverlayView(frame: NSRect) -> ScreensaverOverlayView {
        LotsaGlassOverlayView(frame: frame)
    }

    func configureAndStart(_ view: ScreensaverOverlayView, screen: NSScreen) async throws {
        guard let view = view as? LotsaGlassOverlayView else { return }
        await MainActor.run {
            view.configure()
        }
    }
}
