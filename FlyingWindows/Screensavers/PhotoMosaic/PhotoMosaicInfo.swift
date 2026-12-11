import Cocoa

/// The explanations behind the ⓘ buttons in Photo Mosaic's Options, with
/// their illustrations (all drawn in code — nothing from the Photos
/// library is used).
enum PhotoMosaicInfo {

    private static let width: CGFloat = 360

    // MARK: Tint

    static func tint() -> NSView {
        HoverInfoButton.stack([
            HoverInfoButton.heading("Tint"),
            HoverInfoButton.paragraph("Every tile stands in for a small patch of the next photo. Tint shifts the whole tile's colours by the difference between its average colour and that patch's, so it leans towards the colour it represents — like a coloured filter."),
            tintIllustration(),
            HoverInfoButton.paragraph("With no tint, each photo looks exactly as it is, but the big picture is harder to make out from afar. Stronger tint makes the big picture read clearly, at the cost of the photos looking less natural. Tint eases in during the zoom, so the first frame is always the untouched photo."),
        ], width: width)
    }

    private static func tintIllustration() -> NSView {
        let target = SIMD3<Float>(0.92, 0.45, 0.15)
        let tile = (width: 72, height: 45)
        guard let base = render(width: tile.width * 2, height: tile.height * 2, draw: drawSampleTile) else { return NSView() }
        let mean = average(base)

        var columns: [NSView] = []
        func column(_ image: NSImage, _ title: String) {
            let imageView = NSImageView(image: image)
            imageView.imageScaling = .scaleProportionallyUpOrDown
            imageView.widthAnchor.constraint(equalToConstant: CGFloat(tile.width)).isActive = true
            imageView.heightAnchor.constraint(equalToConstant: CGFloat(tile.height)).isActive = true
            let label = NSTextField(labelWithString: title)
            label.font = .systemFont(ofSize: NSFont.smallSystemFontSize - 1)
            label.textColor = .secondaryLabelColor
            let stack = NSStackView(views: [imageView, label])
            stack.orientation = .vertical
            stack.spacing = 4
            columns.append(stack)
        }
        let swatch = NSImage(size: NSSize(width: tile.width, height: tile.height), flipped: false) { rect in
            NSColor(srgbRed: CGFloat(target.x), green: CGFloat(target.y), blue: CGFloat(target.z), alpha: 1).setFill()
            NSBezierPath(roundedRect: rect, xRadius: 3, yRadius: 3).fill()
            return true
        }
        column(swatch, "Patch colour")
        for (amount, title) in [(Float(0), "None"), (Float(PhotoMosaicSettings.defaultTint), "Default"), (Float(1), "Strong")] {
            let tinted = base.pixels.enumerated().map { index, value -> UInt8 in
                let channel = index % 4
                guard channel < 3 else { return 255 }
                let shift = (target[channel] - mean[channel]) * amount
                return UInt8(max(0, min(255, (Float(value) / 255 + shift) * 255)))
            }
            if let image = makeImage(tinted, width: base.width, height: base.height) {
                column(NSImage(cgImage: image, size: NSSize(width: tile.width, height: tile.height)), title)
            }
        }
        let row = NSStackView(views: columns)
        row.orientation = .horizontal
        row.spacing = 12
        return row
    }

    /// A little stand-in "photo": a green hill under a blue sky.
    private static func drawSampleTile(_ context: CGContext, _ w: CGFloat, _ h: CGFloat) {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let sky = CGGradient(colorsSpace: space, colors: [CGColor(srgbRed: 0.35, green: 0.6, blue: 0.95, alpha: 1),
                                                          CGColor(srgbRed: 0.75, green: 0.88, blue: 1, alpha: 1)] as CFArray,
                             locations: [0, 1])!
        context.drawLinearGradient(sky, start: CGPoint(x: 0, y: h), end: CGPoint(x: 0, y: h * 0.3), options: [])
        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.9))
        context.fillEllipse(in: CGRect(x: w * 0.15, y: h * 0.62, width: w * 0.3, height: h * 0.18))
        context.fillEllipse(in: CGRect(x: w * 0.28, y: h * 0.66, width: w * 0.25, height: h * 0.2))
        context.setFillColor(CGColor(srgbRed: 0.25, green: 0.55, blue: 0.25, alpha: 1))
        context.move(to: CGPoint(x: 0, y: 0))
        context.addLine(to: CGPoint(x: 0, y: h * 0.35))
        context.addCurve(to: CGPoint(x: w, y: h * 0.3), control1: CGPoint(x: w * 0.35, y: h * 0.65),
                         control2: CGPoint(x: w * 0.65, y: h * 0.15))
        context.addLine(to: CGPoint(x: w, y: 0))
        context.fillPath()
    }

    // MARK: Tiles across

    static func tilesAcross() -> NSView {
        HoverInfoButton.stack([
            HoverInfoButton.heading("Tiles across"),
            HoverInfoButton.paragraph("Each mosaic is a square grid of this many tiles across and down — every tile has your screen's shape, so the grid does too, which is what lets one photo become exactly one tile of the next."),
            gridComparison(),
            HoverInfoButton.paragraph("Fewer tiles: each photo is big enough to recognise, but the big picture is blockier. More tiles: a finer, more detailed big picture, with photos too small to make out when fully zoomed out. More tiles also means each photo is reused more often — a 100 × 100 mosaic needs 10,000 tiles from your Photo Database."),
        ], width: width)
    }

    private static func gridComparison() -> NSView {
        let size = NSSize(width: 170, height: 106)
        var columns: [NSView] = []
        for n in [32, 100] {
            guard let image = mosaicIllustration(columns: n, size: size) else { continue }
            let imageView = NSImageView(image: image)
            imageView.widthAnchor.constraint(equalToConstant: size.width).isActive = true
            imageView.heightAnchor.constraint(equalToConstant: size.height).isActive = true
            let label = NSTextField(labelWithString: "\(n) × \(n) = \((n * n).formatted()) tiles")
            label.font = .systemFont(ofSize: NSFont.smallSystemFontSize - 1)
            label.textColor = .secondaryLabelColor
            let stack = NSStackView(views: [imageView, label])
            stack.orientation = .vertical
            stack.spacing = 4
            columns.append(stack)
        }
        let row = NSStackView(views: columns)
        row.orientation = .horizontal
        row.spacing = 20
        return row
    }

    /// A sunset drawn as an n × n mosaic: each cell its patch's colour,
    /// lightly varied and shaded so it reads as a tiny photo.
    private static func mosaicIllustration(columns n: Int, size: NSSize) -> NSImage? {
        guard let cells = render(width: n, height: n, draw: drawSunset) else { return nil }
        let scale = 2
        let width = Int(size.width) * scale, height = Int(size.height) * scale
        guard let image = render(width: width, height: height, draw: { context, w, h in
            var generator = SeededRandom(seed: UInt64(n))
            let cellWidth = w / CGFloat(n), cellHeight = h / CGFloat(n)
            for row in 0..<n {
                for column in 0..<n {
                    let p = (row * n + column) * 4
                    let jitter = CGFloat(generator.next() % 1000) / 1000 * 0.16 - 0.08
                    func channel(_ k: Int) -> CGFloat { min(max(CGFloat(cells.pixels[p + k]) / 255 + jitter, 0), 1) }
                    // Row 0 of the bitmap is the top of the picture.
                    let rect = CGRect(x: CGFloat(column) * cellWidth, y: h - CGFloat(row + 1) * cellHeight,
                                      width: cellWidth, height: cellHeight)
                    context.setFillColor(CGColor(srgbRed: channel(0), green: channel(1), blue: channel(2), alpha: 1))
                    context.fill(rect)
                    // A lighter "sky" in the top of each tile, like most photos.
                    context.setFillColor(CGColor(gray: 1, alpha: 0.12))
                    context.fill(CGRect(x: rect.minX, y: rect.midY, width: rect.width, height: rect.height / 2))
                    if cellWidth >= 6 {
                        context.setStrokeColor(CGColor(gray: 0, alpha: 0.25))
                        context.setLineWidth(0.5)
                        context.stroke(rect)
                    }
                }
            }
        }), let cgImage = makeImage(image.pixels, width: width, height: height) else { return nil }
        return NSImage(cgImage: cgImage, size: size)
    }

    private static func drawSunset(_ context: CGContext, _ w: CGFloat, _ h: CGFloat) {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: 1) }
        let horizon = h * 0.42
        let sky = CGGradient(colorsSpace: space, colors: [color(0.12, 0.16, 0.42), color(0.85, 0.42, 0.45),
                                                          color(0.99, 0.72, 0.35)] as CFArray,
                             locations: [0, 0.65, 1])!
        context.drawLinearGradient(sky, start: CGPoint(x: 0, y: h), end: CGPoint(x: 0, y: horizon), options: [])
        let sea = CGGradient(colorsSpace: space, colors: [color(0.42, 0.3, 0.42), color(0.06, 0.1, 0.25)] as CFArray,
                             locations: [0, 1])!
        context.drawLinearGradient(sea, start: CGPoint(x: 0, y: horizon), end: .zero, options: [])
        context.setFillColor(color(1, 0.88, 0.45))
        context.fillEllipse(in: CGRect(x: w * 0.58, y: horizon - h * 0.02, width: h * 0.2, height: h * 0.2))
        context.setFillColor(color(1, 0.8, 0.45))
        context.fill(CGRect(x: w * 0.6, y: horizon * 0.35, width: h * 0.16, height: horizon * 0.6))
        context.setFillColor(color(0.16, 0.1, 0.22))
        context.move(to: .zero)
        context.addLine(to: CGPoint(x: 0, y: h * 0.62))
        context.addCurve(to: CGPoint(x: w * 0.42, y: h * 0.3), control1: CGPoint(x: w * 0.12, y: h * 0.62),
                         control2: CGPoint(x: w * 0.25, y: h * 0.38))
        context.addLine(to: CGPoint(x: w * 0.42, y: 0))
        context.fillPath()
    }

    // MARK: Photo Database Size

    /// Approximate bytes per photo: the 72-wide RGBA thumbnail plus its
    /// fingerprint and identifier on disk; the thumbnail plus mipmaps on
    /// the GPU.
    private static let diskBytesPerPhoto = 13_200.0
    private static let gpuBytesPerPhoto = 17_300.0

    static func databaseSize(photos count: Int) -> NSView {
        let layers = PhotoMosaicTextures.layersPerAtlas
        let arrays = (count + layers - 1) / layers
        let disk = ByteCountFormatter.string(fromByteCount: Int64(Double(count) * diskBytesPerPhoto), countStyle: .file)
        let gpu = ByteCountFormatter.string(fromByteCount: Int64(Double(count) * gpuBytesPerPhoto), countStyle: .memory)
        return HoverInfoButton.stack([
            HoverInfoButton.heading("How the Photo Database works"),
            HoverInfoButton.paragraph("Matching thousands of tiles to the next photo has to be quick, so Photo Mosaic doesn't read your library while it runs. It works from a small database it builds in the background, entirely on this Mac:"),
            DatabaseDiagram(photos: count),
            HoverInfoButton.heading("Why 2,048 matters"),
            HoverInfoButton.paragraph("To draw thousands of tiles at once, the thumbnails go to the graphics card as a texture array — a stack of same-sized images the GPU can pick any of within a single draw. Metal (the Mac's graphics system) allows at most 2,048 images in one array. Up to 2,048 photos fit in one array, which is why the default is 2,000. Beyond that, the thumbnails are split across extra arrays and each tile looks up which one holds it; Photo Mosaic uses up to four, hence the 8,000 limit."),
            HoverInfoButton.heading("At \(count.formatted()) photos"),
            HoverInfoButton.paragraph("About \(disk) on disk and \(gpu) of graphics memory while the screensaver runs, in \(arrays) texture array\(arrays == 1 ? "" : "s"). The first build of a large database can take a few minutes; it carries on in the background, and the screensaver can start once 100 photos are in. A fresh random sample is taken every week (or with Rebuild with New Photos). Lowering the size trims the database instantly; raising it adds photos to it."),
            HoverInfoButton.paragraph("The tiles seen large during the zoom are loaded from your library at full quality on demand — the database's small thumbnails are only for tiles seen small."),
        ], width: width)
    }

    /// The database pipeline, from the library to the GPU's texture arrays.
    private final class DatabaseDiagram: NSView {

        private let photos: Int

        init(photos: Int) {
            self.photos = photos
            super.init(frame: NSRect(x: 0, y: 0, width: 360, height: 318))
            widthAnchor.constraint(equalToConstant: 360).isActive = true
            heightAnchor.constraint(equalToConstant: 318).isActive = true
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) is not supported")
        }

        override var isFlipped: Bool { true }

        override func draw(_ dirtyRect: NSRect) {
            let accent = NSColor.controlAccentColor
            let box = NSColor.labelColor.withAlphaComponent(0.06)
            let stroke = NSColor.labelColor.withAlphaComponent(0.25)

            func drawBox(_ rect: NSRect, _ title: String, _ detail: String? = nil, highlight: Bool = false) {
                let path = NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)
                (highlight ? accent.withAlphaComponent(0.15) : box).setFill()
                path.fill()
                (highlight ? accent : stroke).setStroke()
                path.lineWidth = 1
                path.stroke()
                let paragraph = NSMutableParagraphStyle()
                paragraph.alignment = .center
                let text = NSMutableAttributedString(string: title, attributes: [
                    .font: NSFont.boldSystemFont(ofSize: 11), .foregroundColor: NSColor.labelColor, .paragraphStyle: paragraph])
                if let detail {
                    text.append(NSAttributedString(string: "\n" + detail, attributes: [
                        .font: NSFont.systemFont(ofSize: 10), .foregroundColor: NSColor.secondaryLabelColor,
                        .paragraphStyle: paragraph]))
                }
                let height = text.boundingRect(with: NSSize(width: rect.width - 8, height: 100),
                                               options: .usesLineFragmentOrigin).height
                text.draw(with: NSRect(x: rect.minX + 4, y: rect.midY - height / 2, width: rect.width - 8, height: height),
                          options: .usesLineFragmentOrigin)
            }

            func arrow(from: CGFloat, to: CGFloat, x: CGFloat = 180, note: String? = nil) {
                let path = NSBezierPath()
                path.move(to: NSPoint(x: x, y: from))
                path.line(to: NSPoint(x: x, y: to - 4))
                path.move(to: NSPoint(x: x - 4, y: to - 8))
                path.line(to: NSPoint(x: x, y: to - 2))
                path.line(to: NSPoint(x: x + 4, y: to - 8))
                stroke.setStroke()
                path.lineWidth = 1.2
                path.stroke()
                if let note {
                    NSAttributedString(string: note, attributes: [
                        .font: NSFont.systemFont(ofSize: 10), .foregroundColor: NSColor.secondaryLabelColor])
                        .draw(at: NSPoint(x: x + 8, y: (from + to) / 2 - 7))
                }
            }

            drawBox(NSRect(x: 80, y: 0, width: 200, height: 26), "Your Photos library")
            arrow(from: 26, to: 44, note: "picked at random")
            drawBox(NSRect(x: 60, y: 44, width: 240, height: 34), "\(photos.formatted()) photos",
                    "no videos or screenshots", highlight: true)
            arrow(from: 78, to: 96, note: "for each photo")
            let parts = [("Thumbnail", "72 px wide, cropped\naround any faces"),
                         ("Fingerprint", "average colours of\na 3 × 3 grid"),
                         ("Focus region", "faces or subject,\nfound by Vision")]
            for (index, part) in parts.enumerated() {
                drawBox(NSRect(x: CGFloat(index) * 121, y: 96, width: 116, height: 54), part.0, part.1)
            }
            arrow(from: 150, to: 172, note: "saved together")
            drawBox(NSRect(x: 80, y: 172, width: 200, height: 26), "tiles.db, on this Mac")
            arrow(from: 198, to: 220, note: "loaded when the screensaver starts")

            // The GPU's texture arrays, filled to scale.
            let gpu = NSRect(x: 0, y: 220, width: 360, height: 98)
            let gpuPath = NSBezierPath(roundedRect: gpu, xRadius: 6, yRadius: 6)
            box.setFill()
            gpuPath.fill()
            stroke.setStroke()
            gpuPath.stroke()
            NSAttributedString(string: "Graphics card: texture arrays of 2,048 thumbnails each", attributes: [
                .font: NSFont.boldSystemFont(ofSize: 11), .foregroundColor: NSColor.labelColor])
                .draw(at: NSPoint(x: gpu.minX + 10, y: gpu.minY + 7))
            let layers = PhotoMosaicTextures.layersPerAtlas
            for index in 0..<PhotoMosaicTextures.maximumAtlases {
                let filled = min(max(photos - index * layers, 0), layers)
                let x = gpu.minX + 10 + CGFloat(index) * 86
                let slot = NSRect(x: x, y: gpu.minY + 28, width: 78, height: 40)
                // A few stacked "layers" behind, to read as an array.
                for layer in (0..<3).reversed() {
                    let rect = slot.offsetBy(dx: CGFloat(layer) * 3, dy: CGFloat(-layer) * 3)
                    let path = NSBezierPath(roundedRect: rect, xRadius: 3, yRadius: 3)
                    NSColor.windowBackgroundColor.setFill()
                    path.fill()
                    (filled > 0 ? accent.withAlphaComponent(0.6) : stroke).setStroke()
                    path.stroke()
                }
                if filled > 0 {
                    let fraction = CGFloat(filled) / CGFloat(layers)
                    let fill = NSRect(x: slot.minX + 3, y: slot.maxY - 3 - (slot.height - 6) * fraction,
                                      width: slot.width - 6, height: (slot.height - 6) * fraction)
                    accent.withAlphaComponent(0.55).setFill()
                    NSBezierPath(roundedRect: fill, xRadius: 2, yRadius: 2).fill()
                }
                let paragraph = NSMutableParagraphStyle()
                paragraph.alignment = .center
                let label = filled > 0 ? "\(filled.formatted()) / 2,048" : "unused"
                NSAttributedString(string: label, attributes: [
                    .font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular),
                    .foregroundColor: filled > 0 ? NSColor.labelColor : NSColor.tertiaryLabelColor,
                    .paragraphStyle: paragraph])
                    .draw(in: NSRect(x: slot.minX - 4, y: slot.maxY + 6, width: slot.width + 8, height: 14))
            }
        }
    }

    // MARK: Drawing helpers

    private struct Bitmap {
        let pixels: [UInt8]
        let width: Int
        let height: Int
    }

    private static func render(width: Int, height: Int, draw: (CGContext, CGFloat, CGFloat) -> Void) -> Bitmap? {
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let ok = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .high
            draw(context, CGFloat(width), CGFloat(height))
            return true
        }
        return ok ? Bitmap(pixels: pixels, width: width, height: height) : nil
    }

    private static func makeImage(_ pixels: [UInt8], width: Int, height: Int) -> CGImage? {
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    private static func average(_ bitmap: Bitmap) -> SIMD3<Float> {
        var sum = SIMD3<Float>(repeating: 0)
        for index in stride(from: 0, to: bitmap.pixels.count, by: 4) {
            sum += SIMD3(Float(bitmap.pixels[index]), Float(bitmap.pixels[index + 1]), Float(bitmap.pixels[index + 2]))
        }
        return sum / Float(bitmap.width * bitmap.height) / 255
    }

    /// Repeatable "random" variation, so the illustration looks the same each time.
    private struct SeededRandom {
        var state: UInt64
        init(seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 | 1 }
        mutating func next() -> UInt64 {
            state ^= state << 13
            state ^= state >> 7
            state ^= state << 17
            return state
        }
    }
}
