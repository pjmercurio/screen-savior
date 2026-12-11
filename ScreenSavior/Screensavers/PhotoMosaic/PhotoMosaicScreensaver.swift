import Cocoa
import Metal

/// The "Photo Mosaic" screensaver module: a photo from the Photos library
/// fills the screen, then the camera pulls back to reveal it's one tile of
/// a mosaic of another photo, made of hundreds of other photos; the mosaic
/// dissolves into that photo, and the cycle continues.
final class PhotoMosaicScreensaver: Screensaver {

    let kind: ScreensaverKind = .photoMosaic
    let hasConfigureSheet = true
    let needsScreenRecordingPermission = false

    /// Needs Photos access and a (partly) built tile database.
    var isReadyToShow: Bool {
        PhotoMosaicLibrary.shared.isUsable
    }

    func makeConfigureWindow(onSave: @escaping () -> Void) -> NSWindow? {
        PhotoMosaicConfigureSheetController.shared.makeWindow(onSave: onSave)
    }

    func makeOverlayView(frame: NSRect) -> ScreensaverOverlayView {
        PhotoMosaicOverlayView(frame: frame)
    }

    func configureAndStart(_ view: ScreensaverOverlayView, screen: NSScreen) async throws {
        guard let view = view as? PhotoMosaicOverlayView else { return }
        let library = PhotoMosaicLibrary.shared
        await MainActor.run { library.refreshIfNeeded() }

        guard PhotoMosaicLibrary.hasPhotosAccess else {
            NSLog("Photo Mosaic: no Photos access — grant it from Photo Mosaic's Options")
            throw ScreensaverError.nothingToShow
        }
        guard let tileSet = await library.loadTileSet(), tileSet.count >= PhotoMosaicLibrary.minimumCount else {
            NSLog("Photo Mosaic: the photo database isn't ready yet")
            throw ScreensaverError.nothingToShow
        }
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              let atlases = PhotoMosaicTextures.atlases(from: tileSet, device: device, queue: queue) else {
            NSLog("Photo Mosaic: Metal is not available on this system")
            throw ScreensaverError.nothingToShow
        }
        let backingScale = screen.backingScaleFactor

        await MainActor.run {
            view.configure(device: device, queue: queue, tileSet: tileSet, atlases: atlases, backingScale: backingScale)
        }
    }
}
