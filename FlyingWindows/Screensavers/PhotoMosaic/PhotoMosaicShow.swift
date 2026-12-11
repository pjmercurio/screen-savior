import Cocoa
import Metal
import Photos
import simd

/// Per-cell data for the instanced tile draw (matches `PMInstance` in
/// PhotoMosaicShaders.metal).
struct PhotoMosaicInstance {
    var layer: UInt32
    /// Non-zero while a sharper copy of the tile is drawn instead.
    var hidden: UInt32
    var delay: Float
    var padding: Float = 0
    var tintOffset: SIMD4<Float>
}

/// Makes Metal textures from photos and thumbnails, off the main thread.
enum PhotoMosaicTextures {

    /// The photo as an sRGB, mipmapped texture, at most `maxDimension` on a side.
    static func texture(from image: CGImage, device: MTLDevice, queue: MTLCommandQueue,
                        maxDimension: Int = 4096) -> MTLTexture? {
        let scale = min(1, CGFloat(maxDimension) / CGFloat(max(image.width, image.height)))
        let width = max(Int(CGFloat(image.width) * scale), 1), height = max(Int(CGFloat(image.height) * scale), 1)
        guard let pixels = PhotoMosaicColor.render(image, width: width, height: height) else { return nil }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: width,
                                                                  height: height, mipmapped: true)
        descriptor.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        pixels.withUnsafeBytes { bytes in
            texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0,
                            withBytes: bytes.baseAddress!, bytesPerRow: width * 4)
        }
        generateMipmaps(texture, queue: queue)
        return texture
    }

    /// Layers per texture array (Metal's limit), and how many arrays the
    /// shader takes.
    static let layersPerAtlas = 2048
    static let maximumAtlases = 4

    /// Every tile thumbnail, one layer each, across up to `maximumAtlases`
    /// 2D texture arrays: tile i is layer i % 2048 of array i / 2048.
    static func atlases(from set: PhotoMosaicTileSet, device: MTLDevice, queue: MTLCommandQueue) -> [MTLTexture]? {
        let count = min(set.count, layersPerAtlas * maximumAtlases)
        var atlases: [MTLTexture] = []
        var first = 0
        while first < count {
            let descriptor = MTLTextureDescriptor()
            descriptor.textureType = .type2DArray
            descriptor.pixelFormat = .rgba8Unorm
            descriptor.width = PhotoMosaicTileSet.tileWidth
            descriptor.height = set.tileHeight
            descriptor.arrayLength = min(count - first, layersPerAtlas)
            descriptor.mipmapLevelCount = 1 + Int(log2(Double(PhotoMosaicTileSet.tileWidth)))
            descriptor.usage = .shaderRead
            guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
            set.pixels.withUnsafeBytes { bytes in
                for layer in 0..<descriptor.arrayLength {
                    texture.replace(region: MTLRegionMake2D(0, 0, descriptor.width, descriptor.height), mipmapLevel: 0,
                                    slice: layer, withBytes: bytes.baseAddress! + (first + layer) * set.tileBytes,
                                    bytesPerRow: descriptor.width * 4, bytesPerImage: set.tileBytes)
                }
            }
            generateMipmaps(texture, queue: queue)
            atlases.append(texture)
            first += descriptor.arrayLength
        }
        return atlases.isEmpty ? nil : atlases
    }

    private static func generateMipmaps(_ texture: MTLTexture, queue: MTLCommandQueue) {
        guard let commandBuffer = queue.makeCommandBuffer(), let blit = commandBuffer.makeBlitCommandEncoder() else { return }
        blit.generateMipmaps(for: texture)
        blit.endEncoding()
        commandBuffer.commit()
        commandBuffer.waitUntilCompleted()
    }
}

/// The Photo Mosaic cycle, driven a frame at a time from the main thread:
///
/// 1. **Holding** — the current photo fills the screen.
/// 2. **Zooming** — the camera pulls back: the photo is one tile of a mosaic
///    of the next photo, made of the database's thumbnails.
/// 3. **Mosaic** — the whole mosaic holds for a moment.
/// 4. **Dissolving** — the tiles fade out, cell by cell, revealing the next
///    photo itself, which becomes the current photo.
///
/// The next photo is loaded and its mosaic planned in the background while
/// the current one holds; the tiles nearest the zoom point (which are shown
/// large) get sharper copies loaded from the library on the way.
final class PhotoMosaicShow {

    struct Photo {
        let tile: Int
        let texture: MTLTexture
        let aspect: Float
        /// Where the photo's subject is, which its crops are aimed at.
        let focus: SIMD4<Float>
    }

    struct Prepared {
        let photo: Photo
        let plan: PhotoMosaicPlan
        let instances: MTLBuffer
    }

    /// Fetches a photo by library identifier at (at least) a pixel size,
    /// filling that shape, optionally from iCloud. Completion runs on the
    /// main thread.
    typealias Fetcher = (_ identifier: String, _ size: CGSize, _ network: Bool,
                         _ completion: @escaping (CGImage?) -> Void) -> Void

    struct SharpTile {
        let texture: MTLTexture
        let aspect: Float
        let focus: SIMD4<Float>
    }

    enum Phase {
        case starting, holding, zooming, mosaic, dissolving
    }

    let tileSet: PhotoMosaicTileSet
    /// The tile thumbnails (see `PhotoMosaicTextures.atlases`).
    let atlases: [MTLTexture]
    let columns: Int
    let tint: Float
    let screenAspect: Float

    private(set) var phase: Phase = .starting
    private(set) var phaseTime: Double = 0
    private(set) var current: Photo?
    private(set) var next: Prepared?
    /// Sharper copies of the tiles around the zoom point, by cell.
    private(set) var sharpTiles: [Int: SharpTile] = [:]
    /// The very first photo fades in from black.
    private(set) var firstFade: Float = 0

    private let device: MTLDevice
    private let queue: MTLCommandQueue
    private let speed: Double
    private let pixelSize: CGSize
    private let fetcher: Fetcher
    private let work = DispatchQueue(label: "PhotoMosaicShow", qos: .userInitiated, attributes: .concurrent)
    /// Sharp tiles are made one at a time, so they don't crowd out the
    /// next photo's preparation.
    private let sharpWork = DispatchQueue(label: "PhotoMosaicShow.sharp", qos: .utility)
    private var generation = 0
    /// Bumped whenever `next` changes, so late sharp tiles for an older
    /// mosaic are ignored.
    private var preparedID = 0
    private var isPreparing = false
    /// Innermost-ring sharp tiles still loading; the zoom waits for them
    /// (up to `innerTileWait` past the hold), as they're shown nearly full
    /// screen.
    private var pendingInnerTiles = 0
    private let innerTileWait = 6.0
    private var recent: [Int] = []
    private var firstHoldDone = false

    private var holdDuration: Double { (firstHoldDone ? 4 : 5) / speed }
    private var zoomDuration: Double { 14 / speed }
    private var mosaicDuration: Double { 2.5 / speed }
    private var dissolveDuration: Double { 3.5 / speed }

    init(device: MTLDevice, queue: MTLCommandQueue, tileSet: PhotoMosaicTileSet, atlases: [MTLTexture],
         settings: PhotoMosaicSettings, pixelSize: CGSize, fetcher: Fetcher? = nil) {
        self.device = device
        self.queue = queue
        self.tileSet = tileSet
        self.atlases = atlases
        columns = settings.tilesAcross
        tint = Float(settings.tint)
        speed = settings.speed
        self.pixelSize = pixelSize
        screenAspect = Float(pixelSize.width / max(pixelSize.height, 1))
        self.fetcher = fetcher ?? Self.fetchFromPhotos
    }

    func start() {
        loadFirstPhoto(attempt: 0)
    }

    func stop() {
        generation += 1
        preparedID += 1
    }

    // MARK: Timeline

    func advance(by dt: Double) {
        phaseTime += dt
        switch phase {
        case .starting:
            break
        case .holding:
            if !firstHoldDone { firstFade = Float(min(phaseTime / 1.5, 1)) }
            if phaseTime >= holdDuration, next != nil,
               pendingInnerTiles == 0 || phaseTime >= holdDuration + innerTileWait {
                firstHoldDone = true
                firstFade = 1
                enter(.zooming)
            }
        case .zooming:
            if phaseTime >= zoomDuration { enter(.mosaic) }
        case .mosaic:
            if phaseTime >= mosaicDuration { enter(.dissolving) }
        case .dissolving:
            if phaseTime >= dissolveDuration, let next {
                current = next.photo
                self.next = nil
                sharpTiles = [:]
                preparedID += 1
                enter(.holding)
                prepareNext(attempt: 0)
            }
        }
    }

    private func enter(_ phase: Phase) {
        self.phase = phase
        phaseTime = 0
    }

    /// The camera, in grid units (cells are 1×1, row 0 at the top): the
    /// centre of the view, and how many cells wide it is.
    var camera: (center: SIMD2<Float>, width: Float) {
        guard let plan = next?.plan else {
            return (SIMD2(0.5, 0.5), 1)
        }
        let n = Float(plan.columns)
        let progress: Float
        switch phase {
        case .zooming: progress = Self.smoothstep(Float(phaseTime / zoomDuration))
        case .mosaic, .dissolving: progress = 1
        default: progress = 0
        }
        // Zooming out at a steady rate (exponentially), keeping the previous
        // photo's cell drifting smoothly from the centre to its place.
        let width = powf(n, progress)
        let anchor = SIMD2(Float(plan.anchorColumn) + 0.5, Float(plan.anchorRow) + 0.5)
        let center = anchor + (SIMD2(n / 2, n / 2) - anchor) * ((width - 1) / max(n - 1, 1))
        return (center, width)
    }

    /// How strongly tiles are tinted right now (eased in during the zoom so
    /// the first frame matches the photo exactly).
    var currentTint: Float {
        switch phase {
        case .zooming: return tint * Self.smoothstep(Float(phaseTime / zoomDuration))
        case .mosaic, .dissolving: return tint
        default: return 0
        }
    }

    /// Dissolve progress 0…1, or nil when not dissolving.
    var dissolveProgress: Float? {
        phase == .dissolving ? Float(min(phaseTime / dissolveDuration, 1)) : nil
    }

    /// A cell's opacity at dissolve progress `p` (matches the shader).
    static func cellAlpha(delay: Float, progress p: Float) -> Float {
        1 - smoothstep((p - delay * 0.6) / 0.4)
    }

    static func smoothstep(_ x: Float) -> Float {
        let t = min(max(x, 0), 1)
        return t * t * (3 - 2 * t)
    }

    // MARK: Loading

    private func pickPhoto(excluding excluded: Int?) -> Int {
        let count = tileSet.count
        for _ in 0..<20 {
            let candidate = Int.random(in: 0..<count)
            if candidate != excluded && !recent.contains(candidate) { return candidate }
        }
        var candidate = Int.random(in: 0..<count)
        if candidate == excluded { candidate = (candidate + 1) % count }
        return candidate
    }

    private func remember(_ tile: Int) {
        recent.append(tile)
        if recent.count > min(50, tileSet.count / 2) { recent.removeFirst() }
    }

    private func loadFirstPhoto(attempt: Int) {
        guard attempt < 8 else {
            NSLog("Photo Mosaic: couldn't load any photos to start with")
            return
        }
        let tile = pickPhoto(excluding: nil)
        let generation = generation
        loadFullPhoto(tile: tile) { [weak self] photo in
            guard let self, generation == self.generation else { return }
            guard let photo else { self.loadFirstPhoto(attempt: attempt + 1); return }
            self.remember(tile)
            self.current = photo
            self.enter(.holding)
            self.prepareNext(attempt: 0)
        }
    }

    /// Loads the next photo, plans its mosaic around the current one, and
    /// starts fetching sharper tiles for the middle of it.
    private func prepareNext(attempt: Int) {
        guard let current, !isPreparing else { return }
        guard attempt < 8 else {
            NSLog("Photo Mosaic: couldn't load a next photo")
            return
        }
        isPreparing = true
        let tile = pickPhoto(excluding: current.tile)
        let generation = generation
        let (columns, aspect, set, anchor, device) = (self.columns, screenAspect, tileSet, current.tile, self.device)

        fetchImage(tile: tile, size: pixelSize, network: true) { [weak self] image in
            guard let self, generation == self.generation else { return }
            guard let image else {
                self.isPreparing = false
                self.prepareNext(attempt: attempt + 1)
                return
            }
            self.work.async { [weak self] in
                guard let self else { return }
                let texture = PhotoMosaicTextures.texture(from: image, device: device, queue: self.queue)
                let plan = PhotoMosaicPlanner.plan(target: image, focus: set.focuses[tile], screenAspect: aspect,
                                                   columns: columns, tiles: set, anchor: anchor, targetTile: tile)
                let instances = plan.flatMap { Self.makeInstances(plan: $0, device: device) }
                DispatchQueue.main.async {
                    guard generation == self.generation else { return }
                    self.isPreparing = false
                    guard let texture, let plan, let instances else {
                        self.prepareNext(attempt: attempt + 1)
                        return
                    }
                    self.remember(tile)
                    self.next = Prepared(photo: Photo(tile: tile, texture: texture,
                                                      aspect: Float(image.width) / Float(max(image.height, 1)),
                                                      focus: set.focuses[tile]),
                                         plan: plan, instances: instances)
                    self.sharpTiles = [:]
                    self.preparedID += 1
                    self.loadSharpTiles(plan: plan)
                }
            }
        }
    }

    private static func makeInstances(plan: PhotoMosaicPlan, device: MTLDevice) -> MTLBuffer? {
        var instances = [PhotoMosaicInstance]()
        instances.reserveCapacity(plan.tiles.count)
        for cell in 0..<plan.tiles.count {
            instances.append(PhotoMosaicInstance(
                layer: UInt32(plan.tiles[cell]),
                // The previous photo's cell is always drawn from its full image.
                hidden: cell == plan.anchorCell ? 1 : 0,
                delay: plan.delays[cell],
                tintOffset: SIMD4(plan.tintOffsets[cell], 0)))
        }
        return device.makeBuffer(bytes: instances, length: instances.count * MemoryLayout<PhotoMosaicInstance>.stride,
                                 options: .storageModeShared)
    }

    /// Rings of cells around the zoom point are on screen at sizes far
    /// larger than the thumbnails: ring r first appears at roughly
    /// 1/(2r) of the screen's width, so it gets a copy about a third of
    /// the screen wide over r — until that's no sharper than a thumbnail.
    ///
    /// The two innermost rings (at most 24 photos, shown largest) may be
    /// downloaded from iCloud: with "Optimize Mac Storage" the Mac often
    /// only keeps small previews, which look pixelated that big. The outer
    /// rings make do with what's on the Mac.
    private func loadSharpTiles(plan: PhotoMosaicPlan) {
        let preparedID = preparedID
        pendingInnerTiles = 0
        let n = plan.columns
        let screenWidth = pixelSize.width
        var ring = 1
        while ring <= n, screenWidth / CGFloat(3 * ring) >= CGFloat(2 * PhotoMosaicTileSet.tileWidth) {
            let width = screenWidth / CGFloat(3 * ring)
            let size = CGSize(width: width, height: width / CGFloat(screenAspect))
            for row in (plan.anchorRow - ring)...(plan.anchorRow + ring) {
                for column in (plan.anchorColumn - ring)...(plan.anchorColumn + ring)
                where max(abs(row - plan.anchorRow), abs(column - plan.anchorColumn)) == ring {
                    guard row >= 0, row < n, column >= 0, column < n else { continue }
                    let cell = row * n + column
                    let tile = Int(plan.tiles[cell])
                    let isInner = ring == 1
                    if isInner { pendingInnerTiles += 1 }
                    let finishInner = { [weak self] in
                        guard let self, isInner, preparedID == self.preparedID else { return }
                        self.pendingInnerTiles = max(self.pendingInnerTiles - 1, 0)
                    }
                    fetchImage(tile: tile, size: size, network: ring <= 2) { [weak self] image in
                        guard let self, preparedID == self.preparedID else { return }
                        guard let image else {
                            NSLog("Photo Mosaic: no sharp copy of a ring-\(ring) tile; using its thumbnail")
                            finishInner()
                            return
                        }
                        if CGFloat(min(image.width, image.height)) < min(size.width, size.height) * 0.5 {
                            NSLog("Photo Mosaic: ring-\(ring) tile came back at \(image.width)×\(image.height), wanted about \(Int(size.width))×\(Int(size.height))")
                        }
                        let focus = self.tileSet.focuses[tile]
                        self.sharpWork.async { [weak self] in
                            guard let self,
                                  let texture = PhotoMosaicTextures.texture(from: image, device: self.device,
                                                                            queue: self.queue,
                                                                            maxDimension: Int(size.width * 2)) else {
                                DispatchQueue.main.async { finishInner() }
                                return
                            }
                            let aspect = Float(image.width) / Float(max(image.height, 1))
                            DispatchQueue.main.async {
                                finishInner()
                                guard preparedID == self.preparedID, let next = self.next else { return }
                                self.sharpTiles[cell] = SharpTile(texture: texture, aspect: aspect, focus: focus)
                                let instances = next.instances.contents().bindMemory(to: PhotoMosaicInstance.self,
                                                                                     capacity: n * n)
                                instances[cell].hidden = 1
                            }
                        }
                    }
                }
            }
            ring += 1
        }
    }

    private func loadFullPhoto(tile: Int, completion: @escaping (Photo?) -> Void) {
        fetchImage(tile: tile, size: pixelSize, network: true) { [weak self] image in
            guard let self, let image else { completion(nil); return }
            self.work.async { [weak self] in
                guard let self else { return }
                let texture = PhotoMosaicTextures.texture(from: image, device: self.device, queue: self.queue)
                DispatchQueue.main.async {
                    completion(texture.map { Photo(tile: tile, texture: $0,
                                                   aspect: Float(image.width) / Float(max(image.height, 1)),
                                                   focus: self.tileSet.focuses[tile]) })
                }
            }
        }
    }

    private func fetchImage(tile: Int, size: CGSize, network: Bool, completion: @escaping (CGImage?) -> Void) {
        fetcher(tileSet.identifiers[tile], size, network, completion)
    }

    /// The real `Fetcher`: PhotoKit.
    static func fetchFromPhotos(identifier: String, size: CGSize, network: Bool,
                                completion: @escaping (CGImage?) -> Void) {
        // Asset lookups aren't free, and a mosaic asks for a few hundred.
        DispatchQueue.global(qos: .userInitiated).async {
            guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [identifier], options: nil).firstObject else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            let options = PHImageRequestOptions()
            options.deliveryMode = .highQualityFormat
            options.resizeMode = .fast
            options.isNetworkAccessAllowed = network
            PHImageManager.default().requestImage(for: asset, targetSize: size, contentMode: .aspectFill,
                                                  options: options) { image, _ in
                let cgImage = image?.cgImage(forProposedRect: nil, context: nil, hints: nil)
                DispatchQueue.main.async { completion(cgImage) }
            }
        }
    }
}
