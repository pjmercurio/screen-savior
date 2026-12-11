import Cocoa
import Metal
import MetalKit
import simd

/// Must match `LGUniforms` in LotsaGlassShaders.metal.
private struct LotsaGlassUniforms {
    var modelView: simd_float4x4
    var projection: simd_float4x4
    var camera: SIMD4<Float>
    var phases0: SIMD4<Float>
    var phases1: SIMD4<Float>
    var phases2: SIMD4<Float>
    var firstMode: Int32
    var secondMode: Int32
    var fade: Float
    var pad: Float = 0
}

/// Which shape the glass is, and which it's becoming — the original's
/// `currmode`/`nextmode` clock (`-[LGLotsaGlassView animateOneFrame]` and
/// `-pickNewMode`). It starts as a plain sphere and, every
/// 4 + 100·(1 − rate)² seconds, picks a different one of the seven other
/// shapes and morphs into it over 4 seconds.
struct LotsaGlassTimeline {
    static let shapeCount = 8          // Spherical + 7 distortions
    static let morphDuration = 4.0

    var time: Double = 0
    var currentMode = 0
    var nextMode = 0
    var currentTime: Double = 0
    var nextTime: Double = 0
    var switchTime: Double

    init(rate: Double) {
        switchTime = 4 + 100 * (1 - rate) * (1 - rate)
    }

    mutating func advance(by dt: Double) {
        time += dt
        if time > nextTime {
            currentMode = nextMode
            currentTime = nextTime
            repeat {
                nextMode = Int.random(in: 1..<Self.shapeCount)
            } while nextMode == currentMode
            nextTime = currentTime + switchTime
        }
    }

    /// Smoothstep from the current shape (0) to the next (1) over 4 s.
    var fade: Float {
        let d = time - currentTime
        guard d < Self.morphDuration else { return 1 }
        return Float(d * d * 0.0625 * (3 - 0.5 * d))
    }
}

/// Renders Lotsa Glass: a slowly tumbling blob of glass (refractive index
/// 2.5) over black, morphing between eight shapes. Through it you see a
/// dark watercolour environment cube, dimmed by the Fresnel reflectance,
/// with sphere-mapped highlights added on top.
///
/// Reverse-engineered from the original's x86_64 binary (LotsaGlass 1.3,
/// c3.cx): `LGSlicedObject`'s sphere mesh, the eight `LG…Distortion`
/// radius functions, and `LGSphericalObject`'s per-vertex refraction and
/// Fresnel. The original computed every vertex on the CPU; here the same
/// math runs in the vertex shader.
final class LotsaGlassRenderer: NSObject, MTKViewDelegate {

    private let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private let depthState: MTLDepthStencilState
    private let sampler: MTLSamplerState
    private let environment: MTLTexture
    private let highlights: MTLTexture
    private let vertexBuffer: MTLBuffer
    private let indexBuffer: MTLBuffer
    private let indexCount: Int

    var timeline: LotsaGlassTimeline
    /// Per-run random speeds of the Pottery (v1, v2) and Sin5 (vx, vy, vz)
    /// ripples, each 0.75…1.75 like the original's.
    var potterySpeeds = SIMD2<Double>(Double.random(in: 0.75..<1.75), Double.random(in: 0.75..<1.75))
    var sin5Speeds = SIMD3<Double>(Double.random(in: 0.75..<1.75), Double.random(in: 0.75..<1.75),
                                   Double.random(in: 0.75..<1.75))

    private var lastFrameTime: CFTimeInterval?

    init?(device: MTLDevice, colorPixelFormat: MTLPixelFormat, depthPixelFormat: MTLPixelFormat,
          quality: Int, rate: Double) {
        self.device = device
        timeline = LotsaGlassTimeline(rate: rate)
        guard let queue = device.makeCommandQueue(), let library = device.makeDefaultLibrary() else { return nil }
        commandQueue = queue

        let vertexDescriptor = MTLVertexDescriptor()
        vertexDescriptor.attributes[0].format = .float3
        vertexDescriptor.attributes[0].offset = 0
        vertexDescriptor.attributes[0].bufferIndex = 0
        vertexDescriptor.layouts[0].stride = MemoryLayout<SIMD3<Float>>.stride

        let pipelineDescriptor = MTLRenderPipelineDescriptor()
        pipelineDescriptor.vertexFunction = library.makeFunction(name: "lotsaGlassVertex")
        pipelineDescriptor.fragmentFunction = library.makeFunction(name: "lotsaGlassFragment")
        pipelineDescriptor.vertexDescriptor = vertexDescriptor
        pipelineDescriptor.colorAttachments[0].pixelFormat = colorPixelFormat
        pipelineDescriptor.depthAttachmentPixelFormat = depthPixelFormat
        do {
            pipeline = try device.makeRenderPipelineState(descriptor: pipelineDescriptor)
        } catch {
            NSLog("Lotsa Glass: pipeline creation failed: \(error)")
            return nil
        }

        let depthDescriptor = MTLDepthStencilDescriptor()
        depthDescriptor.depthCompareFunction = .less
        depthDescriptor.isDepthWriteEnabled = true
        guard let depthState = device.makeDepthStencilState(descriptor: depthDescriptor) else { return nil }
        self.depthState = depthState

        // GL_LINEAR_MIPMAP_NEAREST / GL_LINEAR, GL_CLAMP_TO_EDGE.
        let samplerDescriptor = MTLSamplerDescriptor()
        samplerDescriptor.minFilter = .linear
        samplerDescriptor.magFilter = .linear
        samplerDescriptor.mipFilter = .nearest
        samplerDescriptor.sAddressMode = .clampToEdge
        samplerDescriptor.tAddressMode = .clampToEdge
        samplerDescriptor.rAddressMode = .clampToEdge
        guard let sampler = device.makeSamplerState(descriptor: samplerDescriptor) else { return nil }
        self.sampler = sampler

        // The original's cube faces: front +Z, back −Z, left −X, right +X, top +Y, bottom −Y.
        guard let environment = Self.loadCubeMap(faces: ["right", "left", "top", "bottom", "front", "back"],
                                                 device: device, queue: queue),
              let highlights = Self.loadTexture(named: "lotsaglass_spheremap", extension: "png",
                                                device: device, queue: queue) else {
            return nil
        }
        self.environment = environment
        self.highlights = highlights

        let (vertices, indices) = Self.buildSphere(segments: 32 * quality + 64)
        guard let vertexBuffer = device.makeBuffer(bytes: vertices, length: vertices.count * MemoryLayout<SIMD3<Float>>.stride),
              let indexBuffer = device.makeBuffer(bytes: indices, length: indices.count * MemoryLayout<UInt32>.stride) else {
            return nil
        }
        self.vertexBuffer = vertexBuffer
        self.indexBuffer = indexBuffer
        indexCount = indices.count

        super.init()
    }

    // MARK: MTKViewDelegate

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) { }

    func draw(in view: MTKView) {
        let now = CACurrentMediaTime()
        let dt = lastFrameTime.map { min(now - $0, 0.1) } ?? 0
        lastFrameTime = now

        guard let drawable = view.currentDrawable,
              let renderPassDescriptor = view.currentRenderPassDescriptor,
              let commandBuffer = commandQueue.makeCommandBuffer() else {
            return
        }
        timeline.advance(by: dt)
        let aspect = Float(view.drawableSize.width / max(view.drawableSize.height, 1))
        encodeFrame(aspect: aspect, renderPass: renderPassDescriptor, commandBuffer: commandBuffer)
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }

    /// Encodes the glass as it is at `timeline`'s current time into
    /// `renderPass` (which needs a color and a depth attachment, cleared
    /// to black). Separate from `draw(in:)` so frames can be rendered offscreen.
    func encodeFrame(aspect: Float, renderPass renderPassDescriptor: MTLRenderPassDescriptor,
                     commandBuffer: MTLCommandBuffer) {
        var uniforms = makeUniforms(aspect: aspect)
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: renderPassDescriptor) else { return }
        encoder.setRenderPipelineState(pipeline)
        encoder.setDepthStencilState(depthState)
        encoder.setFrontFacing(.counterClockwise)
        encoder.setCullMode(.back)
        encoder.setVertexBuffer(vertexBuffer, offset: 0, index: 0)
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<LotsaGlassUniforms>.stride, index: 1)
        encoder.setFragmentTexture(environment, index: 0)
        encoder.setFragmentTexture(highlights, index: 1)
        encoder.setFragmentSamplerState(sampler, index: 0)
        encoder.drawIndexedPrimitives(type: .triangle, indexCount: indexCount, indexType: .uint32,
                                      indexBuffer: indexBuffer, indexBufferOffset: 0)
        encoder.endEncoding()
    }

    private func makeUniforms(aspect: Float) -> LotsaGlassUniforms {
        let t = timeline.time
        func phase(_ speed: Double) -> Float { Float(fmod(speed * t, 2 * .pi)) }

        // translate(0, 0, −5) · rotateX(0.12915437·t) · rotateY(0.22689281·t)
        let modelView = Self.translation(SIMD3(0, 0, -5))
            * Self.rotationX(phase(0.12915436990610374))
            * Self.rotationY(phase(0.2268928090731303))
        let camera = modelView.inverse * SIMD4<Float>(0, 0, 0, 1)

        return LotsaGlassUniforms(
            modelView: modelView,
            projection: Self.perspective(fovYDegrees: 45, aspect: aspect, near: 1, far: 100),
            camera: camera,
            phases0: SIMD4(phase(4), Self.psin(Float(0.3 * t)), phase(16), phase(1)),
            phases1: SIMD4(phase(potterySpeeds.x), phase(potterySpeeds.y), phase(sin5Speeds.x), phase(sin5Speeds.y)),
            phases2: SIMD4(phase(sin5Speeds.z), 0, 0, 0),
            firstMode: Int32(timeline.currentMode),
            secondMode: Int32(timeline.nextMode),
            fade: timeline.fade)
    }

    /// Same as `psin` in the shader: the original's polynomial sine.
    private static func psin(_ x: Float) -> Float {
        let u = x * 0.15915494
        let f = (u - u.rounded(.down) - 0.5) * 4
        let f2 = f * f
        return f * (((abs(f) - 6) * f2 + 40) * f2 - 96) / 61
    }

    // MARK: Mesh (LGSlicedObject)

    /// A UV sphere of `segments` rings × `segments` slices: one vertex per
    /// grid point (polar angle a, azimuth b) plus the two poles, where the
    /// original pinned the normal to ±z. Positions are computed in the shader.
    private static func buildSphere(segments n: Int) -> ([SIMD3<Float>], [UInt32]) {
        var vertices: [SIMD3<Float>] = []
        vertices.reserveCapacity(n * (n - 1) + 2)
        let da = Float.pi / Float(n)
        let db = 2 * Float.pi / Float(n)
        for i in 1..<n {
            for j in 0..<n {
                vertices.append(SIMD3(Float(i) * da, Float(j) * db, 0))
            }
        }
        let north = UInt32(vertices.count)
        vertices.append(SIMD3(0, 0, 1))
        let south = UInt32(vertices.count)
        vertices.append(SIMD3(.pi, 0, -1))

        func index(_ ring: Int, _ slice: Int) -> UInt32 { UInt32((ring - 1) * n + slice % n) }

        var indices: [UInt32] = []
        indices.reserveCapacity(6 * n * n)
        for j in 0..<n {
            indices += [north, index(1, j), index(1, j + 1)]
            indices += [south, index(n - 1, j + 1), index(n - 1, j)]
        }
        for i in 1..<(n - 1) {
            for j in 0..<n {
                let a = index(i, j), b = index(i, j + 1), c = index(i + 1, j), d = index(i + 1, j + 1)
                indices += [a, c, b, b, c, d]
            }
        }
        return (vertices, indices)
    }

    // MARK: Textures

    private static func loadCubeMap(faces: [String], device: MTLDevice, queue: MTLCommandQueue) -> MTLTexture? {
        var images: [(pixels: [UInt8], size: Int)] = []
        for face in faces {
            guard let image = decode(named: "lotsaglass_\(face)", extension: "jpg"), image.size == images.first?.size ?? image.size else {
                NSLog("Lotsa Glass: missing or malformed texture lotsaglass_\(face).jpg")
                return nil
            }
            images.append(image)
        }
        let size = images[0].size
        let descriptor = MTLTextureDescriptor.textureCubeDescriptor(pixelFormat: .rgba8Unorm, size: size, mipmapped: true)
        descriptor.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        for (slice, image) in images.enumerated() {
            image.pixels.withUnsafeBytes { buffer in
                texture.replace(region: MTLRegionMake2D(0, 0, size, size), mipmapLevel: 0, slice: slice,
                                withBytes: buffer.baseAddress!, bytesPerRow: size * 4, bytesPerImage: size * size * 4)
            }
        }
        generateMipmaps(texture, queue: queue)
        return texture
    }

    private static func loadTexture(named name: String, extension ext: String,
                                    device: MTLDevice, queue: MTLCommandQueue) -> MTLTexture? {
        guard let image = decode(named: name, extension: ext) else {
            NSLog("Lotsa Glass: missing or malformed texture \(name).\(ext)")
            return nil
        }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: image.size,
                                                                  height: image.size, mipmapped: true)
        descriptor.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        image.pixels.withUnsafeBytes { buffer in
            texture.replace(region: MTLRegionMake2D(0, 0, image.size, image.size), mipmapLevel: 0,
                            withBytes: buffer.baseAddress!, bytesPerRow: image.size * 4)
        }
        generateMipmaps(texture, queue: queue)
        return texture
    }

    /// Decodes a square bundled image to RGBA bytes, top row first (which
    /// is also the original GL upload's t = 0). Drawn in the image's own
    /// colour space, so the bytes are the file's, unconverted — the
    /// original uploaded them to GL as-is.
    private static func decode(named name: String, extension ext: String) -> (pixels: [UInt8], size: Int)? {
        guard let url = Bundle.main.url(forResource: name, withExtension: ext),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              image.width == image.height else {
            return nil
        }
        let size = image.width
        let space = image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpaceCreateDeviceRGB()
        var pixels = [UInt8](repeating: 255, count: size * size * 4)
        let drew = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: size, height: size, bitsPerComponent: 8,
                                          bytesPerRow: size * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
            return true
        }
        return drew ? (pixels, size) : nil
    }

    private static func generateMipmaps(_ texture: MTLTexture, queue: MTLCommandQueue) {
        guard let commandBuffer = queue.makeCommandBuffer(), let blit = commandBuffer.makeBlitCommandEncoder() else { return }
        blit.generateMipmaps(for: texture)
        blit.endEncoding()
        commandBuffer.commit()
    }

    // MARK: Matrix helpers (GL conventions, Metal's 0...1 clip depth)

    /// gluPerspective, remapped to Metal's 0…1 depth range.
    private static func perspective(fovYDegrees: Float, aspect: Float, near: Float, far: Float) -> simd_float4x4 {
        let yScale = 1 / tan(fovYDegrees * .pi / 360)
        let xScale = yScale / aspect
        let zScale = far / (near - far)
        return simd_float4x4(columns: (
            SIMD4(xScale, 0, 0, 0),
            SIMD4(0, yScale, 0, 0),
            SIMD4(0, 0, zScale, -1),
            SIMD4(0, 0, zScale * near, 0)
        ))
    }

    private static func translation(_ t: SIMD3<Float>) -> simd_float4x4 {
        var m = matrix_identity_float4x4
        m.columns.3 = SIMD4(t, 1)
        return m
    }

    private static func rotationX(_ angle: Float) -> simd_float4x4 {
        let c = cos(angle), s = sin(angle)
        return simd_float4x4(columns: (SIMD4(1, 0, 0, 0), SIMD4(0, c, s, 0), SIMD4(0, -s, c, 0), SIMD4(0, 0, 0, 1)))
    }

    private static func rotationY(_ angle: Float) -> simd_float4x4 {
        let c = cos(angle), s = sin(angle)
        return simd_float4x4(columns: (SIMD4(c, 0, -s, 0), SIMD4(0, 1, 0, 0), SIMD4(s, 0, c, 0), SIMD4(0, 0, 0, 1)))
    }
}
