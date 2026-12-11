import Cocoa

/// The "Flying Objects" screensaver module: a starfield of whatever you
/// like — stars, apples, balloons, your own pictures — flying toward you
/// (or away) through the dark.
final class FlyingObjectsScreensaver: Screensaver {

    let kind: ScreensaverKind = .flyingObjects
    let hasConfigureSheet = true
    let needsScreenRecordingPermission = false

    func makeConfigureWindow(onSave: @escaping () -> Void) -> NSWindow? {
        FlyingObjectsConfigureSheetController.shared.makeWindow(onSave: onSave)
    }

    func makeOverlayView(frame: NSRect) -> ScreensaverOverlayView {
        FlyingObjectsOverlayView(frame: frame)
    }

    func configureAndStart(_ view: ScreensaverOverlayView, screen: NSScreen) async throws {
        guard let view = view as? FlyingObjectsOverlayView else { return }
        let settings = FlyingObjectsSettings.shared
        let choice = settings.choice
        let emojis = settings.emojis
        let config = FlyingObjectsRenderer.Config(settings)
        // Drawing the pictures takes a moment; keep it off the main thread.
        let images = await Task.detached(priority: .userInitiated) {
            FlyingObjectsImages.sprites(for: choice, emojis: emojis)
        }.value
        await MainActor.run {
            view.configure(sprites: images, config: config)
        }
    }
}
