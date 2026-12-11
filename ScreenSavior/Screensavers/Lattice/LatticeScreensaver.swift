import Cocoa

/// The "Lattice" screensaver module: a Metal-rendered flythrough of an
/// infinite grid of torus clusters, ported from Terence Welsh's classic
/// "Really Slick" OpenGL screensaver of the same name.
final class LatticeScreensaver: Screensaver {

    let kind: ScreensaverKind = .lattice
    let hasConfigureSheet = true
    let needsScreenRecordingPermission = false

    func makeConfigureWindow(onSave: @escaping () -> Void) -> NSWindow? {
        LatticeConfigureSheetController.shared.makeWindow(onSave: onSave)
    }

    func makeOverlayView(frame: NSRect) -> ScreensaverOverlayView {
        LatticeOverlayView(frame: frame)
    }

    func configureAndStart(_ view: ScreensaverOverlayView, screen: NSScreen) async throws {
        guard let view = view as? LatticeOverlayView else { return }
        await MainActor.run {
            view.configure()
        }
    }
}
