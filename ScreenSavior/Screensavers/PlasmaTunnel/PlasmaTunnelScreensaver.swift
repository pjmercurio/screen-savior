import Cocoa

/// The "Plasma Tunnel" screensaver module: a Metal port of the classic
/// Plasma Tunnel screensaver by awe^fruitz of dojo — an endless flight
/// down a twisting plasma-textured tube under rippling caustics.
final class PlasmaTunnelScreensaver: Screensaver {

    let kind: ScreensaverKind = .plasmaTunnel
    let hasConfigureSheet = true
    let needsScreenRecordingPermission = false

    func makeConfigureWindow(onSave: @escaping () -> Void) -> NSWindow? {
        PlasmaTunnelConfigureSheetController.shared.makeWindow(onSave: onSave)
    }

    func makeOverlayView(frame: NSRect) -> ScreensaverOverlayView {
        PlasmaTunnelOverlayView(frame: frame)
    }

    func configureAndStart(_ view: ScreensaverOverlayView, screen: NSScreen) async throws {
        guard let view = view as? PlasmaTunnelOverlayView else { return }
        await MainActor.run {
            view.configure()
        }
    }
}
