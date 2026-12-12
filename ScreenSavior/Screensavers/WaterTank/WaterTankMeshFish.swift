import Foundation
import Metal
import MetalKit
import simd

/// Must match `WaterTankFishFrame` in WaterTankShaders.metal.
struct WaterTankFishFrame {
    var viewProjection: simd_float4x4
    var lightDirection: SIMD4<Float>
    var eye: SIMD4<Float>
}

/// Must match `WaterTankFishObject` in WaterTankShaders.metal.
struct WaterTankFishObject {
    var model: simd_float4x4
    var swim: SIMD4<Float>
    var color: SIMD4<Float>
    /// x: how far the paired fins are flapped out (model units at their tips),
    /// y: gloss, z: how much the median fins' edges ripple. Set per part.
    var fins: SIMD4<Float> = .zero
}

/// One vertex of a fish mesh, packed to match the pipeline's vertex descriptor.
struct WaterTankMeshVertex {
    var px: Float, py: Float, pz: Float
    var nx: Float, ny: Float, nz: Float
    var u: Float, v: Float

    init(position p: SIMD3<Float>, normal n: SIMD3<Float>, uv: SIMD2<Float>) {
        px = p.x; py = p.y; pz = p.z
        nx = n.x; ny = n.y; nz = n.z
        u = uv.x; v = uv.y
    }

    var position: SIMD3<Float> {
        get { SIMD3(px, py, pz) }
        set { px = newValue.x; py = newValue.y; pz = newValue.z }
    }
    var normal: SIMD3<Float> {
        get { SIMD3(nx, ny, nz) }
        set { nx = newValue.x; ny = newValue.y; nz = newValue.z }
    }
}

/// A fish mesh ready to draw: facing +x, nose at x = 0.5 and tail at −0.5,
/// y up, centered. Each part has its own skin (texture and colour).
final class WaterTankMeshModel {
    struct Part {
        let indexBuffer: MTLBuffer
        let count: Int
        let texture: MTLTexture?
        let color: SIMD4<Float>
        let finish: Finish
    }

    /// How a part is drawn beyond its skin.
    struct Finish {
        /// Paired fins (pectoral, pelvic) flap; their u runs root to tip.
        var flaps = false
        /// How much median fins (dorsal, anal, tail) ripple along their edges; 0 not at all.
        var ripples: Float = 0
        /// Shininess: 1 for skin.
        var gloss: Float = 1
        /// A solid fin sheet, lit through from either side like a thin membrane.
        var twoSided = false
        /// Surface relief, x and y along the model's x and y (as the skin is projected).
        var normalMap: MTLTexture? = nil
    }

    let vertexBuffer: MTLBuffer
    let parts: [Part]

    init?(device: MTLDevice, vertices: [WaterTankMeshVertex],
          parts: [(indices: [UInt32], texture: MTLTexture?, color: SIMD4<Float>)], finishes: [Int: Finish] = [:]) {
        guard !vertices.isEmpty,
              let vertexBuffer = device.makeBuffer(bytes: vertices,
                                                   length: vertices.count * MemoryLayout<WaterTankMeshVertex>.stride) else {
            return nil
        }
        self.vertexBuffer = vertexBuffer
        self.parts = parts.enumerated().compactMap { index, part in
            guard !part.indices.isEmpty,
                  let buffer = device.makeBuffer(bytes: part.indices, length: part.indices.count * MemoryLayout<UInt32>.stride) else {
                return nil
            }
            return Part(indexBuffer: buffer, count: part.indices.count, texture: part.texture, color: part.color,
                        finish: finishes[index] ?? Finish())
        }
        if self.parts.isEmpty { return nil }
    }

    /// Scales and centers `vertices` in place so the model fits within
    /// −0.5…0.5 (a fish facing +x then runs the whole way along x).
    static func normalize(_ vertices: inout [WaterTankMeshVertex]) {
        guard let first = vertices.first?.position else { return }
        var lo = first, hi = first
        for v in vertices { lo = simd_min(lo, v.position); hi = simd_max(hi, v.position) }
        let center = (lo + hi) / 2
        let extent = hi - lo
        let length = max(extent.x, extent.y, extent.z, 1e-6)
        for i in vertices.indices { vertices[i].position = (vertices[i].position - center) / length }
    }
}

/// The pipeline and shared state every mesh fish draws with.
final class WaterTankMeshFishRenderer {

    let device: MTLDevice
    let pipeline: MTLRenderPipelineState
    let sampler: MTLSamplerState
    let whiteTexture: MTLTexture?
    /// A normal map with no relief, for parts without one.
    let flatTexture: MTLTexture?

    private static var cache: [ObjectIdentifier: WaterTankMeshFishRenderer] = [:]

    /// One per device, built the first time a tank needs it.
    static func shared(device: MTLDevice, library: MTLLibrary) -> WaterTankMeshFishRenderer? {
        if let cached = cache[ObjectIdentifier(device)] { return cached }
        let made = WaterTankMeshFishRenderer(device: device, library: library)
        cache[ObjectIdentifier(device)] = made
        return made
    }

    private init?(device: MTLDevice, library: MTLLibrary) {
        self.device = device
        let vertexDescriptor = MTLVertexDescriptor()
        let attributes: [(MTLVertexFormat, Int)] = [(.float3, 0), (.float3, 12), (.float2, 24)]
        for (i, (format, offset)) in attributes.enumerated() {
            vertexDescriptor.attributes[i].format = format
            vertexDescriptor.attributes[i].offset = offset
        }
        vertexDescriptor.layouts[0].stride = MemoryLayout<WaterTankMeshVertex>.stride

        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "waterTankFishVertex")
        descriptor.fragmentFunction = library.makeFunction(name: "waterTankFishFragment")
        descriptor.vertexDescriptor = vertexDescriptor
        let color = descriptor.colorAttachments[0]!
        color.pixelFormat = .bgra8Unorm
        color.isBlendingEnabled = true
        color.sourceRGBBlendFactor = .one   // skins load premultiplied
        color.destinationRGBBlendFactor = .oneMinusSourceAlpha
        color.sourceAlphaBlendFactor = .one
        color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        descriptor.depthAttachmentPixelFormat = .depth32Float
        guard descriptor.vertexFunction != nil, descriptor.fragmentFunction != nil,
              let pipeline = try? device.makeRenderPipelineState(descriptor: descriptor) else {
            NSLog("Water Tank: could not build the fish pipeline")
            return nil
        }
        self.pipeline = pipeline

        let skin = MTLSamplerDescriptor()
        skin.minFilter = .linear; skin.magFilter = .linear; skin.mipFilter = .linear
        skin.sAddressMode = .repeat; skin.tAddressMode = .repeat
        skin.maxAnisotropy = 8
        guard let sampler = device.makeSamplerState(descriptor: skin) else { return nil }
        self.sampler = sampler

        let white = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false)
        whiteTexture = device.makeTexture(descriptor: white)
        var pixel: UInt32 = 0xffff_ffff
        whiteTexture?.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: &pixel, bytesPerRow: 4)
        flatTexture = device.makeTexture(descriptor: white)
        var flat: UInt32 = 0xffff_8080   // (0.5, 0.5, 1): straight out
        flatTexture?.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: &flat, bytesPerRow: 4)
    }

    /// A texture from an image, with mipmaps, or nil.
    func texture(from image: CGImage) -> MTLTexture? {
        try? MTKTextureLoader(device: device).newTexture(cgImage: image, options: [
            .generateMipmaps: true, .SRGB: false, .origin: MTKTextureLoader.Origin.topLeft
        ])
    }

    func draw(_ model: WaterTankMeshModel, object: WaterTankFishObject, frame: WaterTankFishFrame,
              in context: WaterTankFishDrawContext) {
        let encoder = context.encoder
        var frame = frame
        var object = object
        encoder.setRenderPipelineState(pipeline)
        encoder.setCullMode(.none)
        encoder.setVertexBytes(&frame, length: MemoryLayout<WaterTankFishFrame>.stride, index: 1)
        encoder.setFragmentBytes(&frame, length: MemoryLayout<WaterTankFishFrame>.stride, index: 1)
        encoder.setFragmentSamplerState(sampler, index: 0)
        encoder.setVertexBuffer(model.vertexBuffer, offset: 0, index: 0)
        let base = object.color
        let flap = object.fins.x
        for part in model.parts {
            object.color = base * part.color
            object.fins = SIMD4(part.finish.flaps ? flap : 0, part.finish.gloss, part.finish.ripples, part.finish.twoSided ? 1 : 0)
            encoder.setFragmentTexture(part.finish.normalMap ?? flatTexture, index: 1)
            encoder.setVertexBytes(&object, length: MemoryLayout<WaterTankFishObject>.stride, index: 2)
            encoder.setFragmentBytes(&object, length: MemoryLayout<WaterTankFishObject>.stride, index: 2)
            encoder.setFragmentTexture(part.texture ?? whiteTexture, index: 0)
            encoder.drawIndexedPrimitives(type: .triangle, indexCount: part.count, indexType: .uint32,
                                          indexBuffer: part.indexBuffer, indexBufferOffset: 0)
        }
    }
}

/// A kind of mesh fish: its model (loaded the first time one swims in) and
/// how it moves.
final class WaterTankMeshSpecies: WaterTankFishSpecies {
    struct Motion {
        /// Drawn length in world units (a stock aquarium fish is about 1.4).
        var length: Float = 1.4
        var cruise: Float = 0.85
        var turnRate: Float = 0.9
        /// Tail beats per second at cruise speed.
        var beat: Float = 2.0
        /// Tail sway at cruise, as a fraction of body length.
        var sway: Float = 0.07
        /// Waves along the body at once: more for long, sinuous swimmers.
        var waves: Float = 0.85
    }

    let name: String
    let motion: Motion
    private let renderer: WaterTankMeshFishRenderer
    private let load: () -> WaterTankMeshModel?
    private var model: WaterTankMeshModel?
    private var triedLoading = false

    init(name: String, motion: Motion, renderer: WaterTankMeshFishRenderer, load: @escaping () -> WaterTankMeshModel?) {
        self.name = name
        self.motion = motion
        self.renderer = renderer
        self.load = load
    }

    func makeFish(position: SIMD3<Float>, direction: SIMD3<Float>) -> WaterTankFish? {
        if !triedLoading {
            triedLoading = true
            model = load()
            if model == nil { NSLog("Water Tank: could not load fish \(name)") }
        }
        guard let model else { return nil }
        return WaterTankMeshFish(model: model, motion: motion, renderer: renderer, position: position, direction: direction)
    }
}

/// One swimming mesh fish: a travelling body wave that grows toward the
/// tail and quickens with speed, a curl into turns, and a lean (bank) into them.
final class WaterTankMeshFish: WaterTankFish {
    var position: SIMD3<Float>
    var direction: SIMD3<Float>
    var speed: Float
    var length: Float { motion.length }
    var cruise: Float { motion.cruise }
    var turnRate: Float { motion.turnRate }

    private let model: WaterTankMeshModel
    private let motion: WaterTankMeshSpecies.Motion
    private let renderer: WaterTankMeshFishRenderer
    private var phase = Float.random(in: 0..<(2 * .pi))
    private var curl: Float = 0
    private var bank: Float = 0
    private var sway: Float
    private var finPhase = Float.random(in: 0..<(2 * .pi))
    private var flutter: Float = 0.3

    init(model: WaterTankMeshModel, motion: WaterTankMeshSpecies.Motion, renderer: WaterTankMeshFishRenderer,
         position: SIMD3<Float>, direction: SIMD3<Float>) {
        self.model = model
        self.motion = motion
        self.renderer = renderer
        self.position = position
        self.direction = simd_normalize(direction)
        speed = motion.cruise
        sway = motion.sway
    }

    func animate(dt: Float, previousDirection previous: SIMD3<Float>) {
        guard dt > 0 else { return }
        let effort = min(1.6, speed / max(motion.cruise, 0.01))
        phase += dt * motion.beat * 2 * .pi * (0.5 + 0.5 * effort)
        if phase > 1000 { phase -= 2 * .pi * 100 }
        sway += (motion.sway * (0.6 + 0.4 * effort) - sway) * min(1, dt * 2)

        // How fast the heading is swinging round, signed: + is a turn to the fish's left.
        let yawBefore = atan2(previous.z, previous.x)
        var yawChange = atan2(direction.z, direction.x) - yawBefore
        if yawChange > .pi { yawChange -= 2 * .pi }
        if yawChange < -.pi { yawChange += 2 * .pi }
        let turning = max(-1.5, min(1.5, yawChange / dt))
        curl += (-turning * 0.12 - curl) * min(1, dt * 3)
        bank += (turning * 0.25 - bank) * min(1, dt * 2)

        // Paired fins: a gentle steady scull, working harder in turns and when slow.
        let wanted = 0.35 + 0.5 * min(1, abs(turning)) + 0.3 * max(0, 1 - effort)
        flutter += (wanted - flutter) * min(1, dt * 2)
        finPhase += dt * 2 * .pi * (1.1 + 0.9 * flutter)
        if finPhase > 1000 { finPhase -= 2 * .pi * 100 }
    }

    func draw(_ context: WaterTankFishDrawContext) {
        let frame = WaterTankFishFrame(viewProjection: context.viewProjection,
                                       lightDirection: SIMD4(simd_normalize(SIMD3<Float>(0.15, 1, -0.35)), 0),
                                       eye: SIMD4(context.eye, context.time))
        let object = WaterTankFishObject(model: modelMatrix(),
                                         swim: SIMD4(sway, phase, motion.waves, curl),
                                         color: SIMD4(1, 1, 1, 1),
                                         fins: SIMD4(0.035 * flutter * (0.5 + 0.5 * sin(finPhase)), 0, 0, 0))
        renderer.draw(model, object: object, frame: frame, in: context)
    }

    /// Fish space (nose +x, up +y) to world, scaled to `length`.
    private func modelMatrix() -> simd_float4x4 {
        let x = direction
        var up = SIMD3<Float>(0, 1, 0) - x * simd_dot(x, SIMD3(0, 1, 0))
        up = simd_length(up) > 1e-4 ? simd_normalize(up) : SIMD3(0, 1, 0)
        let side = simd_cross(x, up)
        let y = up * cos(bank) + side * sin(bank)
        let z = simd_cross(x, y)
        let k = motion.length
        return simd_float4x4(columns: (SIMD4(x * k, 0), SIMD4(y * k, 0), SIMD4(z * k, 0), SIMD4(position, 1)))
    }
}
