import Cocoa
import ImageIO
import Photos

/// The "3D Photos" screensaver module (once called Moving Photos 3D): a
/// reimplementation of David McNerney's MovingPhotos3D — your photos fly through 3D space into
/// spheres, cubes, spirals, rings, a clock, a city block, words and more.
final class MovingPhotos3DScreensaver: Screensaver {

    let kind: ScreensaverKind = .movingPhotos3D
    let hasConfigureSheet = true
    let needsScreenRecordingPermission = false

    /// Needs Photos access, or a chosen folder.
    var isReadyToShow: Bool {
        let settings = MovingPhotos3DSettings.shared
        switch settings.photoSource {
        case .photosLibrary:
            let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
            return status == .authorized || status == .limited
        case .folder:
            return settings.folderBookmark != nil
        }
    }

    func makeConfigureWindow(onSave: @escaping () -> Void) -> NSWindow? {
        MovingPhotos3DConfigureSheetController.shared.makeWindow(onSave: onSave)
    }

    func makeOverlayView(frame: NSRect) -> ScreensaverOverlayView {
        MovingPhotos3DOverlayView(frame: frame)
    }

    func configureAndStart(_ view: ScreensaverOverlayView, screen: NSScreen) async throws {
        guard let view = view as? MovingPhotos3DOverlayView else { return }
        let settings = MovingPhotos3DSettings.shared

        let images: MovingPhotos3DImageSource?
        switch settings.photoSource {
        case .photosLibrary: images = MovingPhotos3DImageSource.photosLibrary()
        case .folder: images = MovingPhotos3DSettings.resolve(settings.folderBookmark).flatMap(MovingPhotos3DImageSource.folder)
        }
        guard let images else {
            NSLog("3D Photos: no photos available — choose a source in its Options")
            throw ScreensaverError.nothingToShow
        }

        var background: CGImage?
        if let url = MovingPhotos3DSettings.resolve(settings.backgroundBookmark) {
            let accessing = url.startAccessingSecurityScopedResource()
            if let source = CGImageSourceCreateWithURL(url as CFURL, nil) {
                background = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: Int(max(screen.frame.width, screen.frame.height) * screen.backingScaleFactor)
                ] as CFDictionary)
            }
            if accessing { url.stopAccessingSecurityScopedResource() }
        }

        await MainActor.run {
            view.configure(images: images, background: background)
        }
    }
}
