import Cocoa
import Metal
import MetalKit
import simd

/// Must match `PipesUniforms` in PipesShaders.metal.
private struct PipesUniforms {
    var viewProjection: simd_float4x4
    var model: simd_float4x4
    var lightDirection: SIMD4<Float>
    var fade: Float
}

/// Renders Pipes: grows a `PipesScene` each frame, appends whatever has
/// finished growing to a persistent GPU buffer (so the cost per frame stays
/// flat however many pipes are on screen), draws the still-growing heads
/// from a small per-frame buffer, and fades the scene out to start over —
/// after optionally turning the finished structure 270° to show it off
/// ("3D Review").
final class PipesRenderer: NSObject, MTKViewDelegate {

    static let sampleCount = 4
    private static let fadeDuration: Double = 2.0
    /// 3D Review: how long the 270° turn takes, how far the camera backs
    /// off to take in more of the structure, and how far it tips toward the viewer.
    private static let reviewDuration: Double = 12.0
    private static let reviewTurn: Float = 1.5 * .pi
    private static let reviewDolly: Float = 8
    private static let reviewTilt: Float = 0.35
    /// Persistent buffer capacity; reaching it ends the scene early.
    private static let maxVertices = 2_000_000
    private static let maxIndices = 6_000_000

    private let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private let depthState: MTLDepthStencilState
    private let staticVertices: MTLBuffer
    private let staticIndices: MTLBuffer
    private var staticVertexCount = 0
    private var staticIndexCount = 0

    private let settings = PipesSettings.shared
    private let scene = PipesScene()
    private var heads = PipesMeshBuilder()
    private var sceneTime: Double = 0
    private enum Phase {
        case growing
        case reviewing(start: Double)
        case fading(start: Double)
    }
    private var phase: Phase = .growing
    /// Whether this scene got a 3D Review, so the fade holds its final pose.
    private var reviewed = false
    private var reviewSpin: Float = 1
    /// Set when the persistent buffers can't take any more geometry.
    private var outOfRoom = false
    private var lastFrameTime: CFTimeInterval?

    init?(device: MTLDevice, library: MTLLibrary? = nil) {
        self.device = device
        guard let queue = device.makeCommandQueue(),
              let library = library ?? device.makeDefaultLibrary(),
              let vertexFn = library.makeFunction(name: "pipesVertex"),
              let fragmentFn = library.makeFunction(name: "pipesFragment") else {
            NSLog("Pipes: could not load Metal shaders")
            return nil
        }
        commandQueue = queue

        let float = MemoryLayout<Float>.stride
        let vertexDescriptor = MTLVertexDescriptor()
        for index in 0..<3 {
            vertexDescriptor.attributes[index].format = .float3
            vertexDescriptor.attributes[index].offset = index * 3 * float
            vertexDescriptor.attributes[index].bufferIndex = 0
        }
        vertexDescriptor.layouts[0].stride = MemoryLayout<PipesVertex>.stride

        let pipelineDescriptor = MTLRenderPipelineDescriptor()
        pipelineDescriptor.vertexFunction = vertexFn
        pipelineDescriptor.fragmentFunction = fragmentFn
        pipelineDescriptor.vertexDescriptor = vertexDescriptor
        pipelineDescriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
        pipelineDescriptor.depthAttachmentPixelFormat = .depth32Float
        pipelineDescriptor.rasterSampleCount = Self.sampleCount
        do {
            pipeline = try device.makeRenderPipelineState(descriptor: pipelineDescriptor)
        } catch {
            NSLog("Pipes: failed to build pipeline state: \(error)")
            return nil
        }

        let depthDescriptor = MTLDepthStencilDescriptor()
        depthDescriptor.depthCompareFunction = .less
        depthDescriptor.isDepthWriteEnabled = true
        guard let depthState = device.makeDepthStencilState(descriptor: depthDescriptor),
              let vertices = device.makeBuffer(length: Self.maxVertices * MemoryLayout<PipesVertex>.stride, options: .storageModeShared),
              let indices = device.makeBuffer(length: Self.maxIndices * MemoryLayout<UInt32>.stride, options: .storageModeShared) else {
            return nil
        }
        self.depthState = depthState
        staticVertices = vertices
        staticIndices = indices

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

    /// Advances the scene by `dt` seconds and encodes one frame into
    /// `renderPass` (a multisampled color + depth target).
    func encodeFrame(dt: Double, aspect: Float, renderPass: MTLRenderPassDescriptor, commandBuffer: MTLCommandBuffer) {
        let (fade, model) = step(dt: dt)

        heads.removeAll()
        scene.buildHeads(into: &heads)

        var uniforms = PipesUniforms(
            viewProjection: Self.perspective(fovYDegrees: 60, aspect: aspect, near: 0.1, far: 160),
            model: model,
            lightDirection: SIMD4(normalize(SIMD3<Float>(-0.3, 0.6, 0.74)), 0),
            fade: fade)

        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: renderPass) else { return }
        encoder.setRenderPipelineState(pipeline)
        encoder.setDepthStencilState(depthState)
        encoder.setCullMode(.none)
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<PipesUniforms>.stride, index: 1)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<PipesUniforms>.stride, index: 1)

        if staticIndexCount > 0 {
            encoder.setVertexBuffer(staticVertices, offset: 0, index: 0)
            encoder.drawIndexedPrimitives(type: .triangle, indexCount: staticIndexCount, indexType: .uint32,
                                          indexBuffer: staticIndices, indexBufferOffset: 0)
        }
        if !heads.indices.isEmpty,
           let vertexBuffer = device.makeBuffer(bytes: heads.vertices, length: heads.vertices.count * MemoryLayout<PipesVertex>.stride),
           let indexBuffer = device.makeBuffer(bytes: heads.indices, length: heads.indices.count * MemoryLayout<UInt32>.stride) {
            encoder.setVertexBuffer(vertexBuffer, offset: 0, index: 0)
            encoder.drawIndexedPrimitives(type: .triangle, indexCount: heads.indices.count, indexType: .uint32,
                                          indexBuffer: indexBuffer, indexBufferOffset: 0)
        }
        encoder.endEncoding()
    }

    // MARK: Scene timing

    /// Returns the brightness to draw at (1 normally, falling to 0 while
    /// fading out) and the structure's pose (turning during 3D Review).
    private func step(dt: Double) -> (Float, simd_float4x4) {
        sceneTime += dt

        switch phase {
        case .growing:
            let distance = Float(dt) * PipesScene.cellsPerSecond * settings.speed
            scene.advance(distance: distance, pipeCount: settings.pipeCount, jointStyle: settings.jointStyle)
            appendCommitted()

            if sceneTime >= settings.sceneDuration || scene.isFull || outOfRoom {
                reviewed = settings.review3D
                if reviewed {
                    reviewSpin = Bool.random() ? 1 : -1
                    phase = .reviewing(start: sceneTime)
                } else {
                    phase = .fading(start: sceneTime)
                }
            }
            return (1, matrix_identity_float4x4)

        case let .reviewing(start):
            let t = (sceneTime - start) / Self.reviewDuration
            if t >= 1 {
                phase = .fading(start: sceneTime)
                return (1, reviewPose(at: 1))
            }
            return (1, reviewPose(at: Float(t)))

        case let .fading(start):
            let t = (sceneTime - start) / Self.fadeDuration
            if t >= 1 {
                restart()
                return (1, matrix_identity_float4x4)
            }
            return (Float(1 - t), reviewed ? reviewPose(at: 1) : matrix_identity_float4x4)
        }
    }

    /// The structure's pose `t` (0…1) of the way through 3D Review: an eased
    /// 270° turn about the grid's vertical center line, with the camera
    /// backing off early on and a gentle tilt that comes and goes.
    private func reviewPose(at t: Float) -> simd_float4x4 {
        func ease(_ x: Float) -> Float { let x = min(max(x, 0), 1); return x * x * (3 - 2 * x) }
        let turn = ease(t)
        let pivot = SIMD3<Float>(0, 0, -(PipesScene.nearDistance + Float(PipesScene.gridSize.z - 1) / 2))
        let dolly = Self.reviewDolly * ease(t * 4)
        let tilt = Self.reviewTilt * sin(.pi * turn)
        return Self.translation(pivot - SIMD3(0, 0, dolly))
            * simd_float4x4(simd_quatf(angle: tilt, axis: SIMD3(1, 0, 0)))
            * simd_float4x4(simd_quatf(angle: reviewSpin * Self.reviewTurn * turn, axis: SIMD3(0, 1, 0)))
            * Self.translation(-pivot)
    }

    private func restart() {
        scene.reset()
        staticVertexCount = 0
        staticIndexCount = 0
        sceneTime = 0
        phase = .growing
        reviewed = false
        outOfRoom = false
    }

    /// Copies newly finished geometry onto the end of the persistent buffers.
    /// Frames still in flight only read the ranges before the old counts,
    /// so writing past them is safe.
    private func appendCommitted() {
        scene.drainCommitted { mesh in
            guard staticVertexCount + mesh.vertices.count <= Self.maxVertices,
                  staticIndexCount + mesh.indices.count <= Self.maxIndices else {
                outOfRoom = true
                return
            }
            let vertexBase = UInt32(staticVertexCount)
            let vertexPointer = staticVertices.contents().bindMemory(to: PipesVertex.self, capacity: Self.maxVertices)
            mesh.vertices.withUnsafeBufferPointer { source in
                (vertexPointer + staticVertexCount).update(from: source.baseAddress!, count: source.count)
            }
            let indexPointer = staticIndices.contents().bindMemory(to: UInt32.self, capacity: Self.maxIndices)
            for (offset, index) in mesh.indices.enumerated() {
                indexPointer[staticIndexCount + offset] = index + vertexBase
            }
            staticVertexCount += mesh.vertices.count
            staticIndexCount += mesh.indices.count
        }
    }

    // MARK: Matrix helpers

    private static func translation(_ t: SIMD3<Float>) -> simd_float4x4 {
        var m = matrix_identity_float4x4
        m.columns.3 = SIMD4(t, 1)
        return m
    }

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
}
