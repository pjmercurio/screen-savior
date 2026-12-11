import Cocoa
import Photos
import Vision

/// Colour maths shared by the tile database and the mosaic planner.
/// Matching is done in CIE L*a*b*, where distances track how different
/// colours look; averaging is done in linear light.
enum PhotoMosaicColor {

    /// sRGB-encoded byte → linear light.
    static let linear: [Float] = (0..<256).map { value in
        let c = Float(value) / 255
        return c <= 0.04045 ? c / 12.92 : powf((c + 0.055) / 1.055, 2.4)
    }

    /// Linear light → sRGB encoding (0…1).
    static func encode(_ c: Float) -> Float {
        let c = min(max(c, 0), 1)
        return c <= 0.0031308 ? c * 12.92 : 1.055 * powf(c, 1 / 2.4) - 0.055
    }

    /// Linear sRGB → L*a*b* (D65).
    static func lab(_ r: Float, _ g: Float, _ b: Float) -> SIMD3<Float> {
        let x = (0.4124 * r + 0.3576 * g + 0.1805 * b) / 0.95047
        let y = 0.2126 * r + 0.7152 * g + 0.0722 * b
        let z = (0.0193 * r + 0.1192 * g + 0.9505 * b) / 1.08883
        func f(_ t: Float) -> Float { t > 0.008856 ? cbrtf(t) : 7.787 * t + 16.0 / 116.0 }
        let fx = f(x), fy = f(y), fz = f(z)
        return SIMD3(116 * fy - 16, 500 * (fx - fy), 200 * (fy - fz))
    }

    /// The colour fingerprint of an RGBA8 (sRGB) image region: the L*a*b*
    /// colour of each cell of a 3×3 grid (27 floats), plus the region's
    /// overall average as sRGB (for tinting) and as L*a*b* (for quick
    /// pre-filtering).
    static func fingerprint(pixels: UnsafePointer<UInt8>, bytesPerRow: Int,
                            x0: Int, y0: Int, width: Int, height: Int)
        -> (signature: [Float], mean: SIMD3<Float>, meanLab: SIMD3<Float>) {
        var signature = [Float](repeating: 0, count: 27)
        var total = SIMD3<Float>(repeating: 0)
        var totalCount: Float = 0
        let lut = linear
        for gy in 0..<3 {
            for gx in 0..<3 {
                let xs = x0 + gx * width / 3, xe = x0 + (gx + 1) * width / 3
                let ys = y0 + gy * height / 3, ye = y0 + (gy + 1) * height / 3
                var sum = SIMD3<Float>(repeating: 0)
                var y = ys
                while y < ye {
                    var p = pixels + y * bytesPerRow + xs * 4
                    var x = xs
                    while x < xe {
                        sum.x += lut[Int(p[0])]
                        sum.y += lut[Int(p[1])]
                        sum.z += lut[Int(p[2])]
                        p += 4
                        x += 1
                    }
                    y += 1
                }
                let count = Float(max((xe - xs) * (ye - ys), 1))
                total += sum
                totalCount += count
                let average = sum / count
                let l = lab(average.x, average.y, average.z)
                let k = (gy * 3 + gx) * 3
                signature[k] = l.x
                signature[k + 1] = l.y
                signature[k + 2] = l.z
            }
        }
        let average = total / max(totalCount, 1)
        return (signature, SIMD3(encode(average.x), encode(average.y), encode(average.z)),
                lab(average.x, average.y, average.z))
    }

    /// Draws `image` scaled to fill `width × height` (centre-cropped to that
    /// shape) into a new sRGB RGBA8 bitmap.
    static func render(_ image: CGImage, width: Int, height: Int) -> [UInt8]? {
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            context.interpolationQuality = .high
            let scale = max(CGFloat(width) / CGFloat(image.width), CGFloat(height) / CGFloat(image.height))
            let drawWidth = CGFloat(image.width) * scale, drawHeight = CGFloat(image.height) * scale
            context.draw(image, in: CGRect(x: (CGFloat(width) - drawWidth) / 2, y: (CGFloat(height) - drawHeight) / 2,
                                           width: drawWidth, height: drawHeight))
            return true
        }
        return drawn ? bytes : nil
    }
}

/// Where to crop a photo to a given shape: aimed at its focus region
/// (faces, or whatever stands out), as far as the photo's edges allow. The
/// same crop is used for its thumbnail, its colour fingerprint, and
/// whenever it's shown — full screen or as a tile — so the zoom stays
/// seamless.
///
/// Focus regions are (x0, y0, x1, y1), 0…1 with a top-left origin.
enum PhotoMosaicCrop {

    /// No particular subject: crop the middle.
    static let middle = SIMD4<Float>(0.5, 0.5, 0.5, 0.5)

    /// The crop, in the photo's texture coordinates (0…1, top-left origin):
    /// u0, v0, u1, v1. The focus region is centred if it fits; if it's
    /// taller than the crop, its top is kept (that's where heads are).
    static func window(imageAspect: Float, targetAspect: Float, focus: SIMD4<Float>) -> SIMD4<Float> {
        if imageAspect > targetAspect {
            let width = targetAspect / imageAspect
            let u0 = min(max((focus.x + focus.z) / 2 - width / 2, 0), 1 - width)
            return SIMD4(u0, 0, u0 + width, 1)
        } else {
            let height = imageAspect / targetAspect
            let wanted = focus.w - focus.y <= height
                ? (focus.y + focus.w) / 2 - height / 2
                : focus.y - height * 0.05
            let v0 = min(max(wanted, 0), 1 - height)
            return SIMD4(0, v0, 1, v0 + height)
        }
    }

    /// The photo cropped to `targetAspect`, aimed at `focus`.
    static func crop(_ image: CGImage, targetAspect: Float, focus: SIMD4<Float>) -> CGImage? {
        let window = window(imageAspect: Float(image.width) / Float(max(image.height, 1)),
                            targetAspect: targetAspect, focus: focus)
        let w = CGFloat(image.width), h = CGFloat(image.height)
        let rect = CGRect(x: CGFloat(window.x) * w, y: CGFloat(window.y) * h,
                          width: CGFloat(window.z - window.x) * w, height: CGFloat(window.w - window.y) * h).integral
        return image.cropping(to: rect.intersection(CGRect(x: 0, y: 0, width: w, height: h)))
    }

    /// Finds where the photo's subject is: the faces in it (with room for
    /// the tops of heads); failing that, whatever draws the eye (Vision's
    /// attention saliency); failing that, the middle.
    static func focus(of image: CGImage) -> SIMD4<Float> {
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        let faces = VNDetectFaceRectanglesRequest()
        let saliency = VNGenerateAttentionBasedSaliencyImageRequest()
        try? handler.perform([faces, saliency])

        // Vision's boxes are normalised with a bottom-left origin.
        func region(of boxes: [CGRect]) -> SIMD4<Float>? {
            guard var union = boxes.first else { return nil }
            for box in boxes.dropFirst() { union = union.union(box) }
            return SIMD4(Float(union.minX), Float(1 - union.maxY), Float(union.maxX), Float(1 - union.minY))
        }
        let faceBoxes = (faces.results ?? []).filter { $0.confidence > 0.5 }.map { face -> CGRect in
            var box = face.boundingBox
            box.size.height *= 1.4 // face boxes stop at the brow
            return box
        }
        if let region = region(of: faceBoxes) { return region }
        if let region = region(of: (saliency.results?.first?.salientObjects ?? []).map(\.boundingBox)) { return region }
        return middle
    }
}

/// The tile database, loaded: a small thumbnail and colour fingerprint for
/// each sampled photo.
final class PhotoMosaicTileSet {

    static let tileWidth = 72

    /// The screen shape the thumbnails were cropped to (width / height).
    let aspect: Float
    /// Thumbnails are `tileWidth` wide and this high (the screen's shape).
    let tileHeight: Int
    var tileBytes: Int { Self.tileWidth * tileHeight * 4 }

    let identifiers: [String]
    /// Each photo's focus region (see `PhotoMosaicCrop`).
    let focuses: [SIMD4<Float>]
    /// 27 floats (a 3×3 grid of L*a*b* colours) per tile.
    let signatures: [Float]
    /// Each tile's average colour, sRGB 0…1.
    let means: [SIMD3<Float>]
    /// Each tile's average colour, L*a*b*.
    let meanLabs: [SIMD3<Float>]
    /// `tileBytes` of RGBA8 per tile.
    let pixels: Data

    var count: Int { identifiers.count }

    static func tileHeight(forAspect aspect: Float) -> Int {
        max(Int((Float(tileWidth) / aspect).rounded()), 1)
    }

    init(aspect: Float, identifiers: [String], focuses: [SIMD4<Float>], signatures: [Float], means: [SIMD3<Float>],
         meanLabs: [SIMD3<Float>], pixels: Data) {
        self.aspect = aspect
        tileHeight = Self.tileHeight(forAspect: aspect)
        self.identifiers = identifiers
        self.focuses = focuses
        self.signatures = signatures
        self.means = means
        self.meanLabs = meanLabs
        self.pixels = pixels
    }

    /// The first `count` tiles.
    func prefix(_ count: Int) -> PhotoMosaicTileSet {
        let n = min(count, self.count)
        return PhotoMosaicTileSet(aspect: aspect, identifiers: Array(identifiers.prefix(n)),
                                  focuses: Array(focuses.prefix(n)), signatures: Array(signatures.prefix(n * 27)),
                                  means: Array(means.prefix(n)), meanLabs: Array(meanLabs.prefix(n)),
                                  pixels: pixels.prefix(n * tileBytes))
    }

    /// Makes one tile: the photo cropped around its subject to `aspect`.
    static func makeTile(from image: CGImage, aspect: Float)
        -> (focus: SIMD4<Float>, pixels: [UInt8], signature: [Float], mean: SIMD3<Float>, meanLab: SIMD3<Float>)? {
        let focus = PhotoMosaicCrop.focus(of: image)
        let height = tileHeight(forAspect: aspect)
        guard let cropped = PhotoMosaicCrop.crop(image, targetAspect: aspect, focus: focus),
              let tile = PhotoMosaicColor.render(cropped, width: tileWidth, height: height) else { return nil }
        let print = tile.withUnsafeBufferPointer {
            PhotoMosaicColor.fingerprint(pixels: $0.baseAddress!, bytesPerRow: tileWidth * 4,
                                         x0: 0, y0: 0, width: tileWidth, height: height)
        }
        return (focus, tile, print.signature, print.mean, print.meanLab)
    }
}

/// Builds and keeps up to date the on-disk database of photos the mosaics
/// are made from: a random sample of `targetCount` photos from the
/// Photos library (no videos or screenshots), refreshed with a new sample
/// every week, or whenever the screen's shape changes. Everything runs in
/// the background; the screensaver can use a partly built database as soon
/// as it has `minimumCount` photos.
final class PhotoMosaicLibrary {

    static let shared = PhotoMosaicLibrary()

    /// Posted on the main thread whenever `status` changes.
    static let didChangeNotification = Notification.Name("PhotoMosaicLibraryDidChange")

    static let minimumCount = 100
    static let refreshInterval: TimeInterval = 7 * 24 * 60 * 60

    enum Status: Equatable {
        case notBuilt
        case building(done: Int, total: Int)
        case ready(count: Int, built: Date)
    }

    /// Main-thread only.
    private(set) var status: Status = .notBuilt
    private var isBuilding = false
    private let queue = DispatchQueue(label: "PhotoMosaicLibrary", qos: .utility)

    private static let fileMagic: UInt32 = 0x3344_4D50 // "PMD3"

    private var fileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let bundle = Bundle.main.bundleIdentifier ?? "FlyingWindows"
        return base.appendingPathComponent(bundle).appendingPathComponent("PhotoMosaic")
            .appendingPathComponent("tiles.db")
    }

    /// The shape of the screen the screensaver runs on.
    static var screenAspect: Float {
        let screen = NSScreen.screens.first(where: { $0.frame.origin == .zero }) ?? NSScreen.main
        guard let frame = screen?.frame, frame.height > 0 else { return 1.6 }
        return Float(frame.width / frame.height)
    }

    private init() {
        if let header = readHeader() {
            status = .ready(count: header.count, built: header.built)
        }
    }

    static var hasPhotosAccess: Bool {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        return status == .authorized || status == .limited
    }

    /// Whether there are enough photos on disk to show a mosaic.
    var isUsable: Bool {
        Self.hasPhotosAccess && usableCount >= Self.minimumCount
    }

    private var usableCount: Int {
        switch status {
        case .ready(let count, _): return count
        case .building: return readHeader()?.count ?? 0
        case .notBuilt: return 0
        }
    }

    /// How many photos the database should hold (Options → Photos in database).
    var targetCount: Int { PhotoMosaicSettings.shared.databaseSize }

    /// The size the database was last built or resized for — it can hold
    /// fewer if the library itself has fewer photos.
    private static let builtTargetKey = "photoMosaic.databaseBuiltSize"
    private var builtTarget: Int {
        get { UserDefaults.standard.object(forKey: Self.builtTargetKey) as? Int ?? PhotoMosaicSettings.defaultDatabaseSize }
        set { UserDefaults.standard.set(newValue, forKey: Self.builtTargetKey) }
    }

    /// Brings the database up to date in the background: builds it if
    /// there's none yet, it's due a fresh sample, or it was made for a
    /// differently shaped screen; trims it or adds more photos if its size
    /// setting changed. Never prompts for Photos access — it does nothing
    /// without it.
    func refreshIfNeeded() {
        dispatchPrecondition(condition: .onQueue(.main))
        guard Self.hasPhotosAccess, !isBuilding else { return }
        guard case .ready(let count, let built) = status, count >= Self.minimumCount,
              Date().timeIntervalSince(built) < Self.refreshInterval,
              let aspect = readHeader()?.aspect, abs(aspect - Self.screenAspect) < 0.01 else {
            build(extending: false)
            return
        }
        let target = targetCount
        if target < count {
            trim(to: target)
        } else if target > count && target > builtTarget {
            build(extending: true)
        } else {
            builtTarget = target
        }
    }

    /// Builds a fresh random sample now, replacing the current one when done.
    func rebuild() {
        dispatchPrecondition(condition: .onQueue(.main))
        guard Self.hasPhotosAccess, !isBuilding else { return }
        build(extending: false)
    }

    /// Reads the database from disk (off the main thread).
    func loadTileSet() async -> PhotoMosaicTileSet? {
        let url = fileURL
        return await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: Self.read(from: url)) }
        }
    }

    // MARK: Building

    /// Samples photos into the database: a whole new sample, or (when
    /// `extending`) more photos added to the current one.
    private func build(extending: Bool) {
        isBuilding = true
        // While replacing a usable database, keep it until the new one is
        // complete; otherwise save progress as it goes so the screensaver
        // can start using it (or the extra photos) early.
        let savePartial = extending || usableCount < Self.minimumCount
        let aspect = Self.screenAspect
        let target = targetCount
        let builtDate = extending ? readHeader()?.built : nil
        setStatus(.building(done: extending ? usableCount : 0, total: target))
        let url = fileURL
        queue.async { [weak self] in
            let existing = extending ? Self.read(from: url) : nil
            let built = Self.buildSample(aspect: aspect, target: target, existing: existing, builtDate: builtDate,
                                         saveTo: url, savePartial: savePartial) { done, total in
                DispatchQueue.main.async { self?.setStatus(.building(done: done, total: total)) }
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.isBuilding = false
                self.builtTarget = target
                self.updateStatusFromDisk()
                NSLog("Photo Mosaic: tile database now has \(built) photos")
            }
        }
    }

    /// Drops photos from the end of the (random) sample — instant, no
    /// re-sampling needed.
    private func trim(to target: Int) {
        isBuilding = true
        let url = fileURL
        let builtDate = readHeader()?.built ?? Date()
        queue.async { [weak self] in
            if let set = Self.read(from: url), set.count > target {
                Self.write(set.prefix(target), to: url, built: builtDate)
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.isBuilding = false
                self.builtTarget = target
                self.updateStatusFromDisk()
            }
        }
    }

    private func updateStatusFromDisk() {
        if let header = readHeader() {
            setStatus(.ready(count: header.count, built: header.built))
        } else {
            setStatus(.notBuilt)
        }
    }

    private func setStatus(_ status: Status) {
        guard status != self.status else { return }
        self.status = status
        NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
    }

    /// Samples photos at random (skipping any already in `existing`) and
    /// makes their tiles, until there are `target`. Returns the final count.
    private static func buildSample(aspect: Float, target: Int, existing: PhotoMosaicTileSet?, builtDate: Date?,
                                    saveTo url: URL, savePartial: Bool,
                                    progress: @escaping (Int, Int) -> Void) -> Int {
        let assets = PHAsset.fetchAssets(with: .image, options: nil)
        let total = min(target, assets.count)
        guard total > 0 else { return 0 }

        let manager = PHImageManager.default()
        let options = PHImageRequestOptions()
        options.isSynchronous = true
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        // Only what's already on this Mac — no waiting on iCloud.
        options.isNetworkAccessAllowed = false
        // The whole photo, big enough for face detection.
        let requestSize = CGSize(width: 512, height: 512)

        // Keep what's there only if it was made for this screen shape.
        let keep = existing.flatMap { abs($0.aspect - aspect) < 0.01 ? $0 : nil }
        var identifiers = keep?.identifiers ?? []
        var focuses = keep?.focuses ?? []
        var signatures = keep?.signatures ?? []
        var means = keep?.means ?? []
        var meanLabs = keep?.meanLabs ?? []
        var pixels = keep?.pixels ?? Data()
        let already = Set(identifiers)
        let date = keep != nil ? (builtDate ?? Date()) : Date()
        func snapshot() -> PhotoMosaicTileSet {
            PhotoMosaicTileSet(aspect: aspect, identifiers: identifiers, focuses: focuses, signatures: signatures,
                               means: means, meanLabs: meanLabs, pixels: pixels)
        }

        for index in (0..<assets.count).shuffled() {
            if identifiers.count >= total { break }
            var added = false
            autoreleasepool {
                let asset = assets.object(at: index)
                guard !asset.mediaSubtypes.contains(.photoScreenshot),
                      !already.contains(asset.localIdentifier) else { return }
                var photo: CGImage?
                manager.requestImage(for: asset, targetSize: requestSize, contentMode: .aspectFit,
                                     options: options) { image, _ in
                    photo = image?.cgImage(forProposedRect: nil, context: nil, hints: nil)
                }
                guard let photo, let tile = PhotoMosaicTileSet.makeTile(from: photo, aspect: aspect) else { return }
                identifiers.append(asset.localIdentifier)
                focuses.append(tile.focus)
                signatures += tile.signature
                means.append(tile.mean)
                meanLabs.append(tile.meanLab)
                pixels.append(contentsOf: tile.pixels)
                added = true
            }
            guard added else { continue }
            if identifiers.count % 25 == 0 { progress(identifiers.count, total) }
            if savePartial, identifiers.count % 200 == 0 {
                write(snapshot(), to: url, built: date)
            }
        }
        if !identifiers.isEmpty {
            write(snapshot(), to: url, built: date)
        }
        return identifiers.count
    }

    // MARK: File format
    //
    // Header: magic; tile width, height, count (UInt32); build date
    // (Float64); screen aspect (Float32). Then each identifier (UInt16
    // length + UTF-8), then the focuses, signatures, means and mean
    // L*a*b*s (Float32), then the tile pixels.

    private static let headerSize = 28

    private static func write(_ set: PhotoMosaicTileSet, to url: URL, built: Date) {
        var data = Data()
        func append<T>(_ value: T) { withUnsafeBytes(of: value) { data.append(contentsOf: $0) } }
        append(fileMagic)
        append(UInt32(PhotoMosaicTileSet.tileWidth))
        append(UInt32(set.tileHeight))
        append(UInt32(set.count))
        append(built.timeIntervalSinceReferenceDate)
        append(set.aspect)
        for identifier in set.identifiers {
            let utf8 = Array(identifier.utf8)
            append(UInt16(utf8.count))
            data.append(contentsOf: utf8)
        }
        for focus in set.focuses { append(focus.x); append(focus.y); append(focus.z); append(focus.w) }
        set.signatures.withUnsafeBytes { data.append(contentsOf: $0) }
        for mean in set.means { append(mean.x); append(mean.y); append(mean.z) }
        for lab in set.meanLabs { append(lab.x); append(lab.y); append(lab.z) }
        data.append(set.pixels)
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
        } catch {
            NSLog("Photo Mosaic: could not save the tile database: \(error)")
        }
    }

    private func readHeader() -> (count: Int, built: Date, aspect: Float)? {
        guard let handle = try? FileHandle(forReadingFrom: fileURL) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: Self.headerSize), data.count == Self.headerSize else { return nil }
        return data.withUnsafeBytes { raw in
            guard raw.loadUnaligned(fromByteOffset: 0, as: UInt32.self) == Self.fileMagic else { return nil }
            let count = raw.loadUnaligned(fromByteOffset: 12, as: UInt32.self)
            let built = raw.loadUnaligned(fromByteOffset: 16, as: Double.self)
            let aspect = raw.loadUnaligned(fromByteOffset: 24, as: Float.self)
            return (Int(count), Date(timeIntervalSinceReferenceDate: built), aspect)
        }
    }

    private static func read(from url: URL) -> PhotoMosaicTileSet? {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe), data.count >= headerSize else { return nil }
        return data.withUnsafeBytes { raw -> PhotoMosaicTileSet? in
            var offset = 0
            func read<T>(_ type: T.Type) -> T? {
                guard offset + MemoryLayout<T>.size <= raw.count else { return nil }
                defer { offset += MemoryLayout<T>.size }
                return raw.loadUnaligned(fromByteOffset: offset, as: T.self)
            }
            guard read(UInt32.self) == fileMagic,
                  read(UInt32.self) == UInt32(PhotoMosaicTileSet.tileWidth),
                  let height = read(UInt32.self), let count32 = read(UInt32.self),
                  read(Double.self) != nil, let aspect = read(Float.self),
                  Int(height) == PhotoMosaicTileSet.tileHeight(forAspect: aspect) else { return nil }
            let count = Int(count32)
            var identifiers: [String] = []
            identifiers.reserveCapacity(count)
            for _ in 0..<count {
                guard let length = read(UInt16.self), offset + Int(length) <= raw.count else { return nil }
                identifiers.append(String(decoding: raw[offset..<(offset + Int(length))], as: UTF8.self))
                offset += Int(length)
            }
            var focuses: [SIMD4<Float>] = []
            focuses.reserveCapacity(count)
            for _ in 0..<count {
                guard let x0 = read(Float.self), let y0 = read(Float.self),
                      let x1 = read(Float.self), let y1 = read(Float.self) else { return nil }
                focuses.append(SIMD4(x0, y0, x1, y1))
            }
            var signatures = [Float](repeating: 0, count: count * 27)
            for k in 0..<(count * 27) { guard let v = read(Float.self) else { return nil }; signatures[k] = v }
            func vectors() -> [SIMD3<Float>]? {
                var result: [SIMD3<Float>] = []
                result.reserveCapacity(count)
                for _ in 0..<count {
                    guard let x = read(Float.self), let y = read(Float.self), let z = read(Float.self) else { return nil }
                    result.append(SIMD3(x, y, z))
                }
                return result
            }
            guard let means = vectors(), let meanLabs = vectors() else { return nil }
            let pixelBytes = count * PhotoMosaicTileSet.tileWidth * Int(height) * 4
            guard offset + pixelBytes <= raw.count else { return nil }
            let pixels = Data(raw[offset..<(offset + pixelBytes)])
            return PhotoMosaicTileSet(aspect: aspect, identifiers: identifiers, focuses: focuses, signatures: signatures,
                                      means: means, meanLabs: meanLabs, pixels: pixels)
        }
    }
}
