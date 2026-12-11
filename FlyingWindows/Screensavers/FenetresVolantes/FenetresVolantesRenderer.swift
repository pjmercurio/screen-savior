import Cocoa
import Metal
import MetalKit
import simd

/// Must match `FVSpriteUniforms` in FenetresVolantesShaders.metal.
private struct FenetresVolantesSpriteUniforms {
    var model: simd_float4x4
    var viewProjection: simd_float4x4
    var color: SIMD4<Float>
    var lights: SIMD4<Float>
}

private struct SpriteVertex {
    var x: Float, y: Float, z: Float
    var u: Float, v: Float
}

private struct GradientVertex {
    var x: Float, y: Float
    var r: Float, g: Float, b: Float, a: Float
}

/// Draws one `FenetresVolantesScene` frame with Metal, reproducing the
/// original composition's Quartz Composer rendering: its camera, sprite
/// transforms, Lighting patch, blend modes and painter's-order layering.
final class FenetresVolantesRenderer: NSObject, MTKViewDelegate {

    /// Supplies, each frame, what to draw: the scene input plus the
    /// current LFO time and pull-back amount.
    var frameState: (() -> (input: FenetresVolantesScene.Input, time: Float, recul: Float))?

    private let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private var spritePipelines: [FenetresVolantesScene.Blend: MTLRenderPipelineState] = [:]
    private var gradientPipelines: [FenetresVolantesScene.Blend: MTLRenderPipelineState] = [:]
    private let sampler: MTLSamplerState

    private var desktopTexture: MTLTexture?
    private var windowTextures: [MTLTexture?] = []
    private var sheenTexture: MTLTexture?

    init?(device: MTLDevice, colorPixelFormat: MTLPixelFormat) {
        self.device = device
        guard let queue = device.makeCommandQueue(),
              let library = device.makeDefaultLibrary(),
              let spriteVertex = library.makeFunction(name: "fvSpriteVertex"),
              let spriteFragment = library.makeFunction(name: "fvSpriteFragment"),
              let gradientVertex = library.makeFunction(name: "fvGradientVertex"),
              let gradientFragment = library.makeFunction(name: "fvGradientFragment") else {
            NSLog("Fenêtres Volantes: could not load Metal shaders")
            return nil
        }
        commandQueue = queue

        let float = MemoryLayout<Float>.stride
        let spriteLayout = MTLVertexDescriptor()
        spriteLayout.attributes[0].format = .float3
        spriteLayout.attributes[0].offset = 0
        spriteLayout.attributes[1].format = .float2
        spriteLayout.attributes[1].offset = 3 * float
        spriteLayout.layouts[0].stride = MemoryLayout<SpriteVertex>.stride

        let gradientLayout = MTLVertexDescriptor()
        gradientLayout.attributes[0].format = .float2
        gradientLayout.attributes[0].offset = 0
        gradientLayout.attributes[1].format = .float4
        gradientLayout.attributes[1].offset = 2 * float
        gradientLayout.layouts[0].stride = MemoryLayout<GradientVertex>.stride

        for blend in [FenetresVolantesScene.Blend.replace, .over, .add] {
            for (isSprite, vertexFn, fragmentFn, layout) in [(true, spriteVertex, spriteFragment, spriteLayout),
                                                              (false, gradientVertex, gradientFragment, gradientLayout)] {
                let descriptor = MTLRenderPipelineDescriptor()
                descriptor.vertexFunction = vertexFn
                descriptor.fragmentFunction = fragmentFn
                descriptor.vertexDescriptor = layout
                let attachment = descriptor.colorAttachments[0]!
                attachment.pixelFormat = colorPixelFormat
                if blend != .replace {
                    attachment.isBlendingEnabled = true
                    attachment.sourceRGBBlendFactor = .one
                    attachment.sourceAlphaBlendFactor = .one
                    attachment.destinationRGBBlendFactor = blend == .add ? .one : .oneMinusSourceAlpha
                    attachment.destinationAlphaBlendFactor = blend == .add ? .one : .oneMinusSourceAlpha
                }
                do {
                    let state = try device.makeRenderPipelineState(descriptor: descriptor)
                    if isSprite { spritePipelines[blend] = state } else { gradientPipelines[blend] = state }
                } catch {
                    NSLog("Fenêtres Volantes: failed to build pipeline: \(error)")
                    return nil
                }
            }
        }

        let samplerDescriptor = MTLSamplerDescriptor()
        samplerDescriptor.minFilter = .linear
        samplerDescriptor.magFilter = .linear
        samplerDescriptor.mipFilter = .linear
        samplerDescriptor.sAddressMode = .clampToEdge
        samplerDescriptor.tAddressMode = .clampToEdge
        guard let sampler = device.makeSamplerState(descriptor: samplerDescriptor) else { return nil }
        self.sampler = sampler

        super.init()

        if let url = Bundle.main.url(forResource: "fenetresvolantes_sheen", withExtension: "png"),
           let source = CGImageSourceCreateWithURL(url as CFURL, nil),
           let image = CGImageSourceCreateImageAtIndex(source, 0, nil) {
            sheenTexture = makeTexture(from: image)
        }
    }

    /// Uploads the desktop and window screenshots (windows back-to-front,
    /// matching `FenetresVolantesScene.Input.windows`).
    func setImages(desktop: CGImage?, windows: [CGImage]) {
        desktopTexture = desktop.flatMap(makeTexture(from:))
        windowTextures = windows.map(makeTexture(from:))
    }

    // MARK: MTKViewDelegate

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) { }

    func draw(in view: MTKView) {
        guard let drawable = view.currentDrawable,
              let pass = view.currentRenderPassDescriptor,
              let commandBuffer = commandQueue.makeCommandBuffer() else { return }
        let aspect = Float(view.drawableSize.width / max(view.drawableSize.height, 1))
        encode(renderPass: pass, aspect: aspect, commandBuffer: commandBuffer)
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }

    /// Encodes one frame into `renderPass` (which should clear to opaque
    /// black). Separate from `draw(in:)` so it can render offscreen too.
    func encode(renderPass: MTLRenderPassDescriptor, aspect: Float, commandBuffer: MTLCommandBuffer) {
        guard let state = frameState?(),
              let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: renderPass) else { return }
        let (items, lighting) = FenetresVolantesScene.frame(input: state.input, time: state.time, recul: state.recul)
        let viewProjection = Self.viewProjection(aspect: aspect)

        encoder.setFrontFacing(.counterClockwise)
        encoder.setCullMode(.none)
        encoder.setFragmentSamplerState(sampler, index: 0)

        for item in items {
            switch item {
            case .sprite(let sprite):
                guard let texture = texture(for: sprite.source), let pipeline = spritePipelines[sprite.blend] else { continue }
                let w = sprite.size.x / 2, h = sprite.size.y / 2
                guard w > 0, h > 0 else { continue }
                // CCW seen from +z; image top (v = 0) at +y.
                var vertices = [SpriteVertex(x: -w, y: -h, z: 0, u: 0, v: 1),
                                SpriteVertex(x: w, y: -h, z: 0, u: 1, v: 1),
                                SpriteVertex(x: -w, y: h, z: 0, u: 0, v: 0),
                                SpriteVertex(x: w, y: h, z: 0, u: 1, v: 0)]
                let model = Self.translation(sprite.center)
                    * Self.rotation(degrees: sprite.rotationX, axis: [1, 0, 0])
                    * Self.rotation(degrees: sprite.rotationY, axis: [0, 1, 0])
                var uniforms = FenetresVolantesSpriteUniforms(
                    model: model, viewProjection: viewProjection, color: sprite.color,
                    lights: [lighting.ambient, lighting.light1Color, lighting.light2Color, sprite.lit ? 1 : 0])
                encoder.setRenderPipelineState(pipeline)
                encoder.setVertexBytes(&vertices, length: MemoryLayout<SpriteVertex>.stride * 4, index: 0)
                encoder.setVertexBytes(&uniforms, length: MemoryLayout<FenetresVolantesSpriteUniforms>.stride, index: 1)
                encoder.setFragmentBytes(&uniforms, length: MemoryLayout<FenetresVolantesSpriteUniforms>.stride, index: 1)
                encoder.setFragmentTexture(texture, index: 0)
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)

            case .gradient(let gradient):
                guard let pipeline = gradientPipelines[gradient.blend] else { continue }
                let midY = (gradient.topY + gradient.bottomY) / 2
                func row(_ y: Float, _ c: SIMD4<Float>) -> [GradientVertex] {
                    [GradientVertex(x: -1, y: y, r: c.x, g: c.y, b: c.z, a: c.w),
                     GradientVertex(x: 1, y: y, r: c.x, g: c.y, b: c.z, a: c.w)]
                }
                var vertices = row(gradient.topY, gradient.top) + row(midY, gradient.middle) + row(gradient.bottomY, gradient.bottom)
                encoder.setRenderPipelineState(pipeline)
                encoder.setVertexBytes(&vertices, length: MemoryLayout<GradientVertex>.stride * vertices.count, index: 0)
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: vertices.count)
            }
        }
        encoder.endEncoding()
    }

    private func texture(for source: FenetresVolantesScene.Source) -> MTLTexture? {
        switch source {
        case .desktop: return desktopTexture
        case .sheen: return sheenTexture
        case .window(let index): return index < windowTextures.count ? windowTextures[index] : nil
        }
    }

    // MARK: Textures

    /// Premultiplied RGBA8 with mipmaps — windows end up drawn far smaller
    /// than captured, so mipmapping keeps them from shimmering.
    private func makeTexture(from image: CGImage) -> MTLTexture? {
        let width = image.width, height = image.height
        guard width > 0, height > 0 else { return nil }
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drew = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drew else { return nil }

        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: true)
        descriptor.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        // CGContext memory is top row first, which is texture v = 0.
        texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: pixels, bytesPerRow: width * 4)
        if let commandBuffer = commandQueue.makeCommandBuffer(), let blit = commandBuffer.makeBlitCommandEncoder() {
            blit.generateMipmaps(for: texture)
            blit.endEncoding()
            commandBuffer.commit()
        }
        return texture
    }

    // MARK: Quartz Composer camera

    /// QC's projection: the camera at z = √3 looking down −z, so the z = 0
    /// plane spans exactly x −1…1 across the width (60° horizontal FOV).
    private static func viewProjection(aspect: Float) -> simd_float4x4 {
        let focal: Float = sqrt(3)
        let near: Float = 0.01, far: Float = 100
        let projection = simd_float4x4(columns: (
            SIMD4(focal, 0, 0, 0),
            SIMD4(0, focal * aspect, 0, 0),
            SIMD4(0, 0, far / (near - far), -1),
            SIMD4(0, 0, far * near / (near - far), 0)
        ))
        return projection * translation([0, 0, -focal])
    }

    private static func translation(_ t: SIMD3<Float>) -> simd_float4x4 {
        var m = matrix_identity_float4x4
        m.columns.3 = SIMD4(t, 1)
        return m
    }

    private static func rotation(degrees: Float, axis: SIMD3<Float>) -> simd_float4x4 {
        simd_float4x4(simd_quatf(angle: degrees * .pi / 180, axis: axis))
    }
}
