import Cocoa

/// One picture that flies, and (for bubbles) the picture it bursts into
/// when it pops.
struct FlyingObjectsSprite {
    var image: CGImage
    var burst: CGImage? = nil
}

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
    /// (or "Emojis" with no emojis typed) falls back to stars, so there's
    /// always something on screen.
    static func sprites(for choice: FlyingObjectsSettings.Choice, emojis: String,
                        size: Int = FlyingObjectsArt.cellSize) -> [FlyingObjectsSprite] {
        func plain(_ images: [CGImage]) -> [FlyingObjectsSprite] { images.map { FlyingObjectsSprite(image: $0) } }
        var sprites: [FlyingObjectsSprite]
        switch choice {
        case .builtIn(let kind):
            sprites = kind.sprites(size: size)
        case .emojis:
            sprites = plain(emojiCharacters(in: emojis).prefix(maxImages).compactMap { renderEmoji($0, size: size) })
        case .mix:
            sprites = FlyingObjectsKind.allCases.flatMap { $0.sprites(size: size) }
                + plain(emojiCharacters(in: emojis).prefix(maxImages / 2).compactMap { renderEmoji($0, size: size) })
        case .myImages:
            sprites = plain(userImageURLs.prefix(maxImages).compactMap { loadSquare($0, size: size) })
        }
        if sprites.isEmpty { sprites = FlyingObjectsKind.stars.sprites(size: size) }
        return Array(sprites.prefix(maxImages))
    }

    /// Each distinct emoji in the text, in order (skin tones, flags and
    /// joined sequences stay whole, as one Character each).
    static func emojiCharacters(in text: String) -> [Character] {
        var seen = Set<Character>()
        return text.filter { character in
            guard let first = character.unicodeScalars.first, first.properties.isEmoji else { return false }
            // Digits, # and * are "emoji" too, but only with a variation selector or keycap.
            guard first.properties.isEmojiPresentation || character.unicodeScalars.count > 1 else { return false }
            return seen.insert(character).inserted
        }.map { $0 }
    }

    /// One emoji drawn with the system's color emoji font, centred in a square.
    static func renderEmoji(_ emoji: Character, size: Int) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let font = NSFont(name: "Apple Color Emoji", size: CGFloat(size) * 0.78) ?? NSFont.systemFont(ofSize: CGFloat(size) * 0.78)
        let text = NSAttributedString(string: String(emoji), attributes: [.font: font])
        let line = CTLineCreateWithAttributedString(text)
        let bounds = CTLineGetBoundsWithOptions(line, [.useGlyphPathBounds])
        guard bounds.width > 0, bounds.height > 0 else { return nil }
        // Fit the glyph's ink inside the square with a small margin.
        let box = CGFloat(size) * 0.92
        let scale = min(1, box / bounds.width, box / bounds.height)
        ctx.translateBy(x: CGFloat(size) / 2, y: CGFloat(size) / 2)
        ctx.scaleBy(x: scale, y: scale)
        ctx.textPosition = CGPoint(x: -bounds.midX, y: -bounds.midY)
        CTLineDraw(line, ctx)
        return ctx.makeImage()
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
