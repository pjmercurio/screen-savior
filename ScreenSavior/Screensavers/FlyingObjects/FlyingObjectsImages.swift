import Cocoa

/// Where the pictures of the flying objects come from: the built-in
/// drawings, or the user's own images in the Flying Objects folder.
enum FlyingObjectsImages {

    /// The most pictures used at once (each takes a 256×256 atlas cell).
    static let maxImages = 64

    static let extensions: Set<String> = ["png", "jpg", "jpeg", "heic", "heif", "gif", "tif", "tiff", "webp", "bmp", "pdf", "svg"]

    /// Where the user's own images live (added with "Add Images…" or
    /// dropped in by hand).
    static var folder: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return support.appendingPathComponent("Screen Savior/Flying Objects", isDirectory: true)
    }

    static var userImageURLs: [URL] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil,
                                                                  options: [.skipsHiddenFiles])) ?? []
        return files
            .filter { extensions.contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    /// Copies the chosen files into the folder, renaming any whose name is
    /// already taken. Returns how many were copied.
    @discardableResult
    static func add(_ urls: [URL]) throws -> Int {
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        var copied = 0
        for url in urls where extensions.contains(url.pathExtension.lowercased()) {
            let stem = url.deletingPathExtension().lastPathComponent
            let ext = url.pathExtension
            var destination = folder.appendingPathComponent(url.lastPathComponent)
            var n = 2
            while fm.fileExists(atPath: destination.path) {
                destination = folder.appendingPathComponent("\(stem) \(n).\(ext)")
                n += 1
            }
            try fm.copyItem(at: url, to: destination)
            copied += 1
        }
        return copied
    }

    /// The pictures to fly for a choice. "My Images" with an empty folder
    /// falls back to stars, so there's always something on screen.
    static func images(for choice: FlyingObjectsSettings.Choice, size: Int = FlyingObjectsArt.cellSize) -> [CGImage] {
        var images: [CGImage]
        switch choice {
        case .builtIn(let kind):
            images = kind.images(size: size)
        case .mix:
            images = FlyingObjectsKind.allCases.flatMap { $0.images(size: size) }
        case .myImages:
            images = userImageURLs.prefix(maxImages).compactMap { loadSquare($0, size: size) }
        }
        if images.isEmpty { images = FlyingObjectsKind.stars.images(size: size) }
        return Array(images.prefix(maxImages))
    }

    /// One picture for the Options window's preview.
    static func previewImage(for choice: FlyingObjectsSettings.Choice) -> NSImage? {
        let cg: CGImage?
        switch choice {
        case .builtIn(let kind): cg = kind.images(size: 128).first
        case .mix: cg = FlyingObjectsKind.allCases.compactMap { $0.images(size: 128).first }.randomElement()
        case .myImages: cg = userImageURLs.first.flatMap { loadSquare($0, size: 128) }
        }
        return cg.map { NSImage(cgImage: $0, size: NSSize(width: 64, height: 64)) }
    }

    /// The image scaled to fit a square with a small transparent margin,
    /// keeping its proportions.
    static func loadSquare(_ url: URL, size: Int) -> CGImage? {
        guard let image = NSImage(contentsOf: url), image.size.width > 0, image.size.height > 0 else { return nil }
        guard let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let margin = CGFloat(size) * 0.04
        let box = CGFloat(size) - 2 * margin
        let scale = min(box / image.size.width, box / image.size.height)
        let w = image.size.width * scale, h = image.size.height * scale
        let rect = CGRect(x: (CGFloat(size) - w) / 2, y: (CGFloat(size) - h) / 2, width: w, height: h)
        ctx.interpolationQuality = .high
        let graphics = NSGraphicsContext(cgContext: ctx, flipped: false)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = graphics
        image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()
    }
}
