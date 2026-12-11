import Cocoa
import MetalKit
import simd

private struct PhotoMosaicTileUniforms {
    var center: SIMD2<Float>
    var halfWidth: Float
    var columns: UInt32
    var uvMin: SIMD2<Float>
    var uvMax: SIMD2<Float>
    var tint: Float
    var dissolve: Float
}

private struct PhotoMosaicQuadUniforms {
    var rect: SIMD4<Float>
    var uvRect: SIMD4<Float>
    var tintOffset: SIMD4<Float>
    var alpha: Float
    var padding0: Float = 0
    var padding1: SIMD2<Float> = .zero
}

/// Draws a `PhotoMosaicShow`: the current photo full screen while it
/// holds; then the mosaic of the next photo (all its cells in one
/// instanced draw from the thumbnail atlas, plus the sharper copies around
/// the zoom point, and the previous photo itself in its cell); then the
/// next photo showing through as the cells dissolve.
final class PhotoMosaicRenderer: NSObject, MTKViewDelegate {

    let show: PhotoMosaicShow
    private let commandQueue: MTLCommandQueue
    private let tilePipeline: MTLRenderPipelineState
    private let quadPipeline: MTLRenderPipelineState
    private let sampler: MTLSamplerState
    private var lastFrameTime: CFTimeInterval?

    init?(device: MTLDevice, queue: MTLCommandQueue, colorPixelFormat: MTLPixelFormat, show: PhotoMosaicShow) {
        self.show = show
        commandQueue = queue
        guard let library = device.makeDefaultLibrary() else { return nil }

        func pipeline(_ vertex: String, _ fragment: String) -> MTLRenderPipelineState? {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: vertex)
            descriptor.fragmentFunction = library.makeFunction(name: fragment)
            let attachment = descriptor.colorAttachments[0]!
            attachment.pixelFormat = colorPixelFormat
            attachment.isBlendingEnabled = true
            attachment.sourceRGBBlendFactor = .sourceAlpha
            attachment.destinationRGBBlendFactor = .oneMinusSourceAlpha
            attachment.sourceAlphaBlendFactor = .zero
            attachment.destinationAlphaBlendFactor = .one
            do {
                return try device.makeRenderPipelineState(descriptor: descriptor)
            } catch {
                NSLog("Photo Mosaic: pipeline creation failed: \(error)")
                return nil
            }
        }
        guard let tilePipeline = pipeline("photoMosaicTileVertex", "photoMosaicTileFragment"),
              let quadPipeline = pipeline("photoMosaicQuadVertex", "photoMosaicQuadFragment") else { return nil }
        self.tilePipeline = tilePipeline
        self.quadPipeline = quadPipeline

        // Trilinear, so tiles stay smooth as they shrink during the zoom.
        let samplerDescriptor = MTLSamplerDescriptor()
        samplerDescriptor.minFilter = .linear
        samplerDescriptor.magFilter = .linear
        samplerDescriptor.mipFilter = .linear
        samplerDescriptor.sAddressMode = .clampToEdge
        samplerDescriptor.tAddressMode = .clampToEdge
        guard let sampler = device.makeSamplerState(descriptor: samplerDescriptor) else { return nil }
        self.sampler = sampler
        super.init()
    }

    // MARK: MTKViewDelegate

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) { }

    func draw(in view: MTKView) {
        let now = CACurrentMediaTime()
        let dt = lastFrameTime.map { min(now - $0, 0.1) } ?? 0
        lastFrameTime = now
        show.advance(by: dt)

        guard let drawable = view.currentDrawable,
              let renderPassDescriptor = view.currentRenderPassDescriptor,
              let commandBuffer = commandQueue.makeCommandBuffer() else {
            return
        }
        encodeFrame(renderPass: renderPassDescriptor, commandBuffer: commandBuffer)
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }

    /// Encodes the show's current frame into `renderPass` (cleared to black).
    func encodeFrame(renderPass: MTLRenderPassDescriptor, commandBuffer: MTLCommandBuffer) {
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: renderPass) else { return }
        encoder.setFragmentSamplerState(sampler, index: 0)

        switch show.phase {
        case .starting:
            break
        case .holding:
            if let current = show.current {
                drawFullScreen(current, alpha: show.firstFade, encoder: encoder)
            }
        case .zooming, .mosaic, .dissolving:
            if let next = show.next, let current = show.current {
                drawMosaic(next, previous: current, encoder: encoder)
            }
        }
        encoder.endEncoding()
    }

    // MARK: Drawing

    private func drawMosaic(_ next: PhotoMosaicShow.Prepared, previous: PhotoMosaicShow.Photo,
                            encoder: MTLRenderCommandEncoder) {
        let plan = next.plan
        let camera = show.camera
        let tint = show.currentTint
        let dissolve = show.dissolveProgress

        // Underneath it all, the photo the mosaic dissolves into.
        if dissolve != nil {
            drawFullScreen(next.photo, alpha: 1, encoder: encoder)
        }

        // Every cell from the thumbnails…
        // Thumbnails are already cropped to the screen's shape around each
        // photo's subject; on a differently shaped screen, crop their middle.
        let set = show.tileSet
        let crop = abs(set.aspect - show.screenAspect) < 0.01
            ? SIMD4<Float>(0, 0, 1, 1) : cropRect(imageAspect: set.aspect, focus: PhotoMosaicCrop.middle)
        var uniforms = PhotoMosaicTileUniforms(
            center: camera.center, halfWidth: camera.width / 2, columns: UInt32(plan.columns),
            uvMin: SIMD2(crop.x, crop.y), uvMax: SIMD2(crop.z, crop.w), tint: tint, dissolve: dissolve ?? -1)
        encoder.setRenderPipelineState(tilePipeline)
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<PhotoMosaicTileUniforms>.stride, index: 0)
        encoder.setVertexBuffer(next.instances, offset: 0, index: 1)
        // Unused slots get the first array again; they're never sampled.
        let atlases = (0..<PhotoMosaicTextures.maximumAtlases).map { show.atlases[min($0, show.atlases.count - 1)] }
        encoder.setFragmentTextures(atlases, range: 0..<atlases.count)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4,
                               instanceCount: plan.columns * plan.columns)

        // …then the sharper copies, and the previous photo in its own cell.
        encoder.setRenderPipelineState(quadPipeline)
        var cells = show.sharpTiles.map { ($0.key, $0.value.texture, $0.value.aspect, $0.value.focus) }
        cells.append((plan.anchorCell, previous.texture, previous.aspect, previous.focus))
        let half = camera.width / 2
        for (cell, texture, aspect, focus) in cells {
            let column = Float(cell % plan.columns), row = Float(cell / plan.columns)
            let left = (column - camera.center.x) / half, right = (column + 1 - camera.center.x) / half
            let top = -(row - camera.center.y) / half, bottom = -(row + 1 - camera.center.y) / half
            guard right > -1, left < 1, top > -1, bottom < 1 else { continue }
            let alpha = dissolve.map { PhotoMosaicShow.cellAlpha(delay: plan.delays[cell], progress: $0) } ?? 1
            guard alpha > 0 else { continue }
            var quad = PhotoMosaicQuadUniforms(rect: SIMD4(left, top, right, bottom),
                                               uvRect: cropRect(imageAspect: aspect, focus: focus),
                                               tintOffset: SIMD4(plan.tintOffsets[cell] * tint, 0), alpha: alpha)
            encoder.setVertexBytes(&quad, length: MemoryLayout<PhotoMosaicQuadUniforms>.stride, index: 0)
            encoder.setFragmentBytes(&quad, length: MemoryLayout<PhotoMosaicQuadUniforms>.stride, index: 0)
            encoder.setFragmentTexture(texture, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }
    }

    private func drawFullScreen(_ photo: PhotoMosaicShow.Photo, alpha: Float, encoder: MTLRenderCommandEncoder) {
        var quad = PhotoMosaicQuadUniforms(rect: SIMD4(-1, 1, 1, -1), uvRect: cropRect(imageAspect: photo.aspect, focus: photo.focus),
                                           tintOffset: .zero, alpha: alpha)
        encoder.setRenderPipelineState(quadPipeline)
        encoder.setVertexBytes(&quad, length: MemoryLayout<PhotoMosaicQuadUniforms>.stride, index: 0)
        encoder.setFragmentBytes(&quad, length: MemoryLayout<PhotoMosaicQuadUniforms>.stride, index: 0)
        encoder.setFragmentTexture(photo.texture, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
    }

    /// The texture coordinates of an image's crop to the screen's shape
    /// around its subject (u0, v0, u1, v1) — the same crop whether the photo
    /// fills the screen or a single cell, which is what makes the zoom seamless.
    private func cropRect(imageAspect: Float, focus: SIMD4<Float>) -> SIMD4<Float> {
        PhotoMosaicCrop.window(imageAspect: imageAspect, targetAspect: show.screenAspect, focus: focus)
    }
}
