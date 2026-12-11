import Cocoa
import Metal
import MetalKit
import simd

/// Vertex layout for the terrain mesh — matches the original's
/// `struct vertex { x,y,z,u0,v0,u1,v1; }` exactly (28 bytes, tightly
/// packed floats).
private struct TerrainVertex {
    var x: Float, y: Float, z: Float
    var u0: Float, v0: Float
    var u1: Float, v1: Float
}

/// Vertex layout for the sky dome — position plus a baked-in vertex color
/// (computed once at mesh-generation time from the vertex's local Z,
/// rather than recomputed every draw call like the original did inside
/// its display list).
private struct SkyVertex {
    var x: Float, y: Float, z: Float
    var r: Float, g: Float, b: Float
}

private struct HillsUniforms {
    var modelMatrix: simd_float4x4
    var viewMatrix: simd_float4x4
    var projectionMatrix: simd_float4x4
    var fogColor: SIMD4<Float>
    var fogDensity: Float
}

/// Renders the Hills scene: a heightmap-based terrain mesh flown over by
/// a camera on a Lissajous path, under a vertex-colored sky dome. Ported
/// from the original's fixed-function OpenGL pipeline to Metal.
final class HillsRenderer: NSObject, MTKViewDelegate {

    private let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private let terrainPipeline: MTLRenderPipelineState
    private let skyPipeline: MTLRenderPipelineState
    private let depthState: MTLDepthStencilState
    private let sampler: MTLSamplerState

    private var terrainVertexBuffer: MTLBuffer?
    private var terrainIndexBuffer: MTLBuffer?
    private var terrainIndexCount = 0
    private var detailTexture: MTLTexture?
    private var lightTexture: MTLTexture?

    private var skyVertexBuffer: MTLBuffer?
    private var skyVertexCount = 0

    private let settings = HillsSettings.shared

    // Camera animation state, persistent across frames — matches the
    // original's `static double eyeX/eyeZ` and `static double smTime` in
    // Scene.animate(), which used static storage specifically so the
    // preview and full-screen instances stayed in sync. We don't need
    // that cross-instance behavior, but the per-frame math is identical.
    private var smTime: Double = 0
    private var eyeX: Double = 0
    private var eyeZ: Double = 0
    private var lastFrameTime: CFTimeInterval?

    var wireframe: Bool { settings.wireframe }

    /// Where heightmap.png, grass.jpg and lightmap.png come from.
    private let resourceBundle: Bundle

    /// `library` and `resourceBundle` default to the app's own; an offscreen
    /// test harness passes its own compiled shaders and resources.
    init?(device: MTLDevice, library: MTLLibrary? = nil, resourceBundle: Bundle = .main) {
        self.device = device
        self.resourceBundle = resourceBundle
        guard let queue = device.makeCommandQueue() else { return nil }
        self.commandQueue = queue

        guard let library = library ?? device.makeDefaultLibrary() else {
            NSLog("Hills: could not load default Metal library")
            return nil
        }

        // MARK: Terrain pipeline

        let terrainVertexDescriptor = MTLVertexDescriptor()
        terrainVertexDescriptor.attributes[0].format = .float3
        terrainVertexDescriptor.attributes[0].offset = 0
        terrainVertexDescriptor.attributes[0].bufferIndex = 0
        terrainVertexDescriptor.attributes[1].format = .float2
        terrainVertexDescriptor.attributes[1].offset = MemoryLayout<Float>.stride * 3
        terrainVertexDescriptor.attributes[1].bufferIndex = 0
        terrainVertexDescriptor.attributes[2].format = .float2
        terrainVertexDescriptor.attributes[2].offset = MemoryLayout<Float>.stride * 5
        terrainVertexDescriptor.attributes[2].bufferIndex = 0
        terrainVertexDescriptor.layouts[0].stride = MemoryLayout<TerrainVertex>.stride

        guard let terrainVertexFn = library.makeFunction(name: "hillsTerrainVertex"),
              let terrainFragmentFn = library.makeFunction(name: "hillsTerrainFragment") else {
            NSLog("Hills: missing terrain shader functions")
            return nil
        }

        let terrainDescriptor = MTLRenderPipelineDescriptor()
        terrainDescriptor.vertexFunction = terrainVertexFn
        terrainDescriptor.fragmentFunction = terrainFragmentFn
        terrainDescriptor.vertexDescriptor = terrainVertexDescriptor
        terrainDescriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
        terrainDescriptor.depthAttachmentPixelFormat = .depth32Float

        // MARK: Sky pipeline

        let skyVertexDescriptor = MTLVertexDescriptor()
        skyVertexDescriptor.attributes[0].format = .float3
        skyVertexDescriptor.attributes[0].offset = 0
        skyVertexDescriptor.attributes[0].bufferIndex = 0
        skyVertexDescriptor.attributes[1].format = .float3
        skyVertexDescriptor.attributes[1].offset = MemoryLayout<Float>.stride * 3
        skyVertexDescriptor.attributes[1].bufferIndex = 0
        skyVertexDescriptor.layouts[0].stride = MemoryLayout<SkyVertex>.stride

        guard let skyVertexFn = library.makeFunction(name: "hillsSkyVertex"),
              let skyFragmentFn = library.makeFunction(name: "hillsSkyFragment") else {
            NSLog("Hills: missing sky dome shader functions")
            return nil
        }

        let skyDescriptor = MTLRenderPipelineDescriptor()
        skyDescriptor.vertexFunction = skyVertexFn
        skyDescriptor.fragmentFunction = skyFragmentFn
        skyDescriptor.vertexDescriptor = skyVertexDescriptor
        skyDescriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
        skyDescriptor.depthAttachmentPixelFormat = .depth32Float

        do {
            terrainPipeline = try device.makeRenderPipelineState(descriptor: terrainDescriptor)
            skyPipeline = try device.makeRenderPipelineState(descriptor: skyDescriptor)
        } catch {
            NSLog("Hills: failed to build pipeline state: \(error)")
            return nil
        }

        let depthDescriptor = MTLDepthStencilDescriptor()
        depthDescriptor.depthCompareFunction = .less
        depthDescriptor.isDepthWriteEnabled = true
        guard let depthState = device.makeDepthStencilState(descriptor: depthDescriptor) else { return nil }
        self.depthState = depthState

        let samplerDescriptor = MTLSamplerDescriptor()
        samplerDescriptor.minFilter = .linear
        samplerDescriptor.magFilter = .linear
        samplerDescriptor.mipFilter = .linear
        samplerDescriptor.sAddressMode = .repeat
        samplerDescriptor.tAddressMode = .repeat
        guard let sampler = device.makeSamplerState(descriptor: samplerDescriptor) else { return nil }
        self.sampler = sampler

        super.init()

        buildTerrain(gridSize: settings.gridSize)
        buildSkyDome()
        detailTexture = loadTexture(named: "grass", withExtension: "jpg")
        lightTexture = loadTexture(named: "lightmap", withExtension: "png")
    }

    // MARK: MTKViewDelegate

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) { }

    func draw(in view: MTKView) {
        guard let drawable = view.currentDrawable,
              let renderPassDescriptor = view.currentRenderPassDescriptor,
              let commandBuffer = commandQueue.makeCommandBuffer() else {
            return
        }
        let now = CACurrentMediaTime()
        let dt = lastFrameTime.map { min(now - $0, 0.1) } ?? (1.0 / 60.0)
        lastFrameTime = now

        encodeFrame(dt: dt, size: view.drawableSize, renderPass: renderPassDescriptor, commandBuffer: commandBuffer)
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }

    /// Advances the flight by `dt` seconds and encodes one frame of `size`
    /// pixels into `renderPass` (which needs a depth32Float attachment).
    func encodeFrame(dt: CFTimeInterval, size: CGSize, renderPass renderPassDescriptor: MTLRenderPassDescriptor,
                     commandBuffer: MTLCommandBuffer) {
        guard let terrainVertexBuffer, let terrainIndexBuffer,
              let skyVertexBuffer, let detailTexture, let lightTexture else {
            return
        }
        // Anything not covered by terrain or sky shows the hazy horizon
        // color rather than black.
        let horizon = horizonColor()
        renderPassDescriptor.colorAttachments[0].clearColor = MTLClearColor(
            red: Double(horizon.x), green: Double(horizon.y), blue: Double(horizon.z), alpha: 1)
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: renderPassDescriptor) else { return }

        let (eye, center) = stepCamera(dt: dt)

        let aspect = Float(size.width / max(size.height, 1))
        let projection = HillsMath.perspective(fovYDegrees: 30, aspect: aspect, near: 0.1, far: 1000)
        let viewMatrix = HillsMath.lookAt(eye: eye, center: center, up: SIMD3<Float>(0, 1, 0))

        // A soft, hazy blue-gray — only visible once fogDensity > 0.
        let redComponent: Float = Float(settings.fogColor.redComponent)
        let greenComponent: Float = Float(settings.fogColor.greenComponent)
        let blueComponent: Float = Float(settings.fogColor.blueComponent)
        let fogColor = SIMD4<Float>(redComponent, greenComponent, blueComponent, 0.6)

        encoder.setDepthStencilState(depthState)
        encoder.setFragmentSamplerState(sampler, index: 0)

        // MARK: Terrain

        // The heightmap is 100 units square, and the camera flies within 25
        // of its middle — close enough to an edge to see past it, under the
        // sky dome's rim (75 out), into nothing. So it's surrounded by
        // eight copies, each mirrored where it meets the middle one so the
        // hills carry on seamlessly, out to 150 in every direction.
        let hillsHeight = Float(settings.hillsHeight)
        encoder.setRenderPipelineState(terrainPipeline)
        encoder.setTriangleFillMode(wireframe ? .lines : .fill)
        encoder.setVertexBuffer(terrainVertexBuffer, offset: 0, index: 0)
        encoder.setFragmentTexture(detailTexture, index: 0)
        encoder.setFragmentTexture(lightTexture, index: 1)
        for tileZ in -1...1 {
            for tileX in -1...1 {
                let terrainModel = HillsMath.translation(SIMD3<Float>(Float(tileX) * 100, -hillsHeight * 0.5, Float(tileZ) * 100))
                    * HillsMath.scale(SIMD3<Float>(tileX == 0 ? 100 : -100, hillsHeight, tileZ == 0 ? 100 : -100))
                var terrainUniforms = HillsUniforms(modelMatrix: terrainModel, viewMatrix: viewMatrix,
                                                     projectionMatrix: projection, fogColor: fogColor,
                                                     fogDensity: Float(settings.fogDensity))
                encoder.setVertexBytes(&terrainUniforms, length: MemoryLayout<HillsUniforms>.stride, index: 1)
                encoder.setFragmentBytes(&terrainUniforms, length: MemoryLayout<HillsUniforms>.stride, index: 1)
                encoder.drawIndexedPrimitives(type: .triangle, indexCount: terrainIndexCount,
                                               indexType: .uint32, indexBuffer: terrainIndexBuffer, indexBufferOffset: 0)
            }
        }

        // MARK: Sky dome (skipped in wireframe, matching the original)

        if !wireframe {
            let skyModel = HillsMath.translation(SIMD3<Float>(0, -5, 0)) * HillsMath.rotationX(degrees: 270)
            var skyUniforms = HillsUniforms(modelMatrix: skyModel, viewMatrix: viewMatrix,
                                             projectionMatrix: projection, fogColor: fogColor,
                                             fogDensity: Float(settings.fogDensity))

            encoder.setRenderPipelineState(skyPipeline)
            encoder.setTriangleFillMode(.fill)
            encoder.setVertexBuffer(skyVertexBuffer, offset: 0, index: 0)
            encoder.setVertexBytes(&skyUniforms, length: MemoryLayout<HillsUniforms>.stride, index: 1)
            encoder.setFragmentBytes(&skyUniforms, length: MemoryLayout<HillsUniforms>.stride, index: 1)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: skyVertexCount)
        }

        encoder.endEncoding()
    }

    /// The sky dome's color at the horizon, seen through the fog — what
    /// shows anywhere nothing else is drawn.
    private func horizonColor() -> SIMD3<Float> {
        let sky = SIMD3<Float>(0.6, 0.8, 0.98)
        let fog = SIMD3<Float>(Float(settings.fogColor.redComponent), Float(settings.fogColor.greenComponent),
                               Float(settings.fogColor.blueComponent))
        let d = Float(settings.fogDensity) * 75
        let clearness = min(max(exp(-(d * d)), 0), 1)
        return fog + (sky - fog) * clearness
    }

    // MARK: Camera flight path

    /// Ports Scene.animate()'s Lissajous flight path exactly: the camera
    /// orbits on `(cos t, sin 1.7t) * radius`, and the look-at point is
    /// nudged ahead of the camera along its direction of travel (measured
    /// as a finite difference against last frame's position) by
    /// `lookAhead` units, so it visibly looks where it's heading.
    private func stepCamera(dt: CFTimeInterval) -> (eye: SIMD3<Float>, center: SIMD3<Float>) {
        let radius = 25.0
        let xfactor = 0.5

        smTime += dt * 0.002 * settings.speed

        var dx = cos(smTime + xfactor) * radius - eyeX
        var dz = sin(1.7 * (smTime + xfactor)) * radius - eyeZ
        let d = sqrt(dx * dx + dz * dz)
        if d > 0.0001 { dx /= d; dz /= d } else { dx = 0; dz = 0 }

        let lookAhead = settings.lookAhead

        let centerX = cos(smTime) * radius + dx * lookAhead
        let centerZ = sin(1.7 * smTime) * radius + dz * lookAhead
        eyeX = cos(smTime) * radius
        eyeZ = sin(1.7 * smTime) * radius

        let eye = SIMD3<Float>(Float(eyeX), Float(settings.cameraHeight), Float(eyeZ))
        let center = SIMD3<Float>(Float(centerX), 0, Float(centerZ))
        return (eye, center)
    }

    // MARK: Terrain mesh construction

    /// Ports HeightField.makeHeightField: subsamples the (typically much
    /// higher resolution) heightmap image down to a `gridSize` x
    /// `gridSize` mesh, mapping grayscale value to Y height.
    private func buildTerrain(gridSize: Int) {
        guard let url = resourceBundle.url(forResource: "heightmap", withExtension: "png"),
              let image = NSImage(contentsOf: url),
              let tiffData = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiffData),
              let srcBuffer = bitmap.bitmapData else {
            NSLog("Hills: failed to load heightmap.png")
            return
        }

        let pixelsWide = bitmap.pixelsWide
        let bytesPerRow = bitmap.bytesPerRow
        let samplesPerPixel = bitmap.samplesPerPixel

        var actualGridSize = gridSize
        var step = Float(pixelsWide) / Float(gridSize)
        if step < 1 {
            actualGridSize = pixelsWide
            step = 1
        }

        let lightTexDelta: Float = 1.0 / Float(pixelsWide)
        let detailTexDelta: Float = 32.0 / Float(pixelsWide)

        var vertices = [TerrainVertex]()
        vertices.reserveCapacity(actualGridSize * actualGridSize)

        for y in 0..<actualGridSize {
            for x in 0..<actualGridSize {
                // Edge to edge, -0.5…0.5 inclusive, so neighbouring
                // (mirrored) copies meet exactly with no gap.
                let vx = Float(x) / Float(actualGridSize - 1) - 0.5
                let vz = Float(y) / Float(actualGridSize - 1) - 0.5

                let xPixel = Int(Float(x) * step + 0.5)
                let yPixel = Int(Float(y) * step + 0.5)
                let clampedXPixel = min(xPixel, pixelsWide - 1)
                let clampedYPixel = min(yPixel, bitmap.pixelsHigh - 1)
                let byteIndex = clampedYPixel * bytesPerRow + clampedXPixel * samplesPerPixel
                let heightByte = srcBuffer[byteIndex]
                let vy = Float(heightByte) / 256.0

                let u0 = Float(x) * step * detailTexDelta
                let v0 = 1.0 - Float(y) * step * detailTexDelta
                let u1 = Float(x) * step * lightTexDelta
                let v1 = 1.0 - Float(y) * step * lightTexDelta

                vertices.append(TerrainVertex(x: vx, y: vy, z: vz, u0: u0, v0: v0, u1: u1, v1: v1))
            }
        }

        var indices = [UInt32]()
        indices.reserveCapacity((actualGridSize - 1) * (actualGridSize - 1) * 6)
        for y in 0..<(actualGridSize - 1) {
            for x in 0..<(actualGridSize - 1) {
                let i = UInt32(y * actualGridSize + x)
                let g = UInt32(actualGridSize)
                indices.append(i)
                indices.append(i + 1)
                indices.append(i + g)
                indices.append(i + g + 1)
                indices.append(i + g)
                indices.append(i + 1)
            }
        }

        terrainVertexBuffer = device.makeBuffer(bytes: vertices, length: vertices.count * MemoryLayout<TerrainVertex>.stride, options: [])
        terrainIndexBuffer = device.makeBuffer(bytes: indices, length: indices.count * MemoryLayout<UInt32>.stride, options: [])
        terrainIndexCount = indices.count
    }

    // MARK: Sky dome construction

    /// Ports SkyDome.generateDome + the per-vertex color computation from
    /// renderSkyDome (baked in here once, rather than recomputed on every
    /// draw call as the original's display-list build did).
    private func buildSkyDome() {
        let radius: Float = 75
        let dtheta: Float = 15
        let dphi: Float = 15
        let dtor = Float.pi / 180

        let startColor = SIMD3<Float>(0.6, 0.8, 0.98)
        let endColor = SIMD3<Float>(0.067, 0.196, 0.541)

        var vertices: [SkyVertex] = []

        func makeVertex(phi: Float, theta: Float) -> SkyVertex {
            let x = radius * sin(phi * dtor) * cos(theta * dtor)
            let y = radius * sin(phi * dtor) * sin(theta * dtor)
            let z = radius * cos(phi * dtor)
            let percentage = z / 40.0
            let color = startColor + (endColor - startColor) * percentage
            return SkyVertex(x: x, y: y, z: z, r: color.x, g: color.y, b: color.z)
        }

        var phi: Float = 0
        while phi <= 90 - dphi {
            var theta: Float = 0
            while theta <= 360 - dtheta {
                vertices.append(makeVertex(phi: phi, theta: theta))
                vertices.append(makeVertex(phi: phi + dphi, theta: theta))
                vertices.append(makeVertex(phi: phi, theta: theta + dtheta))
                vertices.append(makeVertex(phi: phi + dphi, theta: theta + dtheta))
                theta += dtheta
            }
            phi += dphi
        }

        skyVertexBuffer = device.makeBuffer(bytes: vertices, length: vertices.count * MemoryLayout<SkyVertex>.stride, options: [])
        skyVertexCount = vertices.count
    }

    // MARK: Texture loading

    private func loadTexture(named name: String, withExtension ext: String) -> MTLTexture? {
        guard let url = resourceBundle.url(forResource: name, withExtension: ext) else {
            NSLog("Hills: missing texture resource \(name).\(ext)")
            return nil
        }
        let loader = MTKTextureLoader(device: device)
        do {
            return try loader.newTexture(URL: url, options: [
                .generateMipmaps: true,
                .SRGB: false
            ])
        } catch {
            NSLog("Hills: failed to load texture \(name).\(ext): \(error)")
            return nil
        }
    }
}
