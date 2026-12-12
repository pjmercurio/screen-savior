import Cocoa
import Metal
import MetalKit
import simd

/// Must match `MazeUniforms` in MazeShaders.metal.
private struct MazeUniforms {
    var viewProjection: simd_float4x4
    var model: simd_float4x4
    var tint: SIMD4<Float>
    var eye: SIMD4<Float>
    var params: SIMD4<Float>
}

/// Walks a random maze in first person: brick (or stone, or hedge)
/// corridors lit by a lamp at the camera, spinning items along the way, and
/// a big smiley in the exit room. Reaching it fades to a fresh maze.
final class MazeRenderer: NSObject, MTKViewDelegate {

    struct Config {
        var wallStyle: MazeSettings.WallStyle
        var speed: Float
        var size: Int
        var showsItems: Bool

        init(_ settings: MazeSettings) {
            wallStyle = settings.wallStyle
            speed = Float(settings.speed)
            size = settings.size
            showsItems = settings.showsItems
        }
    }

    private enum Phase {
        case fadingIn, walking, arrived, fadingOut
    }

    private struct Item {
        enum Kind { case flipper, booster }
        let x: Int, y: Int
        let kind: Kind
        let phase: Float
        /// Seconds since it was picked up, or nil while it's still there.
        var collected: Float?
        var center: SIMD3<Float> { SIMD3(Float(x) + 0.5, 0.5, Float(y) + 0.5) }
    }

    // Step lengths in seconds at 1× speed.
    private static let moveTime: Float = 0.65
    private static let turnTime: Float = 0.5
    private static let approachTime: Float = 1.4
    /// How far into the exit cell the walker goes, toward the smiley.
    private static let approachDistance: Float = 0.3
    private static let fadeTime: Float = 1.0
    private static let arrivedHold: Float = 3.5
    /// Light falloff with distance (higher = darker corridors).
    private static let falloff: Float = 0.16

    private let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private let depthState: MTLDepthStencilState
    private let sampler: MTLSamplerState
    private let config: Config
    private var aspect: Float

    private let wallTexture: MTLTexture
    private let floorTexture: MTLTexture
    private let ceilingTexture: MTLTexture
    private let smileyTexture: MTLTexture
    private let whiteTexture: MTLTexture
    private let sphereMesh: MazeMesh
    private let icosahedronMesh: MazeMesh

    // The current maze.
    private var grid = MazeGrid(width: 2, height: 2)
    private var walker: MazeWalker
    private var wallMesh: MazeMesh?
    private var floorMesh: MazeMesh?
    private var ceilingMesh: MazeMesh?
    private var items: [Item] = []

    // Walking.
    private var steps: [MazeWalker.Step] = []
    private var progress: Float = 0
    private var phase = Phase.fadingIn
    private var phaseTime: Float = 0
    private var time: Float = 0
    private var roll: Float = 0
    private var rollTarget: Float = 0
    private var boostTime: Float = 0
    private var boost: Float = 1
    private var eye = SIMD3<Float>(0.5, 0.5, 0.5)
    private var yaw: Float = 0
    private var lastTime: CFTimeInterval?

    init?(device: MTLDevice, colorPixelFormat: MTLPixelFormat, sampleCount: Int, aspect: Float, config: Config) {
        self.device = device
        self.config = config
        self.aspect = aspect
        walker = MazeWalker(grid: grid)
        guard let queue = device.makeCommandQueue(),
              let library = device.makeDefaultLibrary(),
              let vertexFunction = library.makeFunction(name: "mazeVertex"),
              let fragmentFunction = library.makeFunction(name: "mazeFragment") else {
            NSLog("Maze: could not load Metal shaders")
            return nil
        }
        commandQueue = queue

        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = vertexFunction
        descriptor.fragmentFunction = fragmentFunction
        descriptor.vertexDescriptor = MazeVertex.descriptor
        descriptor.colorAttachments[0].pixelFormat = colorPixelFormat
        descriptor.depthAttachmentPixelFormat = .depth32Float
        descriptor.rasterSampleCount = sampleCount
        guard let pipeline = try? device.makeRenderPipelineState(descriptor: descriptor) else { return nil }
        self.pipeline = pipeline

        let depth = MTLDepthStencilDescriptor()
        depth.depthCompareFunction = .less
        depth.isDepthWriteEnabled = true
        guard let depthState = device.makeDepthStencilState(descriptor: depth) else { return nil }
        self.depthState = depthState

        let samplerDescriptor = MTLSamplerDescriptor()
        samplerDescriptor.minFilter = .linear
        samplerDescriptor.magFilter = .linear
        samplerDescriptor.mipFilter = .linear
        samplerDescriptor.sAddressMode = .repeat
        samplerDescriptor.tAddressMode = .repeat
        samplerDescriptor.maxAnisotropy = 8
        guard let sampler = device.makeSamplerState(descriptor: samplerDescriptor) else { return nil }
        self.sampler = sampler

        func texture(_ image: CGImage?) -> MTLTexture? {
            image.flatMap { Self.makeTexture($0, device: device, queue: queue) }
        }
        guard let wall = texture(MazeArt.wall(config.wallStyle)), let floor = texture(MazeArt.floor()),
              let ceiling = texture(MazeArt.ceiling()), let smiley = texture(MazeArt.smiley()),
              let white = texture(MazeArt.white()),
              let sphere = MazeMesh(device: device, vertices: MazeGeometry.sphere()),
              let icosahedron = MazeMesh(device: device, vertices: MazeGeometry.icosahedron()) else { return nil }
        wallTexture = wall
        floorTexture = floor
        ceilingTexture = ceiling
        smileyTexture = smiley
        whiteTexture = white
        sphereMesh = sphere
        icosahedronMesh = icosahedron

        super.init()
        newMaze()
    }

    // MARK: Maze

    private func newMaze() {
        grid = MazeGrid(width: config.size, height: config.size)
        walker = MazeWalker(grid: grid)
        wallMesh = MazeMesh(device: device, vertices: MazeGeometry.walls(grid))
        floorMesh = MazeMesh(device: device, vertices: MazeGeometry.plane(width: grid.width, height: grid.height, y: 0))
        ceilingMesh = MazeMesh(device: device, vertices: MazeGeometry.plane(width: grid.width, height: grid.height, y: 1))

        items = []
        if config.showsItems {
            let count = max(2, grid.width * grid.height / 14)
            var cells = Set<Int>()
            while cells.count < min(count, grid.width * grid.height - 2) {
                let cell = Int.random(in: 1..<(grid.width * grid.height - 1))   // not the start or the exit
                cells.insert(cell)
            }
            items = cells.enumerated().map { i, cell in
                Item(x: cell % grid.width, y: cell / grid.width, kind: i % 2 == 0 ? .flipper : .booster,
                     phase: Float.random(in: 0..<(2 * .pi)), collected: nil)
            }
        }

        steps = []
        progress = 0
        phase = .fadingIn
        phaseTime = 0
        roll = 0
        rollTarget = 0
        boostTime = 0
        boost = 1
        updateCamera()
    }

    // MARK: Simulation

    private func step(dt: Float) {
        time += dt
        phaseTime += dt
        boostTime = max(0, boostTime - dt)
        boost += ((boostTime > 0 ? 2.2 : 1) - boost) * min(1, dt * 3)
        roll += (rollTarget - roll) * min(1, dt * 2.5)

        switch phase {
        case .fadingIn:
            if phaseTime > Self.fadeTime { phase = .walking; phaseTime = 0 }
            walk(dt: dt)
        case .walking:
            walk(dt: dt)
        case .arrived:
            if phaseTime > Self.arrivedHold { phase = .fadingOut; phaseTime = 0 }
        case .fadingOut:
            if phaseTime > Self.fadeTime { newMaze() }
        }

        updateCamera()
        collectItems(dt: dt)
    }

    private func walk(dt: Float) {
        var remaining = dt * config.speed * boost
        while remaining > 0 {
            if steps.isEmpty { steps = walker.plan(in: grid) }
            let current = steps[0]
            let duration: Float
            switch current {
            case .move: duration = Self.moveTime
            case .turn: duration = Self.turnTime
            case .approach: duration = Self.approachTime
            }
            let needed = (1 - progress) * duration
            if remaining < needed {
                progress += remaining / duration
                return
            }
            remaining -= needed
            if current == .approach {
                progress = 1
                phase = .arrived
                phaseTime = 0
                return
            }
            walker.complete(current)
            steps.removeFirst()
            progress = 0
        }
    }

    private func updateCamera() {
        var position = SIMD3(Float(walker.x) + 0.5, 0.5, Float(walker.y) + 0.5)
        var heading = Float(walker.facing.rawValue) * .pi / 2
        if let current = steps.first {
            switch current {
            case .move:
                position += forward(heading) * progress
            case .turn(let quarter):
                heading += Float(quarter) * .pi / 2 * smoothstep(progress)
            case .approach:
                let eased = 1 - (1 - progress) * (1 - progress)
                position += forward(heading) * Self.approachDistance * eased
            }
        }
        eye = position
        yaw = heading
    }

    private func collectItems(dt: Float) {
        for i in items.indices {
            if let age = items[i].collected {
                items[i].collected = age + dt
                continue
            }
            let d = items[i].center - eye
            guard simd_length(SIMD2(d.x, d.z)) < 0.3 else { continue }
            items[i].collected = 0
            switch items[i].kind {
            case .flipper: rollTarget = rollTarget == 0 ? .pi : 0
            case .booster: boostTime = 5
            }
        }
    }

    private func forward(_ heading: Float) -> SIMD3<Float> {
        SIMD3(sin(heading), 0, -cos(heading))
    }

    private var brightness: Float {
        switch phase {
        case .fadingIn: return smoothstep(min(1, phaseTime / Self.fadeTime))
        case .walking, .arrived: return 1
        case .fadingOut: return 1 - smoothstep(min(1, phaseTime / Self.fadeTime))
        }
    }

    // MARK: Drawing

    private func encode(_ encoder: MTLRenderCommandEncoder) {
        let look = forward(yaw)
        let right = simd_cross(look, SIMD3(0, 1, 0))
        let up = SIMD3<Float>(0, 1, 0) * cos(roll) + right * sin(roll)
        let viewProjection = MazeMath.perspective(fovY: 65 * .pi / 180, aspect: aspect, near: 0.02, far: 60)
            * MazeMath.lookAt(eye: eye, center: eye + look, up: up)
        let eyeAndFade = SIMD4(eye, brightness)

        encoder.setRenderPipelineState(pipeline)
        encoder.setDepthStencilState(depthState)
        encoder.setCullMode(.none)
        encoder.setFragmentSamplerState(sampler, index: 0)

        func draw(_ mesh: MazeMesh?, _ texture: MTLTexture, model: simd_float4x4 = matrix_identity_float4x4,
                  tint: SIMD3<Float> = SIMD3(1, 1, 1), emissive: Float = 0) {
            guard let mesh else { return }
            var uniforms = MazeUniforms(viewProjection: viewProjection, model: model, tint: SIMD4(tint, 1),
                                        eye: eyeAndFade, params: SIMD4(emissive, Self.falloff, 0, 0))
            encoder.setVertexBuffer(mesh.buffer, offset: 0, index: 0)
            encoder.setVertexBytes(&uniforms, length: MemoryLayout<MazeUniforms>.stride, index: 1)
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<MazeUniforms>.stride, index: 1)
            encoder.setFragmentTexture(texture, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: mesh.count)
        }

        draw(wallMesh, wallTexture)
        draw(floorMesh, floorTexture)
        draw(ceilingMesh, ceilingTexture)

        for item in items {
            var size: Float = 1
            if let age = item.collected {
                size = 1 - min(1, age / 0.35)
                guard size > 0 else { continue }
            }
            let bob = SIMD3<Float>(0, 0.04 * sin(time * 2 + item.phase), 0)
            let place = MazeMath.translation(item.center + bob)
            switch item.kind {
            case .flipper:
                let spin = MazeMath.rotation(time * 1.4 + item.phase, axis: SIMD3(0, 1, 0))
                    * MazeMath.rotation(time * 0.9, axis: SIMD3(1, 0, 0.3))
                draw(icosahedronMesh, whiteTexture, model: place * spin * MazeMath.scale(0.15 * size),
                     tint: SIMD3(0.9, 0.35, 1.0), emissive: 0.25)
            case .booster:
                let pulse = 1 + 0.08 * sin(time * 5 + item.phase)
                draw(sphereMesh, whiteTexture, model: place * MazeMath.scale(0.11 * size * pulse),
                     tint: SIMD3(0.35, 0.95, 1.0), emissive: 0.85)
            }
        }

        // The smiley in the exit room: it turns to watch you, swaying side to
        // side and bobbing. (Its face is around −z in its own space.)
        let exit = SIMD3(Float(walker.exit.x) + 0.5, 0.5, Float(walker.exit.y) + 0.5)
        let toEye = eye - exit
        let facing = atan2(-toEye.x, -toEye.z)
        let smiley = MazeMath.translation(exit + SIMD3(0, 0.03 * sin(time * 1.7), 0))
            * MazeMath.rotation(facing + 0.6 * sin(time * 1.3), axis: SIMD3(0, 1, 0))
            * MazeMath.rotation(0.15 * sin(time * 0.8), axis: SIMD3(0, 0, 1))
            * MazeMath.scale(0.27)
        draw(sphereMesh, smileyTexture, model: smiley, emissive: 0.35)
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

        guard let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
              let commands = commandQueue.makeCommandBuffer(),
              let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
        encode(encoder)
        encoder.endEncoding()
        commands.present(drawable)
        commands.commit()
    }

    #if DEBUG
    /// Runs the walk for `seconds`, then draws one frame offscreen (for
    /// checking the look without a display). Needs a sample count of 1.
    func snapshot(width: Int, height: Int, seconds: Float) -> CGImage? {
        aspect = Float(width) / Float(height)
        for _ in 0..<Int(seconds * 60) { step(dt: 1.0 / 60) }

        let colorDescriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width,
                                                                       height: height, mipmapped: false)
        colorDescriptor.usage = [.renderTarget, .shaderRead]
        colorDescriptor.storageMode = .managed
        let depthDescriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: width,
                                                                       height: height, mipmapped: false)
        depthDescriptor.usage = .renderTarget
        depthDescriptor.storageMode = .private
        guard let color = device.makeTexture(descriptor: colorDescriptor),
              let depth = device.makeTexture(descriptor: depthDescriptor),
              let commands = commandQueue.makeCommandBuffer() else { return nil }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = color
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        pass.colorAttachments[0].storeAction = .store
        pass.depthAttachment.texture = depth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.clearDepth = 1
        pass.depthAttachment.storeAction = .dontCare
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        encode(encoder)
        encoder.endEncoding()
        if let blit = commands.makeBlitCommandEncoder() {
            blit.synchronize(resource: color)
            blit.endEncoding()
        }
        commands.commit()
        commands.waitUntilCompleted()

        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        color.getBytes(&bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue
                                                | CGBitmapInfo.byteOrder32Little.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    /// Debug: where the walk stands (for checking it reaches the exit).
    var debugState: String { "phase \(phase) at (\(walker.x), \(walker.y)) exit \(walker.exit)" }
    #endif

    // MARK: Textures

    private static func makeTexture(_ image: CGImage, device: MTLDevice, queue: MTLCommandQueue) -> MTLTexture? {
        let width = image.width, height = image.height
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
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
        return texture
    }
}

private func smoothstep(_ t: Float) -> Float {
    let x = max(0, min(1, t))
    return x * x * (3 - 2 * x)
}
