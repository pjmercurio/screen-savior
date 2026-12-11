import Cocoa
import Metal
import MetalKit
import simd

/// Must match `FOInstance` in FlyingObjectsShaders.metal.
private struct FlyingObjectsInstance {
    var center: SIMD2<Float>
    var halfSize: Float
    var rotation: Float
    var alpha: Float
    var pad: Float = 0
    var uvOrigin: SIMD2<Float>
    var uvSize: SIMD2<Float>
}

/// Flies a field of textured sprites through depth, like a classic
/// starfield: each object has a 3D position, is projected onto the screen,
/// and is drawn far-to-near as one instanced draw call.
final class FlyingObjectsRenderer: NSObject, MTKViewDelegate {

    /// The settings the renderer draws with. Changing them takes effect on
    /// the next frame (the Options window's live preview relies on that).
    struct Config {
        var direction: FlyingObjectsSettings.Direction
        var speed: Float
        var count: Int
        var size: Float
        var falloff: Float
        var spin: Float
        var motionBlur: Float
        var background: MTLClearColor

        init(_ settings: FlyingObjectsSettings) {
            direction = settings.direction
            speed = Float(settings.speed)
            count = Int(settings.density.rounded())
            size = Float(settings.size)
            falloff = Float(settings.falloff)
            spin = Float(settings.spin)
            motionBlur = Float(settings.motionBlur)
            background = Self.clearColor(settings.background)
        }

        static func clearColor(_ color: NSColor) -> MTLClearColor {
            let c = color.usingColorSpace(.sRGB) ?? .black
            return MTLClearColor(red: Double(c.redComponent), green: Double(c.greenComponent),
                                 blue: Double(c.blueComponent), alpha: 1)
        }
    }

    private struct Object {
        var position: SIMD3<Float>
        var rotation: Float
        /// -1…1, times the Spin setting = turns per second (×½).
        var spinBias: Float
        var scale: Float
        var cell: Int
        /// For objects that pop (bubbles): the depth they pop at, flying
        /// toward the camera, and how long ago they popped (nil until then).
        var popDepth: Float
        var popAge: Float?
    }

    // Depth range of the field; the screen edge is at |x| = z·aspect, |y| = z.
    private static let near: Float = 0.02
    private static let far: Float = 1.0
    /// How far beyond the screen edge (at the far plane) objects are spawned,
    /// so big ones can drift in from outside.
    private static let spread: Float = 1.15
    /// Half-size of an object at depth 1, as a fraction of half the screen height.
    private static let baseHalfSize: Float = 0.03
    /// Depth units per second at 1× speed (the field is crossed in ~3 s).
    private static let baseSpeed: Float = 0.3
    /// At full motion blur, each object trails where it was this long ago.
    private static let maxShutter: Float = 0.14
    /// The most copies one object's motion-blur trail is drawn with.
    private static let maxBlurSamples = 40
    /// Poppable objects pop somewhere in this depth range, just before they
    /// would reach the camera, if they're near the middle of the screen then.
    private static let popDepths: ClosedRange<Float> = 0.08...0.16
    /// How near the middle a poppable object must be to pop: its distance
    /// from the centre of the screen, in units of half the screen height.
    private static let popRadius: Float = 0.3
    /// How long a pop's burst takes to fly apart and fade, in seconds.
    private static let popDuration: Float = 0.28

    private let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private let sampler: MTLSamplerState
    private let atlas: MTLTexture
    private let cells: [(origin: SIMD2<Float>, size: SIMD2<Float>)]
    /// For each sprite's cell, the cell of its burst picture (if it pops).
    private let burstCells: [Int?]

    var config: Config {
        didSet { matchCount() }
    }
    private var aspect: Float
    private var objects: [Object] = []
    private var lastTime: CFTimeInterval?

    init?(device: MTLDevice, colorPixelFormat: MTLPixelFormat, aspect: Float, sprites: [FlyingObjectsSprite], config: Config) {
        self.device = device
        self.config = config
        self.aspect = aspect
        guard !sprites.isEmpty,
              let queue = device.makeCommandQueue(),
              let library = device.makeDefaultLibrary(),
              let vertexFunction = library.makeFunction(name: "flyingObjectsVertex"),
              let fragmentFunction = library.makeFunction(name: "flyingObjectsFragment") else {
            NSLog("Flying Objects: could not load Metal shaders")
            return nil
        }
        commandQueue = queue

        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = vertexFunction
        descriptor.fragmentFunction = fragmentFunction
        let attachment = descriptor.colorAttachments[0]!
        attachment.pixelFormat = colorPixelFormat
        attachment.isBlendingEnabled = true
        attachment.sourceRGBBlendFactor = .one
        attachment.sourceAlphaBlendFactor = .one
        attachment.destinationRGBBlendFactor = .oneMinusSourceAlpha
        attachment.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        guard let pipeline = try? device.makeRenderPipelineState(descriptor: descriptor) else { return nil }
        self.pipeline = pipeline

        let samplerDescriptor = MTLSamplerDescriptor()
        samplerDescriptor.minFilter = .linear
        samplerDescriptor.magFilter = .linear
        samplerDescriptor.mipFilter = .linear
        samplerDescriptor.sAddressMode = .clampToEdge
        samplerDescriptor.tAddressMode = .clampToEdge
        guard let sampler = device.makeSamplerState(descriptor: samplerDescriptor) else { return nil }
        self.sampler = sampler

        // The atlas holds every sprite, then every burst after them.
        var images = sprites.map(\.image)
        var burstCells: [Int?] = []
        for sprite in sprites {
            if let burst = sprite.burst {
                burstCells.append(images.count)
                images.append(burst)
            } else {
                burstCells.append(nil)
            }
        }
        guard let (atlas, cells) = Self.makeAtlas(images: images, device: device, queue: queue) else { return nil }
        self.atlas = atlas
        self.cells = cells
        self.burstCells = burstCells

        super.init()

        matchCount()
    }

    /// Adds or removes objects to match the Density setting.
    private func matchCount() {
        let target = max(1, config.count)
        if objects.count > target {
            objects.removeLast(objects.count - target)
        } else if objects.count < target {
            objects += (objects.count..<target).map { _ in makeObject(z: Float.random(in: Self.near...Self.far)) }
        }
    }

    // MARK: Simulation

    private func makeObject(z: Float) -> Object {
        let x = Float.random(in: -1...1) * Self.spread * aspect
        let y = Float.random(in: -1...1) * Self.spread
        return Object(position: SIMD3(x, y, z),
                      rotation: Float.random(in: 0..<(2 * .pi)),
                      spinBias: Float.random(in: -1...1),
                      scale: Float.random(in: 0.7...1.3),
                      cell: Int.random(in: 0..<burstCells.count),
                      popDepth: Float.random(in: Self.popDepths),
                      popAge: nil)
    }

    private func step(dt: Float) {
        let dz = Self.baseSpeed * config.speed * dt
        for i in objects.indices {
            objects[i].rotation += objects[i].spinBias * config.spin * .pi * dt
            switch config.direction {
            case .towardYou:
                if let age = objects[i].popAge {
                    // Popped: hold still while the burst flies apart, then start over far away.
                    objects[i].popAge = age + dt
                    if age + dt > Self.popDuration {
                        objects[i] = makeObject(z: Self.far - Float.random(in: 0...0.02))
                    }
                    continue
                }
                objects[i].position.z -= dz
                let o = objects[i]
                if burstCells[o.cell] != nil, o.position.z < o.popDepth,
                   simd_length(SIMD2(o.position.x, o.position.y) / o.position.z) < Self.popRadius {
                    objects[i].popAge = 0
                } else if o.position.z < Self.near {
                    objects[i] = makeObject(z: Self.far - Float.random(in: 0...0.02))
                }
            case .awayFromYou:
                objects[i].position.z += dz
                if objects[i].position.z > Self.far {
                    objects[i] = makeObject(z: Self.near + Float.random(in: 0...0.02))
                }
            }
        }
    }

    private func instances() -> [FlyingObjectsInstance] {
        // Motion blur: each object also leaves fading copies of itself where
        // it was over the last `shutter` seconds, oldest drawn first. The
        // number of copies follows how far it moved on screen, so a trail
        // stays smooth however long it is.
        let blur = max(0, min(1, config.motionBlur))
        let shutter = Self.maxShutter * blur
        let velocity = Self.baseSpeed * config.speed * (config.direction == .towardYou ? -1 : 1)

        var out: [FlyingObjectsInstance] = []
        out.reserveCapacity(objects.count * (blur > 0 ? 4 : 1))
        for o in objects.sorted(by: { $0.position.z > $1.position.z }) {
            if let age = o.popAge, let burst = burstCells[o.cell] {
                // The burst grows outward and fades.
                let t = min(1, age / Self.popDuration)
                let z = o.position.z
                let grow = 1 + 0.6 * (1 - (1 - t) * (1 - t))
                let alpha = depthAlpha(z) * pow(1 - t, 1.5)
                let halfSize = Self.baseHalfSize * config.size * o.scale / z * grow
                out.append(FlyingObjectsInstance(center: SIMD2(o.position.x / z / aspect, o.position.y / z),
                                                 halfSize: halfSize, rotation: o.rotation, alpha: alpha,
                                                 uvOrigin: cells[burst].origin, uvSize: cells[burst].size))
                continue
            }
            let cell = cells[o.cell]
            let halfSizeNow = Self.baseHalfSize * config.size * o.scale / o.position.z
            var samples = 1
            if shutter > 0 {
                let zThen = max(Self.near * 0.5, o.position.z - velocity * shutter)
                let moved = simd_length(SIMD2(o.position.x, o.position.y) * (1 / zThen - 1 / o.position.z))
                samples = 1 + min(Self.maxBlurSamples, Int((moved / max(halfSizeNow * 0.12, 0.0005)).rounded(.up)))
            }
            for j in stride(from: samples - 1, through: 0, by: -1) {
                let ago = samples > 1 ? shutter * Float(j) / Float(samples - 1) : 0
                let z = o.position.z - velocity * ago
                guard z > Self.near * 0.5 else { continue }
                var alpha = depthAlpha(z)
                if j > 0 { alpha *= 0.22 * (1 - Float(j) / Float(samples)) }
                guard alpha > 0.003 else { continue }

                let halfSize = Self.baseHalfSize * config.size * o.scale / z
                let center = SIMD2(o.position.x / z / aspect, o.position.y / z)
                guard abs(center.x) - halfSize * 1.42 / aspect < 1, abs(center.y) - halfSize * 1.42 < 1 else { continue }
                let rotation = o.rotation - o.spinBias * config.spin * .pi * ago
                out.append(FlyingObjectsInstance(center: center, halfSize: halfSize, rotation: rotation, alpha: alpha,
                                                 uvOrigin: cell.origin, uvSize: cell.size))
            }
        }
        return out
    }

    /// How visible an object is at depth z: the falloff into the distance,
    /// a fade-in at the far end (no popping) and a fade-out just before it
    /// passes the camera.
    private func depthAlpha(_ z: Float) -> Float {
        let t = (z - Self.near) / (Self.far - Self.near)
        let exponent = config.falloff * 4
        var alpha = exponent > 0 ? pow(max(0, 1 - t), exponent) : 1
        alpha *= smoothstep(1.0, 0.88, t)
        alpha *= smoothstep(Self.near, Self.near * 3.5, z)
        return alpha
    }

    // MARK: MTKViewDelegate

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        if size.height > 0 { aspect = Float(size.width / size.height) }
    }

    func draw(in view: MTKView) {
        let now = CACurrentMediaTime()
        let dt = lastTime.map { Float(min(now - $0, 0.1)) } ?? 1.0 / 60
        lastTime = now
        step(dt: dt)

        view.clearColor = config.background
        guard let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
              let commands = commandQueue.makeCommandBuffer(),
              let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }

        let list = instances()
        if !list.isEmpty,
           let buffer = device.makeBuffer(bytes: list, length: MemoryLayout<FlyingObjectsInstance>.stride * list.count,
                                          options: .storageModeShared) {
            var aspect = self.aspect
            encoder.setRenderPipelineState(pipeline)
            encoder.setVertexBuffer(buffer, offset: 0, index: 0)
            encoder.setVertexBytes(&aspect, length: MemoryLayout<Float>.size, index: 1)
            encoder.setFragmentTexture(atlas, index: 0)
            encoder.setFragmentSamplerState(sampler, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: list.count)
        }
        encoder.endEncoding()
        commands.present(drawable)
        commands.commit()
    }

    #if DEBUG
    /// Runs the simulation for `seconds`, then draws one frame offscreen
    /// (for checking the look without a display).
    func snapshot(width: Int, height: Int, seconds: Float) -> CGImage? {
        aspect = Float(width) / Float(height)
        objects = (0..<objects.count).map { _ in makeObject(z: Float.random(in: Self.near...Self.far)) }
        for _ in 0..<Int(seconds * 60) { step(dt: 1.0 / 60) }

        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height,
                                                                  mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .managed
        guard let target = device.makeTexture(descriptor: descriptor),
              let commands = commandQueue.makeCommandBuffer() else { return nil }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = config.background
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        let list = instances()
        if let buffer = device.makeBuffer(bytes: list, length: MemoryLayout<FlyingObjectsInstance>.stride * max(1, list.count)) {
            var aspect = self.aspect
            encoder.setRenderPipelineState(pipeline)
            encoder.setVertexBuffer(buffer, offset: 0, index: 0)
            encoder.setVertexBytes(&aspect, length: MemoryLayout<Float>.size, index: 1)
            encoder.setFragmentTexture(atlas, index: 0)
            encoder.setFragmentSamplerState(sampler, index: 0)
            if !list.isEmpty {
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: list.count)
            }
        }
        encoder.endEncoding()
        if let blit = commands.makeBlitCommandEncoder() {
            blit.synchronize(resource: target)
            blit.endEncoding()
        }
        commands.commit()
        commands.waitUntilCompleted()

        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        target.getBytes(&bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue
                                                | CGBitmapInfo.byteOrder32Little.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
    #endif

    // MARK: Atlas

    /// Packs the images into one mipmapped texture, a grid of square cells.
    private static func makeAtlas(images: [CGImage], device: MTLDevice, queue: MTLCommandQueue)
        -> (MTLTexture, [(origin: SIMD2<Float>, size: SIMD2<Float>)])? {
        let cell = FlyingObjectsArt.cellSize
        let columns = min(images.count, 8)
        let rows = (images.count + columns - 1) / columns
        let width = columns * cell, height = rows * cell

        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        var cells: [(origin: SIMD2<Float>, size: SIMD2<Float>)] = []
        for (i, image) in images.enumerated() {
            let col = i % columns, row = i / columns
            // CG's origin is bottom-left; the texture's (and the uvs') is top-left.
            let y: Int = height - (row + 1) * cell
            ctx.draw(image, in: CGRect(x: col * cell, y: y, width: cell, height: cell))
            let u: Float = Float(col * cell) / Float(width)
            let v: Float = Float(row * cell) / Float(height)
            let du: Float = Float(cell) / Float(width)
            let dv: Float = Float(cell) / Float(height)
            cells.append((origin: SIMD2<Float>(u, v), size: SIMD2<Float>(du, dv)))
        }
        guard let data = ctx.data else { return nil }

        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: width, height: height,
                                                                  mipmapped: true)
        descriptor.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: data,
                        bytesPerRow: width * 4)
        if let commands = queue.makeCommandBuffer(), let blit = commands.makeBlitCommandEncoder() {
            blit.generateMipmaps(for: texture)
            blit.endEncoding()
            commands.commit()
            commands.waitUntilCompleted()
        }
        return (texture, cells)
    }
}

private func smoothstep(_ edge0: Float, _ edge1: Float, _ x: Float) -> Float {
    let t = max(0, min(1, (x - edge0) / (edge1 - edge0)))
    return t * t * (3 - 2 * t)
}
