import Cocoa
import Metal
import MetalKit
import simd

private struct LatticeUniforms {
    var modelViewMatrix: simd_float4x4
    var projectionMatrix: simd_float4x4
    var normalMatrix: simd_float3x3
    var fogColor: SIMD4<Float>
    var fogStart: Float
    var fogEnd: Float
    var fogEnabled: Int32
    var textureMode: Int32
    var lightingEnabled: Int32
    var alphaOnly: Int32
}

private enum LatticeBlendMode {
    case opaque, additive, alpha
}

private struct LatticeTextureConfig {
    let textureMode: Int32
    let lighting: Bool
    let alphaOnly: Bool
    let blend: LatticeBlendMode
    let depthTest: Bool
}

private func textureConfig(for mode: Int) -> LatticeTextureConfig {
    switch mode {
    case 1: return LatticeTextureConfig(textureMode: 1, lighting: true, alphaOnly: false, blend: .opaque, depthTest: true)   // ind
    case 2: return LatticeTextureConfig(textureMode: 2, lighting: true, alphaOnly: false, blend: .additive, depthTest: false) // crystal
    case 3: return LatticeTextureConfig(textureMode: 2, lighting: false, alphaOnly: false, blend: .opaque, depthTest: true)  // chrome
    case 4: return LatticeTextureConfig(textureMode: 2, lighting: false, alphaOnly: false, blend: .opaque, depthTest: true)  // brass
    case 5: return LatticeTextureConfig(textureMode: 2, lighting: true, alphaOnly: false, blend: .opaque, depthTest: true)   // shiny
    case 6: return LatticeTextureConfig(textureMode: 2, lighting: false, alphaOnly: true, blend: .additive, depthTest: false) // ghostly
    case 7: return LatticeTextureConfig(textureMode: 3, lighting: true, alphaOnly: true, blend: .alpha, depthTest: true)     // circuit
    case 8: return LatticeTextureConfig(textureMode: 3, lighting: true, alphaOnly: false, blend: .opaque, depthTest: true)   // dough
    default: return LatticeTextureConfig(textureMode: 0, lighting: true, alphaOnly: false, blend: .opaque, depthTest: true) // none
    }
}

/// Renders the Lattice scene: an infinite (wrapping, 12x12x12 repeating)
/// grid of torus-cluster cells, flown through by a camera with a genuine
/// navigation AI — it flies straight through cells and, at cell borders,
/// randomly decides (based on Path Randomness) whether to keep going or
/// pick a new direction from a small connectivity graph, smoothly
/// steering via quaternions rather than snapping.
final class LatticeRenderer: NSObject, MTKViewDelegate {

    private let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private let pipelineOpaque: MTLRenderPipelineState
    private let pipelineAdditive: MTLRenderPipelineState
    private let pipelineAlpha: MTLRenderPipelineState
    private let depthStateOn: MTLDepthStencilState
    private let depthStateOff: MTLDepthStencilState
    private let sampler: MTLSamplerState

    private let settings = LatticeSettings.shared
    private let config: LatticeTextureConfig

    private var arrayTexture: MTLTexture?
    private var singleTexture: MTLTexture?

    private struct VariantBuffers {
        let vertexBuffer: MTLBuffer
        let indexBuffer: MTLBuffer
        let indexCount: Int
    }
    private var variantBuffers: [VariantBuffers] = []

    private let latSize = 12
    private var lattice: [[[Int]]] = []

    private var camera: LatticeCamera!
    private var lastFrameTime: CFTimeInterval?

    // Camera navigation state — mirrors the original's static locals in
    // draw() and the persistent path/border state from initSaver.
    private var oldPosition = SIMD3<Float>(0, 0, 0)
    private var oldDirection = SIMD3<Float>(0, 0, -1)
    private var oldAngularVelocity = SIMD3<Float>(0, 0, 0)
    private var flyMode = 1
    private var flyModeChangeTimer: Float = 20
    private var pathSegmentIndex = 0
    private var whereAlongSegment: Float = 0
    private var rollVelocity: Float = 0
    private var rollAcceleration: Float = 0
    private var rollChangeTimer: Float = Float.random(in: 2...12)
    private var orientationQuat = LatticeQuat()

    private var path: [[Float]] = Array(repeating: [0, 0, 0, 0, 0, 0], count: 7)
    private var segments = 1
    private var globalXYZ = SIMD3<Int>(0, 0, 0)
    private var lastBorder = 0

    init?(device: MTLDevice) {
        self.device = device
        self.config = textureConfig(for: settings.texture)
        guard let queue = device.makeCommandQueue() else { return nil }
        self.commandQueue = queue

        guard let library = device.makeDefaultLibrary(),
              let vertexFn = library.makeFunction(name: "latticeVertex"),
              let fragmentFn = library.makeFunction(name: "latticeFragment") else {
            NSLog("Lattice: missing shader functions")
            return nil
        }

        let vertexDescriptor = MTLVertexDescriptor()
        vertexDescriptor.attributes[0].format = .float3 // position
        vertexDescriptor.attributes[0].offset = 0
        vertexDescriptor.attributes[0].bufferIndex = 0
        vertexDescriptor.attributes[1].format = .float3 // normal
        vertexDescriptor.attributes[1].offset = MemoryLayout<Float>.stride * 3
        vertexDescriptor.attributes[1].bufferIndex = 0
        vertexDescriptor.attributes[2].format = .float2 // uv
        vertexDescriptor.attributes[2].offset = MemoryLayout<Float>.stride * 6
        vertexDescriptor.attributes[2].bufferIndex = 0
        vertexDescriptor.attributes[3].format = .float3 // color
        vertexDescriptor.attributes[3].offset = MemoryLayout<Float>.stride * 8
        vertexDescriptor.attributes[3].bufferIndex = 0
        vertexDescriptor.attributes[4].format = .float // texLayer
        vertexDescriptor.attributes[4].offset = MemoryLayout<Float>.stride * 11
        vertexDescriptor.attributes[4].bufferIndex = 0
        vertexDescriptor.layouts[0].stride = MemoryLayout<LatticeVertex>.stride

        func makePipeline(blend: LatticeBlendMode) -> MTLRenderPipelineState? {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = vertexFn
            descriptor.fragmentFunction = fragmentFn
            descriptor.vertexDescriptor = vertexDescriptor
            descriptor.depthAttachmentPixelFormat = .depth32Float
            let attachment = descriptor.colorAttachments[0]!
            attachment.pixelFormat = .bgra8Unorm
            switch blend {
            case .opaque:
                attachment.isBlendingEnabled = false
            case .additive:
                attachment.isBlendingEnabled = true
                attachment.rgbBlendOperation = .add
                attachment.alphaBlendOperation = .add
                attachment.sourceRGBBlendFactor = .sourceAlpha
                attachment.sourceAlphaBlendFactor = .sourceAlpha
                attachment.destinationRGBBlendFactor = .one
                attachment.destinationAlphaBlendFactor = .one
            case .alpha:
                attachment.isBlendingEnabled = true
                attachment.rgbBlendOperation = .add
                attachment.alphaBlendOperation = .add
                attachment.sourceRGBBlendFactor = .sourceAlpha
                attachment.sourceAlphaBlendFactor = .sourceAlpha
                attachment.destinationRGBBlendFactor = .oneMinusSourceAlpha
                attachment.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            }
            return try? device.makeRenderPipelineState(descriptor: descriptor)
        }

        guard let opaquePipeline = makePipeline(blend: .opaque),
              let additivePipeline = makePipeline(blend: .additive),
              let alphaPipeline = makePipeline(blend: .alpha) else {
            NSLog("Lattice: failed to build pipeline states")
            return nil
        }
        pipelineOpaque = opaquePipeline
        pipelineAdditive = additivePipeline
        pipelineAlpha = alphaPipeline

        let depthOnDescriptor = MTLDepthStencilDescriptor()
        depthOnDescriptor.depthCompareFunction = .less
        depthOnDescriptor.isDepthWriteEnabled = true
        guard let depthOn = device.makeDepthStencilState(descriptor: depthOnDescriptor) else { return nil }
        depthStateOn = depthOn

        let depthOffDescriptor = MTLDepthStencilDescriptor()
        depthOffDescriptor.depthCompareFunction = .always
        depthOffDescriptor.isDepthWriteEnabled = false
        guard let depthOff = device.makeDepthStencilState(descriptor: depthOffDescriptor) else { return nil }
        depthStateOff = depthOff

        let samplerDescriptor = MTLSamplerDescriptor()
        samplerDescriptor.minFilter = .linear
        samplerDescriptor.magFilter = .linear
        samplerDescriptor.mipFilter = .linear
        samplerDescriptor.sAddressMode = .repeat
        samplerDescriptor.tAddressMode = .repeat
        guard let samplerState = device.makeSamplerState(descriptor: samplerDescriptor) else { return nil }
        sampler = samplerState

        super.init()

        loadTextures()
        buildVariants()
        populateLattice()
        setUpInitialPath()
    }

    // MARK: MTKViewDelegate

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) { }

    func draw(in view: MTKView) {
        guard let drawable = view.currentDrawable,
              let renderPassDescriptor = view.currentRenderPassDescriptor,
              let commandBuffer = commandQueue.makeCommandBuffer(),
              let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: renderPassDescriptor) else {
            return
        }

        let now = CACurrentMediaTime()
        let dt = Float(lastFrameTime.map { min(now - $0, 0.1) } ?? (1.0 / 60.0))
        lastFrameTime = now

        let aspect = Float(view.drawableSize.width / max(view.drawableSize.height, 1))
        let (position, viewMatrix, rotationMatrix) = stepCamera(dt: dt)

        let fovDegrees = Float(settings.fov)
        let halfFov = fovDegrees * 0.5 * .pi / 180
        let xScale = cos(halfFov) / sin(halfFov)
        let yScale = xScale * aspect
        let near: Float = 0.05
        let far = Float(settings.depth)
        let zRange = far - near
        let projection = simd_float4x4(columns: (
            SIMD4<Float>(xScale, 0, 0, 0),
            SIMD4<Float>(0, yScale, 0, 0),
            SIMD4<Float>(0, 0, -far / zRange, -1),
            SIMD4<Float>(0, 0, -far * near / zRange, 0)
        ))

        if camera == nil {
            camera = LatticeCamera(xScale: xScale, yScale: yScale, farPlane: far)
        }

        let normalMatrix = simd_float3x3(
            SIMD3<Float>(rotationMatrix.columns.0.x, rotationMatrix.columns.0.y, rotationMatrix.columns.0.z),
            SIMD3<Float>(rotationMatrix.columns.1.x, rotationMatrix.columns.1.y, rotationMatrix.columns.1.z),
            SIMD3<Float>(rotationMatrix.columns.2.x, rotationMatrix.columns.2.y, rotationMatrix.columns.2.z)
        )

        var uniforms = LatticeUniforms(
            modelViewMatrix: simd_float4x4(1), // set per-cell below
            projectionMatrix: projection,
            normalMatrix: normalMatrix,
            fogColor: SIMD4<Float>(0, 0, 0, 1),
            fogStart: far * 0.3,
            fogEnd: far - 0.1,
            fogEnabled: settings.fog ? 1 : 0,
            textureMode: config.textureMode,
            lightingEnabled: config.lighting ? 1 : 0,
            alphaOnly: config.alphaOnly ? 1 : 0
        )

        encoder.setDepthStencilState(config.depthTest ? depthStateOn : depthStateOff)
        encoder.setCullMode(.none) // safest given the port's triangle winding isn't independently verified
        encoder.setFragmentSamplerState(sampler, index: 0)

        switch config.blend {
        case .opaque: encoder.setRenderPipelineState(pipelineOpaque)
        case .additive: encoder.setRenderPipelineState(pipelineAdditive)
        case .alpha: encoder.setRenderPipelineState(pipelineAlpha)
        }

        if let arrayTexture { encoder.setFragmentTexture(arrayTexture, index: 0) }
        if let singleTexture { encoder.setFragmentTexture(singleTexture, index: 1) }

        let drawDepth = Int(settings.depth) + 2
        for i in (globalXYZ.x - drawDepth)...(globalXYZ.x + drawDepth) {
            for j in (globalXYZ.y - drawDepth)...(globalXYZ.y + drawDepth) {
                for k in (globalXYZ.z - drawDepth)...(globalXYZ.z + drawDepth) {
                    let cellOffset = SIMD3<Float>(Float(i), Float(j), Float(k)) - position
                    let culledPos = normalMatrix * cellOffset
                    guard camera.inViewVolume(culledPos, radius: 0.9) else { continue }

                    let variantIndex = lattice[mod(i, latSize)][mod(j, latSize)][mod(k, latSize)]
                    let buffers = variantBuffers[variantIndex]
                    guard buffers.indexCount > 0 else { continue }

                    let cellModel = latticeTranslationMatrix(SIMD3<Float>(Float(i), Float(j), Float(k)))
                    uniforms.modelViewMatrix = viewMatrix * cellModel
                    encoder.setVertexBuffer(buffers.vertexBuffer, offset: 0, index: 0)
                    encoder.setVertexBytes(&uniforms, length: MemoryLayout<LatticeUniforms>.stride, index: 1)
                    encoder.setFragmentBytes(&uniforms, length: MemoryLayout<LatticeUniforms>.stride, index: 1)
                    encoder.drawIndexedPrimitives(type: .triangle, indexCount: buffers.indexCount,
                                                   indexType: .uint32, indexBuffer: buffers.indexBuffer, indexBufferOffset: 0)
                }
            }
        }

        encoder.endEncoding()
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }

    // MARK: Camera navigation (ported from Lattice.cpp draw() + reconfigure())

    private func interpolate(_ a: Float, _ b: Float, _ c: Float, _ d: Float, _ t: Float) -> Float {
        let q = 2 * (a - c) + b + d
        let r = 3 * (c - a) - 2 * b - d
        return t * t * t * q + t * t * r + t * b + a
    }

    private func stepCamera(dt: Float) -> (position: SIMD3<Float>, viewMatrix: simd_float4x4, rotationMatrix: simd_float4x4) {
        whereAlongSegment += Float(settings.speed) * 0.05 * dt
        if whereAlongSegment >= 1.0 {
            whereAlongSegment -= 1.0
            pathSegmentIndex += 1
        }
        if pathSegmentIndex >= segments {
            pathSegmentIndex = 0
            reconfigure()
        }

        let xyz = SIMD3<Float>(
            interpolate(path[pathSegmentIndex][0], path[pathSegmentIndex][3], path[pathSegmentIndex + 1][0], path[pathSegmentIndex + 1][3], whereAlongSegment),
            interpolate(path[pathSegmentIndex][1], path[pathSegmentIndex][4], path[pathSegmentIndex + 1][1], path[pathSegmentIndex + 1][4], whereAlongSegment),
            interpolate(path[pathSegmentIndex][2], path[pathSegmentIndex][5], path[pathSegmentIndex + 1][2], path[pathSegmentIndex + 1][5], whereAlongSegment)
        )

        var direction = xyz - oldPosition
        normalizeInPlace(&direction)
        var angularVelocity = cross(direction, oldDirection)
        let dotProduct = min(max(dot(oldDirection, direction), -1), 1)
        var angle = acos(dotProduct)
        let maxSpin = 0.25 * Float(settings.speed) * dt
        angle = min(max(angle, -maxSpin), maxSpin)
        angularVelocity *= angle

        var deltaAngVel = angularVelocity - oldAngularVelocity
        let distance = length(deltaAngVel)
        let rotationInertia = 0.007 * Float(settings.speed) * dt
        if distance > rotationInertia {
            deltaAngVel *= (rotationInertia / distance)
            angularVelocity = oldAngularVelocity + deltaAngVel
        }

        flyModeChangeTimer -= dt
        if flyModeChangeTimer <= 1.0 {
            angularVelocity *= max(flyModeChangeTimer, 0)
        }
        if flyModeChangeTimer <= 0.0 {
            flyMode = Int.random(in: 0..<4)
            flyModeChangeTimer = Float.random(in: 0...max(150 - Float(settings.speed), 1)) + 5.0
        }

        var tempVec = angularVelocity
        let turnAngle = normalizeInPlace(&tempVec)
        let newQuat = LatticeQuat(angle: turnAngle, axisX: tempVec.x, axisY: tempVec.y, axisZ: tempVec.z)
        if flyMode != 0 {
            orientationQuat.preMult(newQuat)
        } else {
            orientationQuat.postMult(newQuat)
        }

        // Roll
        rollChangeTimer -= dt
        if rollChangeTimer <= 0 {
            rollAcceleration = Float.random(in: 0...max(0.02 * Float(settings.speed), 0.001)) - (0.01 * Float(settings.speed))
            rollChangeTimer = Float.random(in: 0...10) + 2
        }
        rollVelocity += rollAcceleration * dt
        if rollVelocity > 0.04 * Float(settings.speed) && rollAcceleration > 0 { rollAcceleration = 0 }
        if rollVelocity < -0.04 * Float(settings.speed) && rollAcceleration < 0 { rollAcceleration = 0 }
        let rollQuat = LatticeQuat(angle: rollVelocity * dt, axisX: oldDirection.x, axisY: oldDirection.y, axisZ: oldDirection.z)
        orientationQuat.preMult(rollQuat)

        let rotationMatrix = orientationQuat.toMatrix()

        oldPosition = xyz
        oldDirection = -SIMD3<Float>(rotationMatrix.columns.0.z, rotationMatrix.columns.1.z, rotationMatrix.columns.2.z)
        oldAngularVelocity = angularVelocity

        let viewMatrix = rotationMatrix * latticeTranslationMatrix(-xyz)
        return (xyz, viewMatrix, rotationMatrix)
    }

    /// Ports reconfigure(): when the camera reaches a lattice cell
    /// border, decides (per Path Randomness) whether to keep flying
    /// straight or pick a new direction from the border-transition graph.
    private func reconfigure() {
        path[0] = path[segments]

        var positive: Bool
        if lastBorder < 6 {
            if path[0][3] + path[0][4] + path[0][5] > 0 {
                positive = true
                globalXYZ[lastBorder / 2] += 1
            } else {
                positive = false
                globalXYZ[lastBorder / 2] -= 1
            }
        } else {
            if path[0][3] > 0 {
                positive = true
                globalXYZ[0] += 1
            } else {
                positive = false
                globalXYZ[0] -= 1
            }
            globalXYZ[1] += path[0][4] > 0 ? 1 : -1
            globalXYZ[2] += path[0][5] > 0 ? 1 : -1
        }

        let range = max(11 - settings.pathRandomness, 1)
        let changeDirection = Int.random(in: 0..<range) == 0

        if changeDirection {
            var lookupBorder = lastBorder
            if !positive { lookupBorder += 10 }
            var newBorder = LatticeGeometry.transitions[lookupBorder][Int.random(in: 0..<6)]
            var newPositive = false
            if newBorder < 10 {
                newPositive = true
            } else {
                newBorder -= 10
            }
            path[1] = LatticeGeometry.borderPoints[newBorder]
            if !newPositive {
                if newBorder < 6 {
                    path[1][newBorder / 2] *= -1
                } else {
                    for i in 0..<3 { path[1][i] *= -1 }
                }
                for i in 3..<6 { path[1][i] *= -1 }
            }
            for i in 0..<3 { path[1][i] += Float(globalXYZ[i]) }
            lastBorder = newBorder
            segments = 1
        } else {
            let newBorder = lastBorder
            path[1] = LatticeGeometry.borderPoints[newBorder]
            let axisIndex = newBorder / 2
            if !positive {
                if newBorder < 6 {
                    path[1][axisIndex] *= -1
                } else {
                    path[1][0] *= -1; path[1][1] *= -1; path[1][2] *= -1
                }
                path[1][3] *= -1; path[1][4] *= -1; path[1][5] *= -1
            }
            for j in 0..<3 {
                path[1][j] += Float(globalXYZ[j])
                if newBorder < 6 && j != 1 {
                    path[1][j] += Float.random(in: 0...0.15) - 0.075
                }
            }
            if newBorder >= 6 {
                path[1][0] += Float.random(in: 0...0.1) - 0.05
            }
            segments = 1
        }
    }

    private func setUpInitialPath() {
        globalXYZ = SIMD3<Int>(0, 0, 0)
        path[0] = [0, 0, 0, 0, 0, 0]

        let j = Int.random(in: 0..<12)
        let k = j % 6
        path[1] = LatticeGeometry.borderPoints[k]
        if j > 5 {
            let axis = k / 2
            path[1][axis] *= -1
            path[1][axis + 3] *= -1
        }
        lastBorder = k
        segments = 1
    }

    // MARK: Setup

    private func mod(_ x: Int, _ m: Int) -> Int {
        let r = x % m
        return r < 0 ? r + m : r
    }

    private func populateLattice() {
        lattice = (0..<latSize).map { _ in
            (0..<latSize).map { _ in
                (0..<latSize).map { _ in Int.random(in: 0..<LatticeGeometry.numVariants) }
            }
        }
    }

    private func buildVariants() {
        let variants = LatticeGeometry.makeVariants(settings: settings)
        variantBuffers = variants.map { variant in
            if variant.vertices.isEmpty {
                let dummy = device.makeBuffer(length: MemoryLayout<LatticeVertex>.stride, options: [])!
                return VariantBuffers(vertexBuffer: dummy, indexBuffer: dummy, indexCount: 0)
            }
            let vb = device.makeBuffer(bytes: variant.vertices, length: variant.vertices.count * MemoryLayout<LatticeVertex>.stride, options: [])!
            let ib = device.makeBuffer(bytes: variant.indices, length: variant.indices.count * MemoryLayout<UInt32>.stride, options: [])!
            return VariantBuffers(vertexBuffer: vb, indexBuffer: ib, indexCount: variant.indices.count)
        }
    }

    private func loadTextures() {
        switch settings.texture {
        case 1: arrayTexture = makeArrayTexture(names: ["indtex1", "indtex2"])
        case 2: singleTexture = loadTexture(named: "crystex")
        case 3: singleTexture = loadTexture(named: "chrometex")
        case 4: singleTexture = loadTexture(named: "brasstex")
        case 5: singleTexture = loadTexture(named: "shinytex")
        case 6: singleTexture = loadTexture(named: "ghostlytex")
        case 7: singleTexture = loadTexture(named: "circuittex")
        case 8: singleTexture = loadTexture(named: "doughtex")
        default: break // 0 = no texture
        }
    }

    private func loadTexture(named name: String) -> MTLTexture? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "png") else {
            NSLog("Lattice: missing texture resource \(name).png")
            return nil
        }
        let loader = MTKTextureLoader(device: device)
        do {
            return try loader.newTexture(URL: url, options: [.generateMipmaps: true, .SRGB: false])
        } catch {
            NSLog("Lattice: failed to load texture \(name).png: \(error)")
            return nil
        }
    }

    private func makeArrayTexture(names: [String]) -> MTLTexture? {
        let loader = MTKTextureLoader(device: device)
        var layers: [MTLTexture] = []
        for name in names {
            guard let url = Bundle.main.url(forResource: name, withExtension: "png"),
                  let tex = try? loader.newTexture(URL: url, options: [.SRGB: false, .textureStorageMode: NSNumber(value: MTLStorageMode.shared.rawValue)]) else {
                NSLog("Lattice: missing/failed texture resource \(name).png")
                return nil
            }
            layers.append(tex)
        }
        guard let first = layers.first else { return nil }

        let descriptor = MTLTextureDescriptor()
        descriptor.textureType = .type2DArray
        descriptor.pixelFormat = first.pixelFormat
        descriptor.width = first.width
        descriptor.height = first.height
        descriptor.arrayLength = layers.count
        descriptor.usage = [.shaderRead]
        guard let arrayTex = device.makeTexture(descriptor: descriptor) else { return nil }

        let bytesPerPixel = 4
        let bytesPerRow = first.width * bytesPerPixel
        var buffer = [UInt8](repeating: 0, count: bytesPerRow * first.height)
        for (slice, layer) in layers.enumerated() {
            layer.getBytes(&buffer, bytesPerRow: bytesPerRow,
                            from: MTLRegionMake2D(0, 0, layer.width, layer.height), mipmapLevel: 0)
            arrayTex.replace(region: MTLRegionMake2D(0, 0, arrayTex.width, arrayTex.height),
                              mipmapLevel: 0, slice: slice, withBytes: buffer,
                              bytesPerRow: bytesPerRow, bytesPerImage: bytesPerRow * arrayTex.height)
        }
        return arrayTex
    }
}

private func latticeTranslationMatrix(_ t: SIMD3<Float>) -> simd_float4x4 {
    simd_float4x4(columns: (
        SIMD4<Float>(1, 0, 0, 0),
        SIMD4<Float>(0, 1, 0, 0),
        SIMD4<Float>(0, 0, 1, 0),
        SIMD4<Float>(t.x, t.y, t.z, 1)
    ))
}
