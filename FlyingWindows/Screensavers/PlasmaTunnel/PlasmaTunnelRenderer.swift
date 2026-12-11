import Cocoa
import Metal
import MetalKit
import simd

/// Interleaved vertex: object-space position, normal, wall UV and which of
/// the four wall textures this quad uses. Tightly packed floats (36 bytes).
private struct TunnelVertex {
    var x: Float, y: Float, z: Float
    var nx: Float, ny: Float, nz: Float
    var u: Float, v: Float
    var wallIndex: Float
}

/// Must match `PlasmaTunnelUniforms` in PlasmaTunnelShaders.metal.
private struct PlasmaTunnelUniforms {
    var modelView: simd_float4x4
    var projection: simd_float4x4
    var wallColor: SIMD4<Float>
    var fogColor: SIMD4<Float>
    var causticPlaneS: SIMD4<Float>
    var causticPlaneT: SIMD4<Float>
    var fogStart: Float
    var fogEnd: Float
    var causticIndex: Float
}

/// Renders Plasma Tunnel: a flight down a twisting, breathing tube whose
/// walls are a checkerboard of four plasma textures, lit by one light
/// behind the camera, with animated water caustics multiplied over them
/// and colored linear fog swallowing the far end.
///
/// Reverse-engineered from the original's x86_64 binary (Plasma Tunnel
/// v1.4 by awe^fruitz of dojo — `-InitTunnel`, `-DoTunnel` and
/// `-drawTunnel:isCaustic:`). Every constant below is the original's own;
/// its immediate-mode OpenGL is rebuilt as one Metal draw per frame.
final class PlasmaTunnelRenderer: NSObject, MTKViewDelegate {

    // MARK: Constants from the original

    private static let ringCount = 100          // dotRing[100][20]
    private static let segmentsPerRing = 20
    private static let pathLength = 160         // dotOffset[160]
    private static let pathPeriod = 150         // ringPos wraps at 150 (LCM of the path's sine periods)
    private static let visibleSegments = 22
    private static let segmentDepth: Float = 0.5
    private static let farCapZ: Float = -9.7    // past this, the last segment closes to a point
    private static let fogEnd: Float = 10
    /// The original stepped its animation in whole ticks of 1/67 s; this
    /// port uses the same rate but fractional ticks, for smooth motion
    /// at any display refresh rate.
    private static let ticksPerSecond: Double = 67

    private struct RingVertex { var position: SIMD2<Float>; var normal: SIMD3<Float> }
    private struct PathPoint { var offset: SIMD2<Float>; var yaw: Float; var pitch: Float; var ring: Int }

    /// The ring cross-sections: radius breathes 0.6...2.0 across the 100
    /// variants; normals lean toward the viewer (z = 0.7) like the original.
    private static let rings: [[RingVertex]] = (0..<ringCount).map { i in
        let radius = 1.3 + 0.7 * sin(Float(i) * 0.06283185)
        return (0..<segmentsPerRing).map { j in
            let angle = Float(j) * 0.31415927
            let p = SIMD2<Float>(cos(angle) * radius, sin(angle) * radius)
            let length = sqrt(p.x * p.x + p.y * p.y + 0.49)
            let normal = length == 0 ? SIMD3<Float>(1, 0, 0) : SIMD3<Float>(-p.x / length, -p.y / length, 0.7 / length)
            return RingVertex(position: p, normal: normal)
        }
    }

    /// The flight path: per ring, where its center sits, which way the
    /// camera faces there, and which ring cross-section it uses.
    private static let path: [PathPoint] = (0..<pathLength).map { k in
        let f = Float(k)
        return PathPoint(offset: SIMD2<Float>(sin(f * 0.12566371) * 3, cos(f * 0.20943952) * 1.1),
                         yaw: cos(f * 0.12566371) * 22.5,
                         pitch: sin(f * 0.20943952) * 30,
                         ring: Int((sin(f * 0.083775803) + 1) * 50))
    }

    /// The original kept its caustic texgen "zoom" in a C static, so it
    /// only zoomed in once per process — the first run starts with huge
    /// caustics that tighten over ~24 seconds; later runs start tight.
    private static var causticZoom: Float = 0

    // MARK: Metal

    private let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private let depthState: MTLDepthStencilState
    private let sampler: MTLSamplerState
    private let wallTextures: MTLTexture
    private let causticTextures: MTLTexture

    // MARK: Animation state (the original's ivars)

    private let settings = PlasmaTunnelSettings.shared
    private var base: Float = 0.3              // gBase
    private var ringPos = 0
    private var firstRow = false
    private var currentCaustic = 0
    private var causticPause: Float = 0
    private var randomWallPosition = SIMD3<Float>(repeating: 0)
    private var randomFogPosition = SIMD3<Float>(repeating: 0)
    private var randomFogStart: Float = 0
    private var lastFrameTime: CFTimeInterval?

    init?(device: MTLDevice) {
        self.device = device
        guard let queue = device.makeCommandQueue(),
              let library = device.makeDefaultLibrary(),
              let vertexFn = library.makeFunction(name: "plasmaTunnelVertex"),
              let fragmentFn = library.makeFunction(name: "plasmaTunnelFragment") else {
            NSLog("Plasma Tunnel: could not load Metal shaders")
            return nil
        }
        commandQueue = queue

        let float = MemoryLayout<Float>.stride
        let vertexDescriptor = MTLVertexDescriptor()
        for (index, (format, offset)) in [(MTLVertexFormat.float3, 0), (.float3, 3), (.float2, 6), (.float, 8)].enumerated() {
            vertexDescriptor.attributes[index].format = format
            vertexDescriptor.attributes[index].offset = offset * float
            vertexDescriptor.attributes[index].bufferIndex = 0
        }
        vertexDescriptor.layouts[0].stride = MemoryLayout<TunnelVertex>.stride

        let pipelineDescriptor = MTLRenderPipelineDescriptor()
        pipelineDescriptor.vertexFunction = vertexFn
        pipelineDescriptor.fragmentFunction = fragmentFn
        pipelineDescriptor.vertexDescriptor = vertexDescriptor
        pipelineDescriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
        pipelineDescriptor.depthAttachmentPixelFormat = .depth32Float
        do {
            pipeline = try device.makeRenderPipelineState(descriptor: pipelineDescriptor)
        } catch {
            NSLog("Plasma Tunnel: failed to build pipeline state: \(error)")
            return nil
        }

        let depthDescriptor = MTLDepthStencilDescriptor()
        depthDescriptor.depthCompareFunction = .lessEqual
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

        guard let walls = Self.loadTextureStrip(named: "plasmatunnel_walls", size: 64, count: 4, device: device, queue: queue),
              let caustics = Self.loadTextureStrip(named: "plasmatunnel_caustics", size: 128, count: 16, device: device, queue: queue) else {
            return nil
        }
        wallTextures = walls
        causticTextures = caustics

        super.init()
    }

    // MARK: MTKViewDelegate

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) { }

    func draw(in view: MTKView) {
        let now = CACurrentMediaTime()
        let dt = lastFrameTime.map { min(now - $0, 0.1) } ?? (1.0 / 60.0)
        lastFrameTime = now

        guard let drawable = view.currentDrawable,
              let renderPassDescriptor = view.currentRenderPassDescriptor,
              let commandBuffer = commandQueue.makeCommandBuffer() else {
            return
        }
        let aspect = Float(view.drawableSize.width / max(view.drawableSize.height, 1))
        encodeFrame(dt: dt, aspect: aspect, renderPass: renderPassDescriptor, commandBuffer: commandBuffer)
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }

    /// Advances the animation by `dt` seconds and encodes one frame into
    /// `renderPass` (which needs a color and a depth attachment). Separate
    /// from `draw(in:)` so a frame can also be rendered offscreen.
    func encodeFrame(dt: Double, aspect: Float, renderPass renderPassDescriptor: MTLRenderPassDescriptor,
                     commandBuffer: MTLCommandBuffer) {
        var uniforms = step(ticks: Float(dt * Self.ticksPerSecond), aspect: aspect)
        let vertices = buildTunnel()

        guard let vertexBuffer = device.makeBuffer(bytes: vertices, length: vertices.count * MemoryLayout<TunnelVertex>.stride),
              let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: renderPassDescriptor) else {
            return
        }

        encoder.setRenderPipelineState(pipeline)
        encoder.setDepthStencilState(depthState)
        encoder.setVertexBuffer(vertexBuffer, offset: 0, index: 0)
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<PlasmaTunnelUniforms>.stride, index: 1)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<PlasmaTunnelUniforms>.stride, index: 1)
        encoder.setFragmentTexture(wallTextures, index: 0)
        encoder.setFragmentTexture(causticTextures, index: 1)
        encoder.setFragmentSamplerState(sampler, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: vertices.count)
        encoder.endEncoding()
    }

    // MARK: Per-frame animation (DoTunnel + both drawTunnel passes' state)

    private func step(ticks: Float, aspect: Float) -> PlasmaTunnelUniforms {
        let randomize = settings.randomize

        // Fog — DoTunnel.
        let fogColor: SIMD3<Float>
        let fogStart: Float
        if randomize {
            fogColor = SIMD3(sin(randomFogPosition.x) * 0.3 + 0.7,
                             cos(randomFogPosition.y) * 0.35 + 0.65,
                             sin(randomFogPosition.z) * 0.4 + 0.6)
            fogStart = sin(randomFogStart) * 3.95 + 4.05
            randomFogPosition += ticks * SIMD3(0.0002, 0.00065, 0.0003)
            randomFogStart += ticks * 0.005
        } else {
            fogColor = settings.fogColor
            fogStart = settings.fogStart
        }

        // Fly forward: each time the nearest ring passes behind the
        // camera, advance one step along the path.
        // Speed (not in the original) scales only the flight — caustics
        // and Randomize drift keep the original's pace.
        base += ticks * settings.speed * 0.025
        while base >= 0.8 {
            base -= Self.segmentDepth
            ringPos += 1
            if ringPos >= Self.pathPeriod { ringPos -= Self.pathPeriod }
            firstRow.toggle()
        }

        // Wall color — drawTunnel's wall pass.
        let wallColor: SIMD3<Float>
        if randomize {
            wallColor = SIMD3(sin(randomWallPosition.x) * 0.4 + 0.6,
                              sin(randomWallPosition.y) * 0.3 + 0.7,
                              cos(randomWallPosition.z) * 0.35 + 0.65)
            randomWallPosition += ticks * SIMD3(0.0003, 0.0002, 0.00065)
        } else {
            wallColor = settings.wallColor
        }

        // Caustics — drawTunnel's caustic pass: zoom the texgen planes in
        // (once per process), and flip frames at half the tick rate.
        if Self.causticZoom < 16 {
            Self.causticZoom += ticks * 0.01
        }
        let zoom = Self.causticZoom
        causticPause += ticks
        while causticPause > 1 {
            currentCaustic += 1
            causticPause -= 2
        }
        currentCaustic %= 16

        // Camera — glTranslatef/glRotatef along the interpolated path.
        let t = (base - 0.3) * 2
        let p1 = Self.path[ringPos + 1]
        let p2 = Self.path[ringPos + 2]
        let offset = p1.offset + (p2.offset - p1.offset) * t
        let modelView = Self.translation(SIMD3(-offset.x, -offset.y, 0))
            * Self.rotation(degrees: p1.yaw + (p2.yaw - p1.yaw) * t, axis: SIMD3(0, 1, 0))
            * Self.rotation(degrees: p1.pitch + (p2.pitch - p1.pitch) * t, axis: SIMD3(1, 0, 0))

        return PlasmaTunnelUniforms(
            modelView: modelView,
            projection: Self.perspective(fovYDegrees: 45, aspect: aspect, near: 0.01, far: 11.5),
            wallColor: SIMD4(wallColor, 1),
            fogColor: SIMD4(fogColor, 1),
            causticPlaneS: SIMD4(zoom * 0.05, zoom * 0.03, 0, 0),
            causticPlaneT: SIMD4(0, zoom * 0.03, zoom * 0.05, 0),
            fogStart: fogStart,
            fogEnd: Self.fogEnd,
            causticIndex: Float(currentCaustic))
    }

    // MARK: Geometry (drawTunnel's triangle strips)

    /// Rebuilds the visible tube: 22 segments, each a ring of 20 quads
    /// joining this path point's ring to the next one's. Wall textures
    /// alternate 1,0,1,0… around each ring and swap pairs (0/1 ↔ 2/3)
    /// every segment, so the checkerboard stays fixed to the walls as
    /// they stream past. The farthest segment closes to a point.
    private func buildTunnel() -> [TunnelVertex] {
        var vertices: [TunnelVertex] = []
        vertices.reserveCapacity(Self.visibleSegments * Self.segmentsPerRing * 6)

        var z = base
        var current = ringPos
        var next = (ringPos + 1) % Self.pathPeriod
        var swapPair = firstRow
        var alternate = 1

        for _ in 0..<Self.visibleSegments {
            let nextZ = z - Self.segmentDepth
            let currentPoint = Self.path[current]
            let nextPoint = Self.path[next]
            let currentRing = Self.rings[currentPoint.ring]
            let nextRing = Self.rings[nextPoint.ring]
            let closesToPoint = !(z > Self.farCapZ)

            for j in 0..<Self.segmentsPerRing {
                let j2 = (j + 1) % Self.segmentsPerRing
                let wallIndex = Float(alternate + (swapPair ? 2 : 0))
                alternate ^= 1

                func vertex(_ ring: RingVertex, _ center: SIMD2<Float>, _ z: Float, _ u: Float, _ v: Float, collapse: Bool = false) -> TunnelVertex {
                    let p = collapse ? SIMD2<Float>(0, 0) : ring.position + center
                    return TunnelVertex(x: p.x, y: p.y, z: z, nx: ring.normal.x, ny: ring.normal.y, nz: ring.normal.z,
                                        u: u, v: v, wallIndex: wallIndex)
                }

                let a = vertex(currentRing[j], currentPoint.offset, z, 0, 0)
                let b = vertex(currentRing[j2], currentPoint.offset, z, 1, 0)
                let c = vertex(nextRing[j], nextPoint.offset, nextZ, 0, 1, collapse: closesToPoint)
                let d = vertex(nextRing[j2], nextPoint.offset, nextZ, 1, 1, collapse: closesToPoint)
                vertices += [a, b, c, c, b, d]
            }

            swapPair.toggle()
            current = next
            next = (next + 1) % Self.pathPeriod
            z = nextZ
        }
        return vertices
    }

    // MARK: Textures

    /// Loads a vertical strip of `count` square greyscale textures (the
    /// original's LZO-packed GL_LUMINANCE images, extracted to PNG) into
    /// one mipmapped r8 texture array.
    private static func loadTextureStrip(named name: String, size: Int, count: Int,
                                         device: MTLDevice, queue: MTLCommandQueue) -> MTLTexture? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "png"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              image.width == size, image.height == size * count else {
            NSLog("Plasma Tunnel: missing or malformed texture \(name).png")
            return nil
        }

        var pixels = [UInt8](repeating: 0, count: size * size * count)
        let drew = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: size, height: size * count,
                                          bitsPerComponent: 8, bytesPerRow: size,
                                          space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size * count))
            return true
        }
        guard drew else { return nil }

        let descriptor = MTLTextureDescriptor()
        descriptor.textureType = .type2DArray
        descriptor.pixelFormat = .r8Unorm
        descriptor.width = size
        descriptor.height = size
        descriptor.arrayLength = count
        descriptor.mipmapLevelCount = Int(log2(Double(size))) + 1
        descriptor.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }

        // CGContext memory is top row first, which is also Metal's (and
        // the original GL upload's) t = 0 — no flip needed.
        for slice in 0..<count {
            pixels.withUnsafeBytes { buffer in
                texture.replace(region: MTLRegionMake2D(0, 0, size, size), mipmapLevel: 0, slice: slice,
                                withBytes: buffer.baseAddress! + slice * size * size,
                                bytesPerRow: size, bytesPerImage: size * size)
            }
        }

        if let commandBuffer = queue.makeCommandBuffer(), let blit = commandBuffer.makeBlitCommandEncoder() {
            blit.generateMipmaps(for: texture)
            blit.endEncoding()
            commandBuffer.commit()
        }
        return texture
    }

    // MARK: Matrix helpers (GL conventions, Metal's 0...1 clip depth)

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

    /// Same as glRotatef(degrees, axis.x, axis.y, axis.z).
    private static func rotation(degrees: Float, axis: SIMD3<Float>) -> simd_float4x4 {
        simd_float4x4(simd_quatf(angle: degrees * .pi / 180, axis: normalize(axis)))
    }
}
