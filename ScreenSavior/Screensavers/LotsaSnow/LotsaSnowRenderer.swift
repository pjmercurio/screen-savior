import Cocoa
import MetalKit
import simd

private struct LotsaSnowFlakeUniforms {
    var center: SIMD2<Float>
    var scale: SIMD2<Float>
    var rotation: SIMD2<Float>
    var aspect: Float
    var brightness: Float
}

private struct LotsaSnowColorVertex {
    var position: SIMD2<Float>
    var color: SIMD4<Float>
}

/// Renders Lotsa Snow with Metal, reproducing the original's OpenGL frame:
///
/// - Sky mode: the flakes over black, then a top-to-bottom colour gradient
///   and a glow from the top-right corner, both "screen"-blended on top
///   (`GL_ONE, GL_ONE_MINUS_SRC_COLOR`), which tints the flakes and sky alike.
/// - Desktop mode: a screenshot of the desktop, faded down over the first
///   second, with the flakes drawn over it never darker than the desktop.
final class LotsaSnowRenderer: NSObject, MTKViewDelegate {

    private let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private let flakePipeline: MTLRenderPipelineState
    private let screenPipeline: MTLRenderPipelineState
    private let desktopPipeline: MTLRenderPipelineState
    private let flakeSampler: MTLSamplerState
    private let desktopSampler: MTLSamplerState

    private(set) var scene: LotsaSnowScene
    private let desktop: MTLTexture?
    private let desktopFade: Float
    private let topColor: SIMD3<Float>
    private let bottomColor: SIMD3<Float>
    private let glareColor: SIMD3<Float>

    /// Each falling flake's texture, keyed by its image.
    private var flakeTextures: [ObjectIdentifier: MTLTexture] = [:]
    private var lastFrameTime: CFTimeInterval?

    /// `seed` fixes the random sequence (for reproducible renders); by
    /// default it comes from the clock, as the original's did.
    init?(device: MTLDevice, colorPixelFormat: MTLPixelFormat, aspect: Float, settings: LotsaSnowSettings,
          desktop desktopImage: CGImage?, seed: UInt32? = nil) {
        self.device = device
        guard let queue = device.makeCommandQueue(), let library = device.makeDefaultLibrary() else { return nil }
        commandQueue = queue

        func pipeline(_ vertex: String, _ fragment: String,
                      source: MTLBlendFactor, destination: MTLBlendFactor) -> MTLRenderPipelineState? {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: vertex)
            descriptor.fragmentFunction = library.makeFunction(name: fragment)
            let attachment = descriptor.colorAttachments[0]!
            attachment.pixelFormat = colorPixelFormat
            attachment.isBlendingEnabled = true
            attachment.sourceRGBBlendFactor = source
            attachment.destinationRGBBlendFactor = destination
            // Keep the drawable opaque whatever is blended into it.
            attachment.sourceAlphaBlendFactor = .zero
            attachment.destinationAlphaBlendFactor = .one
            do {
                return try device.makeRenderPipelineState(descriptor: descriptor)
            } catch {
                NSLog("Lotsa Snow: pipeline creation failed: \(error)")
                return nil
            }
        }
        guard let flakePipeline = pipeline("lotsaSnowFlakeVertex", "lotsaSnowFlakeFragment",
                                           source: .sourceAlpha, destination: .oneMinusSourceAlpha),
              let screenPipeline = pipeline("lotsaSnowColorVertex", "lotsaSnowColorFragment",
                                            source: .one, destination: .oneMinusSourceColor),
              let desktopPipeline = pipeline("lotsaSnowDesktopVertex", "lotsaSnowDesktopFragment",
                                             source: .sourceAlpha, destination: .oneMinusSourceAlpha) else {
            return nil
        }
        self.flakePipeline = flakePipeline
        self.screenPipeline = screenPipeline
        self.desktopPipeline = desktopPipeline

        // The flakes: GL_LINEAR_MIPMAP_NEAREST / GL_LINEAR.
        let flakeSamplerDescriptor = MTLSamplerDescriptor()
        flakeSamplerDescriptor.minFilter = .linear
        flakeSamplerDescriptor.magFilter = .linear
        flakeSamplerDescriptor.mipFilter = .nearest
        flakeSamplerDescriptor.sAddressMode = .clampToEdge
        flakeSamplerDescriptor.tAddressMode = .clampToEdge
        let desktopSamplerDescriptor = MTLSamplerDescriptor()
        desktopSamplerDescriptor.minFilter = .linear
        desktopSamplerDescriptor.magFilter = .linear
        desktopSamplerDescriptor.sAddressMode = .clampToEdge
        desktopSamplerDescriptor.tAddressMode = .clampToEdge
        guard let flakeSampler = device.makeSamplerState(descriptor: flakeSamplerDescriptor),
              let desktopSampler = device.makeSamplerState(descriptor: desktopSamplerDescriptor) else { return nil }
        self.flakeSampler = flakeSampler
        self.desktopSampler = desktopSampler

        if let desktopImage {
            desktop = try? MTKTextureLoader(device: device).newTexture(cgImage: desktopImage, options: [
                .SRGB: false,
                .origin: MTKTextureLoader.Origin.topLeft
            ])
        } else {
            desktop = nil
        }
        desktopFade = Float(settings.desktopFade)
        topColor = settings.topColor.simd
        bottomColor = settings.bottomColor.simd
        glareColor = settings.glareColor.simd
        if let seed {
            scene = LotsaSnowScene(growthRate: Float(settings.growthRate), aspect: aspect, seed: seed)
        } else {
            scene = LotsaSnowScene(growthRate: Float(settings.growthRate), aspect: aspect)
        }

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
        advance(by: dt)
        encodeFrame(renderPass: renderPassDescriptor, commandBuffer: commandBuffer)
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }

    /// Advances the simulation by `dt` seconds.
    func advance(by dt: Double) {
        scene.advance(by: dt)
    }

    /// Encodes the current frame into `renderPass` (whose colour
    /// attachment is cleared to black). Separate from `draw(in:)` so frames
    /// can be rendered offscreen.
    func encodeFrame(renderPass renderPassDescriptor: MTLRenderPassDescriptor, commandBuffer: MTLCommandBuffer) {
        syncFlakeTextures(commandBuffer: commandBuffer)
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: renderPassDescriptor) else { return }

        var minimumBrightness: Float = 0
        if let desktop {
            // Fade the desktop down to the chosen level over the first second.
            var brightness = desktopFade
            if scene.time < 1 {
                let t: Double = scene.time
                let smooth: Double = (t * -2 + 3) * (t * t)
                let drop = Double(desktopFade - 1)
                brightness = Float(drop * smooth + 1)
            }
            encoder.setRenderPipelineState(desktopPipeline)
            encoder.setVertexBytes(&brightness, length: MemoryLayout<Float>.stride, index: 0)
            encoder.setFragmentTexture(desktop, index: 0)
            encoder.setFragmentSamplerState(desktopSampler, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            minimumBrightness = brightness
        }

        encoder.setRenderPipelineState(flakePipeline)
        encoder.setFragmentSamplerState(flakeSampler, index: 0)
        for flake in scene.flakes {
            guard let texture = flakeTextures[ObjectIdentifier(flake.image)] else { continue }
            var uniforms = LotsaSnowFlakeUniforms(
                center: SIMD2(flake.x, flake.y),
                scale: SIMD2(flake.size, Float(Double(flake.size) * 0.8660254025688772)),
                rotation: SIMD2(cos(flake.angle), sin(flake.angle)),
                aspect: scene.aspect,
                brightness: flake.brightness(minimum: minimumBrightness))
            encoder.setVertexBytes(&uniforms, length: MemoryLayout<LotsaSnowFlakeUniforms>.stride, index: 0)
            encoder.setFragmentTexture(texture, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }

        if desktop == nil {
            var sky = skyVertices()
            encoder.setRenderPipelineState(screenPipeline)
            encoder.setVertexBytes(&sky, length: sky.count * MemoryLayout<LotsaSnowColorVertex>.stride, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: sky.count)
        }
        encoder.endEncoding()
    }

    // MARK: Geometry

    /// The gradient quad, then the glare: a 16-segment quarter-circle fan
    /// centred on the top-right corner, reaching two half-screens (the
    /// full width and height) out, glare colour fading to black at the rim.
    private func skyVertices() -> [LotsaSnowColorVertex] {
        func vertex(_ x: Float, _ y: Float, _ c: SIMD3<Float>) -> LotsaSnowColorVertex {
            LotsaSnowColorVertex(position: SIMD2(x, y), color: SIMD4(c, 1))
        }
        let topLeft = vertex(-1, 1, topColor), topRight = vertex(1, 1, topColor)
        let bottomRight = vertex(1, -1, bottomColor), bottomLeft = vertex(-1, -1, bottomColor)
        var vertices = [topLeft, topRight, bottomRight, topLeft, bottomRight, bottomLeft]

        let center = vertex(1, 1, glareColor)
        var rim: [LotsaSnowColorVertex] = []
        for i in 0...16 {
            let angle = Double(Float(Double(Float(i) * 0.0625) * (Double.pi / 2)))
            rim.append(vertex(1 - 2 * Float(cos(angle)), 1 - 2 * Float(sin(angle)), .zero))
        }
        for i in 0..<16 {
            vertices += [center, rim[i], rim[i + 1]]
        }
        return vertices
    }

    // MARK: Flake textures

    /// Creates textures for newly released flakes and drops those of
    /// melted ones.
    private func syncFlakeTextures(commandBuffer: MTLCommandBuffer) {
        var live = Set<ObjectIdentifier>()
        var created: [MTLTexture] = []
        let grower = scene.grower
        for flake in scene.flakes {
            let key = ObjectIdentifier(flake.image)
            live.insert(key)
            guard flakeTextures[key] == nil else { continue }
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .r8Unorm, width: grower.imageWidth, height: grower.imageHeight, mipmapped: true)
            descriptor.usage = .shaderRead
            guard let texture = device.makeTexture(descriptor: descriptor) else { continue }
            flake.image.pixels.withUnsafeBytes { bytes in
                texture.replace(region: MTLRegionMake2D(0, 0, grower.imageWidth, grower.imageHeight),
                                mipmapLevel: 0, withBytes: bytes.baseAddress!, bytesPerRow: grower.imageWidth)
            }
            flakeTextures[key] = texture
            created.append(texture)
        }
        if !created.isEmpty, let blit = commandBuffer.makeBlitCommandEncoder() {
            created.forEach { blit.generateMipmaps(for: $0) }
            blit.endEncoding()
        }
        if flakeTextures.count != live.count {
            flakeTextures = flakeTextures.filter { live.contains($0.key) }
        }
    }
}
