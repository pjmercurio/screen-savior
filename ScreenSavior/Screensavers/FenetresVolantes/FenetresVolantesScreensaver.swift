import Cocoa
import ScreenCaptureKit

/// The "Fenêtres Volantes" screensaver module: a port of the classic
/// Fenêtres Volantes screensaver (objective-cocoa.org). The screen pulls
/// back into a dark 3D space — the desktop shrinks onto a reflective
/// floor while the frontmost windows peel off and tumble around it — and
/// on wake everything flies straight back into place.
final class FenetresVolantesScreensaver: Screensaver {

    let kind: ScreensaverKind = .fenetresVolantes
    let hasConfigureSheet = true
    let needsScreenRecordingPermission = true

    private let settings = FenetresVolantesSettings.shared

    func makeConfigureWindow(onSave: @escaping () -> Void) -> NSWindow? {
        FenetresVolantesConfigureSheetController.shared.makeWindow(onSave: onSave)
    }

    func makeOverlayView(frame: NSRect) -> ScreensaverOverlayView {
        FenetresVolantesOverlayView(frame: frame)
    }

    func configureAndStart(_ view: ScreensaverOverlayView, screen: NSScreen) async throws {
        guard let view = view as? FenetresVolantesOverlayView else { return }

        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch {
            throw WindowCaptureError.noPermission
        }

        // Screen rect in the window server's global, top-left-origin space.
        let primaryHeight = (NSScreen.screens.first(where: { $0.frame.origin == .zero }) ?? NSScreen.main)?.frame.height ?? screen.frame.maxY
        let screenRect = CGRect(x: screen.frame.minX, y: primaryHeight - screen.frame.maxY,
                                width: screen.frame.width, height: screen.frame.height)

        let ownBundleID = Bundle.main.bundleIdentifier
        let normalWindows = content.windows.filter { $0.isOnScreen && $0.windowLayer == 0 }
        let byID = Dictionary(normalWindows.map { ($0.windowID, $0) }, uniquingKeysWith: { first, _ in first })

        // The window server's own front-to-back order, like the original's
        // NSWindowList(): keep the frontmost few on this screen.
        let frontToBack = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? [])
            .compactMap { ($0[kCGWindowNumber as String] as? NSNumber).flatMap { byID[CGWindowID($0.uint32Value)] } }
            .filter { window in
                guard window.owningApplication?.bundleIdentifier != ownBundleID,
                      window.frame.width >= 40, window.frame.height >= 40 else { return false }
                let visible = window.frame.intersection(screenRect)
                return visible.width * visible.height >= window.frame.width * window.frame.height * 0.5
            }
        let chosen = Array(frontToBack.prefix(settings.windowsNumber))

        let scale = screen.backingScaleFactor
        var windows: [(image: CGImage, frame: FenetresVolantesScene.Window)] = []
        for window in chosen.reversed() {   // back-to-front: the frontmost ends up nearest and drawn last
            let config = SCStreamConfiguration()
            config.width = max(1, Int(window.frame.width * scale))
            config.height = max(1, Int(window.frame.height * scale))
            config.showsCursor = false
            guard let image = try? await SCScreenshotManager.captureImage(
                contentFilter: SCContentFilter(desktopIndependentWindow: window), configuration: config) else { continue }
            let origin = SIMD2(Float(window.frame.minX - screenRect.minX), Float(window.frame.minY - screenRect.minY))
            windows.append((image, FenetresVolantesScene.Window(origin: origin, size: SIMD2(Float(window.frame.width), Float(window.frame.height)))))
        }

        let desktop = await DesktopBackgroundCapture.capture(for: screen, content: content, excluding: normalWindows)
        guard desktop != nil || !windows.isEmpty else { throw ScreensaverError.nothingToShow }

        await MainActor.run {
            view.configure(desktop: desktop, windows: windows, screenSize: screen.frame.size)
        }
    }
}
