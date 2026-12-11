import Cocoa
import ImageIO
import Photos

/// Loads photo-tile thumbnails from whichever source `PhotoTowerSettings`
/// currently selects: a user-chosen folder (via a security-scoped
/// bookmark), or the system Photos library (via PhotoKit).
///
/// The folder path needs no privacy prompt at all — the NSOpenPanel grant
/// itself is what gives access — which is why it stayed the default and
/// only option for a long time. The Photos library path is TCC-gated and
/// needs an explicit permission request (see `requestPhotosLibraryAccess`),
/// which `PhotoTowerConfigureSheetController` triggers when the user picks
/// it, not lazily here mid-screensaver.
///
/// Note: the earlier `.saver`-based version of this screensaver had to
/// hardcode a folder path here to work around a macOS Tahoe bug where the
/// screensaver's own options panel wouldn't reliably open. That workaround
/// no longer applies now that this runs as a normal app's Options window
/// instead of a screensaver plugin's configure sheet.
enum PhotoLibraryProvider {

    static let imageExtensions: Set<String> = ["jpg", "jpeg", "png", "heic", "heif", "tif", "tiff", "gif", "bmp"]

    /// Loads up to `maxCount` downsampled images from the currently
    /// selected source. Returns an empty array if that source isn't set up
    /// yet (no folder chosen, or Photos access not granted).
    static func loadImages(maxCount: Int, maxPixelSize: CGFloat = 400) -> [CGImage] {
        switch PhotoTowerSettings.shared.photoSource {
        case .folder: return loadImagesFromFolder(maxCount: maxCount, maxPixelSize: maxPixelSize)
        case .photosLibrary: return loadImagesFromPhotosLibrary(maxCount: maxCount, maxPixelSize: maxPixelSize)
        }
    }

    private static func loadImagesFromFolder(maxCount: Int, maxPixelSize: CGFloat) -> [CGImage] {
        guard let bookmark = PhotoTowerSettings.shared.photoFolderBookmark else {
            NSLog("PhotoTower: no photo folder bookmark saved yet")
            return []
        }

        var isStale = false
        guard let url = try? URL(resolvingBookmarkData: bookmark,
                                  options: [.withSecurityScope],
                                  relativeTo: nil,
                                  bookmarkDataIsStale: &isStale) else {
            NSLog("PhotoTower: failed to resolve photo folder bookmark")
            return []
        }
        if isStale {
            NSLog("PhotoTower: photo folder bookmark is stale (folder moved/renamed?) — path was \(url.path)")
        }

        let didStartAccess = url.startAccessingSecurityScopedResource()
        defer { if didStartAccess { url.stopAccessingSecurityScopedResource() } }

        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else {
            NSLog("PhotoTower: could not read contents of \(url.path)")
            return []
        }

        let fileURLs = entries
            .filter { imageExtensions.contains($0.pathExtension.lowercased()) }
            .shuffled()
            .prefix(maxCount)

        NSLog("PhotoTower: found \(fileURLs.count) image file(s) in \(url.path)")

        var images: [CGImage] = []
        for fileURL in fileURLs {
            guard let source = CGImageSourceCreateWithURL(fileURL as CFURL, nil) else { continue }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
                kCGImageSourceCreateThumbnailWithTransform: true
            ]
            if let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
                images.append(thumbnail)
            }
        }
        return images
    }

    /// Creates and persists a security-scoped bookmark for a folder the
    /// user picked via NSOpenPanel.
    static func saveBookmark(for url: URL) {
        guard let data = try? url.bookmarkData(options: [.withSecurityScope],
                                                includingResourceValuesForKeys: nil,
                                                relativeTo: nil) else { return }
        PhotoTowerSettings.shared.photoFolderBookmark = data
    }

    /// A human-readable description of the currently chosen folder, for
    /// display in Options.
    static func currentFolderDescription() -> String {
        guard let bookmark = PhotoTowerSettings.shared.photoFolderBookmark else {
            return "No folder selected — using generated color tiles"
        }
        var isStale = false
        guard let url = try? URL(resolvingBookmarkData: bookmark,
                                  options: [.withSecurityScope],
                                  relativeTo: nil,
                                  bookmarkDataIsStale: &isStale) else {
            return "No folder selected — using generated color tiles"
        }
        return url.path
    }

    // MARK: Photos Library

    /// Current system authorization to the Photos library, without
    /// prompting — safe to check at any time (e.g. to decide what the
    /// Options window should show).
    ///
    /// `PHAccessLevel` only offers `.addOnly` and `.readWrite` — there's no
    /// read-only level — but this app never writes anything back, so
    /// `.readWrite` here just means "the level that lets us read".
    static var photosLibraryAuthorizationStatus: PHAuthorizationStatus {
        PHPhotoLibrary.authorizationStatus(for: .readWrite)
    }

    /// Prompts the user for Photos access if it hasn't been decided yet
    /// (a no-op prompt-wise if it has — the system only ever asks once).
    /// Completion always fires on the main thread.
    static func requestPhotosLibraryAccess(_ completion: @escaping (PHAuthorizationStatus) -> Void) {
        PHPhotoLibrary.requestAuthorization(for: .readWrite) { status in
            DispatchQueue.main.async { completion(status) }
        }
    }

    /// A human-readable description of the current Photos access state,
    /// for display in Options.
    static func photosLibraryStatusDescription() -> String {
        switch photosLibraryAuthorizationStatus {
        case .authorized: return "Full access granted"
        case .limited: return "Limited access granted (selected photos only)"
        case .denied: return "Access denied — enable in System Settings → Privacy & Security → Photos"
        case .restricted: return "Access restricted on this Mac"
        case .notDetermined: return "Access not yet granted"
        @unknown default: return "Unknown access state"
        }
    }

    /// Loads up to `maxCount` downsampled images from the Photos library.
    /// Returns an empty array (rather than prompting) if access isn't
    /// already granted — the screensaver shouldn't pop a permission dialog
    /// mid-show; that only happens from the Options window.
    private static func loadImagesFromPhotosLibrary(maxCount: Int, maxPixelSize: CGFloat) -> [CGImage] {
        let status = photosLibraryAuthorizationStatus
        guard status == .authorized || status == .limited else {
            NSLog("PhotoTower: Photos library not authorized (status: \(status.rawValue))")
            return []
        }

        let fetchOptions = PHFetchOptions()
        fetchOptions.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        fetchOptions.fetchLimit = max(maxCount * 4, 200)
        let fetchResult = PHAsset.fetchAssets(with: .image, options: fetchOptions)

        var assets: [PHAsset] = []
        assets.reserveCapacity(fetchResult.count)
        fetchResult.enumerateObjects { asset, _, _ in assets.append(asset) }

        let picked = assets.shuffled().prefix(maxCount)
        NSLog("PhotoTower: found \(assets.count) Photos library image(s), using \(picked.count)")

        let manager = PHImageManager.default()
        let requestOptions = PHImageRequestOptions()
        // Synchronous so this stays a plain, one-shot function like the
        // folder loader above — each request's result handler runs before
        // `requestImage` returns.
        requestOptions.isSynchronous = true
        // .fastFormat largely ignores targetSize and hands back whatever's
        // cheapest — often a tiny embedded thumbnail — which is why tiles
        // looked so blurry. .highQualityFormat + .exact actually downsample
        // to the requested size.
        requestOptions.deliveryMode = .highQualityFormat
        requestOptions.resizeMode = .exact
        // Thumbnails only, from whatever's already local — avoid stalling
        // on iCloud downloads for photos that aren't cached on this Mac.
        requestOptions.isNetworkAccessAllowed = false

        let targetSize = CGSize(width: maxPixelSize, height: maxPixelSize)
        var images: [CGImage] = []
        images.reserveCapacity(picked.count)
        for asset in picked {
            manager.requestImage(for: asset, targetSize: targetSize, contentMode: .aspectFill,
                                  options: requestOptions) { image, _ in
                if let cgImage = image?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                    images.append(cgImage)
                }
            }
        }
        return images
    }
}
