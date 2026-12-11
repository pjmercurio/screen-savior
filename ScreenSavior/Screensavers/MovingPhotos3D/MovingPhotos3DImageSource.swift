import Cocoa
import ImageIO
import Photos

/// Supplies 3D Photos's pictures: random photos from the Photos
/// library (no videos) or from a chosen folder, centre-cropped square at
/// the quality setting's pixel size. Loading happens off the main thread;
/// completions run on the main thread.
final class MovingPhotos3DImageSource {

    /// Loads one random picture.
    typealias Loader = (_ pixelSize: Int, _ completion: @escaping (CGImage?) -> Void) -> Void

    private let load: Loader

    init(load: @escaping Loader) {
        self.load = load
    }

    func nextImage(pixelSize: Int, completion: @escaping (CGImage?) -> Void) {
        load(pixelSize) { image in
            DispatchQueue.main.async { completion(image) }
        }
    }

    // MARK: Sources

    static func photosLibrary() -> MovingPhotos3DImageSource? {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard status == .authorized || status == .limited else { return nil }
        let assets = PHAsset.fetchAssets(with: .image, options: nil)
        guard assets.count > 0 else { return nil }
        let queue = DispatchQueue(label: "MovingPhotos3D.photos", qos: .userInitiated, attributes: .concurrent)
        return MovingPhotos3DImageSource { pixelSize, completion in
            queue.async {
                let asset = assets.object(at: Int.random(in: 0..<assets.count))
                let options = PHImageRequestOptions()
                options.deliveryMode = .highQualityFormat
                options.resizeMode = .fast
                options.isNetworkAccessAllowed = true
                options.isSynchronous = true
                var result: CGImage?
                PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: pixelSize, height: pixelSize),
                                                      contentMode: .aspectFill, options: options) { image, _ in
                    result = image?.cgImage(forProposedRect: nil, context: nil, hints: nil).flatMap(square)
                }
                completion(result)
            }
        }
    }

    static func folder(_ url: URL) -> MovingPhotos3DImageSource? {
        let accessing = url.startAccessingSecurityScopedResource()
        let extensions: Set<String> = ["jpg", "jpeg", "png", "heic", "heif", "tif", "tiff", "gif", "bmp"]
        let files = (FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil,
                                                    options: [.skipsHiddenFiles])?.allObjects as? [URL] ?? [])
            .filter { extensions.contains($0.pathExtension.lowercased()) }
        guard !files.isEmpty else {
            if accessing { url.stopAccessingSecurityScopedResource() }
            return nil
        }
        // Access stays open for the life of the screensaver run.
        let queue = DispatchQueue(label: "MovingPhotos3D.folder", qos: .userInitiated, attributes: .concurrent)
        return MovingPhotos3DImageSource { pixelSize, completion in
            queue.async {
                guard let file = files.randomElement(), let source = CGImageSourceCreateWithURL(file as CFURL, nil) else {
                    completion(nil)
                    return
                }
                // Big enough that the square crop still has `pixelSize` pixels.
                let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: pixelSize * 2
                ] as CFDictionary)
                completion(thumbnail.flatMap(square))
            }
        }
    }

    /// The centre square of an image.
    private static func square(_ image: CGImage) -> CGImage? {
        let side = min(image.width, image.height)
        return image.cropping(to: CGRect(x: (image.width - side) / 2, y: (image.height - side) / 2,
                                         width: side, height: side))
    }
}
