import Cocoa
import Metal
import MetalKit
import simd

/// Must match `WaterTankUniforms` in WaterTankShaders.metal.
private struct WaterTankUniforms {
    var size: SIMD2<Float>
    var pt: Float
    var time: Float
    var surfaceY: Float
    var agitation: Float
    var streamX: Float
    var streamTop: Float
    var streamBottom: Float
    var streamWidth: Float
    var impact: Float
    var tint: Float
    var caustics: Float
    var spoutWidth: Float = 0     // pixels: how wide the water leaves the notch (0 = no notch)
    var spoutY: Float = 0         // pixels: the notch's bottom edge
    var pad2: Float = 0
}

/// Renders Water Tank: the screenshot seen through the water filling the
/// screen, the falling stream, the bubbles it churns up, and the fish.
///
/// The show: a stream starts pouring from the top of the screen and falls
/// to the bottom; the water level rises steadily while it pours; once full
/// the stream stops and the water settles. Fish swim in
/// one after another once there's enough water for them. The tank stays
/// full until wake, when it drains.
///
/// On a screen with a camera notch the water comes out of the notch: a few
/// drops swell and fall from it first, then it gushes, and once full it
/// trickles to a stop and drips now and then like a tap.
final class WaterTankRenderer: NSObject, MTKViewDelegate {

    private enum Phase {
        case waiting(until: Float)
        /// Drops falling from the notch before it gushes.
        case dripping(until: Float)
        case pouring
        case full(since: Float)
    }

    private struct Droplet {
        var position: SIMD2<Float>   // points
        var velocity: SIMD2<Float>
        var radius: Float
        /// A drip from the notch (rings the surface where it lands), not spray.
        var isDrip = false
    }

    private struct Bubble {
        var position: SIMD2<Float>   // points
        var radius: Float            // points
        var speed: Float             // rising speed, points per second
        var wobblePhase: Float
        var age: Float
    }

    /// Points per second squared: a little slower than real gravity at
    /// screen scale, so the stream reads as falling water, not a flash.
    private static let gravity: Float = 2600
    private static let streamStartSpeed: Float = 220
    /// How far below the top of the screen the full tank stops.
    private static let fullMargin: Float = 0.04
    /// Fish start swimming in once the tank is this full.
    private static let fishLevel: Float = 0.3
    private static let dripLead: Float = 3
    private static let wakeDrainDuration: Float = 0.7
    private static let maxBubbles = 500

    private let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private let waterPipeline: MTLRenderPipelineState
    private let bubblePipeline: MTLRenderPipelineState
    private let sampler: MTLSamplerState
    private let fish: WaterTankFishSchool?
    /// The fish, drawn offscreen each frame and shown through the water.
    private var fishTexture: MTLTexture?
    private var fishDepth: MTLTexture?
    private var clearTexture: MTLTexture?

    private let settings = WaterTankSettings.shared
    private var screenshot: MTLTexture?
    private var lastFrameTime: CFTimeInterval?

    // Everything below is in points, converted to pixels per frame.
    private var screenSize = SIMD2<Float>(0, 0)
    private var time: Float = 0
    private var phase: Phase = .waiting(until: 0.6)
    private var level: Float = 0           // 0 empty … 1 full
    private var streamX: Float = 0.5       // fraction of the width
    private var streamTop: Float = 0       // points from the top
    private var streamBottom: Float = 0
    private var streamTopSpeed: Float = 0
    private var streamBottomSpeed: Float = 0
    private var streamOn = false
    private var impact: Float = 0
    private var agitation: Float = 0.15
    private var bubbles: [Bubble] = []
    /// Spray thrown up where the stream lands: position and velocity in points.
    private var droplets: [Droplet] = []
    private var dropletDebt: Float = 0
    /// A drop swelling under the notch before it falls.
    private var hangingDrop: (x: Float, radius: Float, fullRadius: Float, growth: Float)?
    private var nextDrip: Float = 0

    /// The camera notch, if any, as a fraction of the screen's width and
    /// height (origin top-left).
    var notch: CGRect?
    private var bubbleDebt: Float = 0
    private var isReturning = false

    /// True once a wake has drained the tank and the stream has gone.
    var isFullyOff: Bool { isReturning && level <= 0 && !streamOn && bubbles.isEmpty && droplets.isEmpty }

    init?(device: MTLDevice, library: MTLLibrary? = nil) {
        self.device = device
        guard let queue = device.makeCommandQueue(),
              let library = library ?? device.makeDefaultLibrary(),
              let fullScreen = library.makeFunction(name: "waterTankFullScreenVertex"),
              let waterFragment = library.makeFunction(name: "waterTankFragment"),
              let bubbleVertex = library.makeFunction(name: "waterTankBubbleVertex"),
              let bubbleFragment = library.makeFunction(name: "waterTankBubbleFragment") else {
            NSLog("Water Tank: could not load Metal shaders")
            return nil
        }
        commandQueue = queue

        func pipeline(_ vertex: MTLFunction, _ fragment: MTLFunction, blended: Bool) -> MTLRenderPipelineState? {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = vertex
            descriptor.fragmentFunction = fragment
            let attachment = descriptor.colorAttachments[0]!
            attachment.pixelFormat = .bgra8Unorm
            if blended {
                // Premultiplied alpha "over".
                attachment.isBlendingEnabled = true
                attachment.sourceRGBBlendFactor = .one
                attachment.sourceAlphaBlendFactor = .one
                attachment.destinationRGBBlendFactor = .oneMinusSourceAlpha
                attachment.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            }
            return try? device.makeRenderPipelineState(descriptor: descriptor)
        }
        guard let water = pipeline(fullScreen, waterFragment, blended: false),
              let bubbles = pipeline(bubbleVertex, bubbleFragment, blended: true) else {
            NSLog("Water Tank: failed to build pipeline states")
            return nil
        }
        waterPipeline = water
        bubblePipeline = bubbles

        let samplerDescriptor = MTLSamplerDescriptor()
        samplerDescriptor.minFilter = .linear
        samplerDescriptor.magFilter = .linear
        samplerDescriptor.sAddressMode = .clampToEdge
        samplerDescriptor.tAddressMode = .clampToEdge
        guard let sampler = device.makeSamplerState(descriptor: samplerDescriptor) else { return nil }
        self.sampler = sampler
        fish = WaterTankFishSchool(device: device, library: library, source: WaterTankSettings.shared.fishSource)
        if fish == nil { NSLog("Water Tank: no fish") }

        streamX = Float.random(in: 0.25...0.75)
        super.init()
    }

    func setScreenshot(_ image: CGImage?) {
        guard let image else { screenshot = nil; return }
        screenshot = Self.makeTexture(width: image.width, height: image.height, device: device) { context in
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
    }

    /// Start draining the tank quickly so the overlay can close.
    func beginReturn() {
        isReturning = true
        stopStream()
    }

    // MARK: MTKViewDelegate

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) { }

    func draw(in view: MTKView) {
        let now = CACurrentMediaTime()
        let dt = lastFrameTime.map { min(now - $0, 0.1) } ?? (1.0 / 60.0)
        lastFrameTime = now

        guard let drawable = view.currentDrawable,
              let renderPass = view.currentRenderPassDescriptor,
              let commandBuffer = commandQueue.makeCommandBuffer() else {
            return
        }
        let size = SIMD2<Float>(Float(view.drawableSize.width), Float(view.drawableSize.height))
        let pt = view.bounds.width > 0 ? Float(view.drawableSize.width / view.bounds.width) : 2
        encodeFrame(dt: Float(dt), size: size, pt: pt, renderPass: renderPass, commandBuffer: commandBuffer)
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }

    /// Advances the animation by `dt` seconds and encodes one frame of
    /// `size` pixels (`pt` pixels per point) into `renderPass`.
    func encodeFrame(dt: Float, size: SIMD2<Float>, pt: Float, renderPass: MTLRenderPassDescriptor, commandBuffer: MTLCommandBuffer) {
        guard size.x > 0, size.y > 0, pt > 0 else { return }
        screenSize = size / pt
        step(dt: dt)

        var uniforms = WaterTankUniforms(
            size: size,
            pt: pt,
            time: time,
            surfaceY: surfaceY * pt,
            agitation: agitation,
            streamX: streamX * size.x,
            streamTop: streamTop * pt,
            streamBottom: streamBottom * pt,
            streamWidth: streamOn ? 18 * pt : 0,
            impact: impact,
            tint: settings.tint,
            caustics: settings.caustics,
            spoutWidth: spout.map { $0.width * pt } ?? 0,
            spoutY: spout.map { $0.y * pt } ?? 0)

        fish?.update(dt: dt, spawning: fishSpawning, count: settings.fishCount, surfaceY: surfaceY * pt, size: size)
        let fishLayer = drawFish(size: size, commandBuffer: commandBuffer)

        var shapes: [SIMD4<Float>] = bubbles.map { bubble in
            let fadeIn = min(bubble.age / 0.15, 1)
            return SIMD4(bubble.position.x * pt, bubble.position.y * pt, bubble.radius * pt, fadeIn)
        }
        // Opacity 2 marks a drop of water rather than an air bubble (see the shader).
        for drop in droplets {
            shapes.append(SIMD4(drop.position.x * pt, drop.position.y * pt, drop.radius * pt, drop.isDrip ? 2 : 1))
        }
        if let drop = hangingDrop, let spout {
            // Hangs from the lip, so its centre sits about one radius below it.
            shapes.append(SIMD4(drop.x * pt, (spout.y + drop.radius * 0.9) * pt, drop.radius * pt, 2))
        }

        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: renderPass) else { return }
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<WaterTankUniforms>.stride, index: 0)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<WaterTankUniforms>.stride, index: 0)
        encoder.setFragmentSamplerState(sampler, index: 0)

        if let screenshot {
            encoder.setRenderPipelineState(waterPipeline)
            encoder.setFragmentTexture(screenshot, index: 0)
            encoder.setFragmentTexture(fishLayer, index: 1)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }

        if !shapes.isEmpty,
           let buffer = device.makeBuffer(bytes: shapes, length: shapes.count * MemoryLayout<SIMD4<Float>>.stride) {
            encoder.setRenderPipelineState(bubblePipeline)
            encoder.setVertexBuffer(buffer, offset: 0, index: 1)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: shapes.count)
        }
        encoder.endEncoding()
    }

    // MARK: Fish

    private var fishSpawning: Bool { !isReturning && level >= min(Self.fishLevel, settings.fillLevel) }

    /// Draws the fish into an offscreen layer the water shader shows through
    /// the water (wobbled, tinted and with caustics over them, like
    /// everything else underwater). A clear 1×1 texture when there are none.
    private func drawFish(size: SIMD2<Float>, commandBuffer: MTLCommandBuffer) -> MTLTexture? {
        if clearTexture == nil {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: 1, height: 1, mipmapped: false)
            clearTexture = device.makeTexture(descriptor: descriptor)
            var clear: UInt32 = 0
            clearTexture?.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: &clear, bytesPerRow: 4)
        }
        guard let fish, !fish.isEmpty else { return clearTexture }

        let width = Int(size.x), height = Int(size.y)
        if fishTexture?.width != width || fishTexture?.height != height {
            let color = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
            color.usage = [.renderTarget, .shaderRead]
            color.storageMode = .private
            let depth = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: width, height: height, mipmapped: false)
            depth.usage = .renderTarget
            depth.storageMode = .private
            fishTexture = device.makeTexture(descriptor: color)
            fishDepth = device.makeTexture(descriptor: depth)
        }
        guard let fishTexture, let fishDepth else { return clearTexture }

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = fishTexture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.colorAttachments[0].storeAction = .store
        pass.depthAttachment.texture = fishDepth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.clearDepth = 1
        pass.depthAttachment.storeAction = .dontCare
        fish.encode(pass: pass, commandBuffer: commandBuffer)
        return fishTexture
    }

    // MARK: Animation

    /// The resting water level, in points from the top. Just below the
    /// bottom of the screen when empty, so the waterline is out of sight.
    private var surfaceY: Float {
        let empty = screenSize.y + 12
        let full = screenSize.y * Self.fullMargin
        return empty + (full - empty) * level
    }

    private func step(dt: Float) {
        time += dt

        if isReturning {
            level = max(0, level - dt / Self.wakeDrainDuration)
        } else {
            switch phase {
            case .waiting(let until):
                if time >= until {
                    if let spout {
                        streamX = spout.x / max(screenSize.x, 1)
                        phase = .dripping(until: time + Self.dripLead)
                        nextDrip = time
                    } else {
                        startStream()
                    }
                }
            case .dripping(let until):
                if time >= until && hangingDrop == nil { startStream() }
            case .pouring:
                if impact > 0 {
                    level = min(settings.fillLevel, level + dt / settings.fillTime)
                }
                if level >= settings.fillLevel {
                    stopStream()
                    phase = .full(since: time)
                }
            case .full:
                break
            }
        }

        stepStream(dt: dt)
        stepDrips(dt: dt)

        // Waves build up while the stream pours in and die away slowly after.
        let calm: Float = level > 0 ? 0.12 : 0
        let target = max(calm, impact)
        agitation += (target - agitation) * min(1, dt * (target > agitation ? 1.5 : 0.35))

        stepBubbles(dt: dt)
    }

    /// Where the water comes out of the notch, in points: its centre, its
    /// bottom edge, and how wide the water is as it leaves. Nil without one.
    private var spout: (x: Float, y: Float, width: Float)? {
        guard let notch, screenSize.x > 0 else { return nil }
        return (Float(notch.midX) * screenSize.x, Float(notch.maxY) * screenSize.y,
                min(Float(notch.width) * screenSize.x * 0.42, 80))
    }

    private func startStream() {
        streamOn = true
        if let spout {
            streamX = spout.x / max(screenSize.x, 1)
            streamTop = spout.y
            streamBottom = spout.y
        } else {
            streamX = Float.random(in: 0.25...0.75)
            streamTop = -20
            streamBottom = -20
        }
        streamTopSpeed = 0
        streamBottomSpeed = Self.streamStartSpeed
        phase = .pouring
    }

    private func stopStream() {
        guard streamOn else { return }
        streamTopSpeed = Self.streamStartSpeed
    }

    private func stepStream(dt: Float) {
        let surface = surfaceY
        let pouringStopped = streamTopSpeed > 0
        if streamOn {
            // The falling head, until it lands.
            if streamBottom < surface {
                streamBottomSpeed += Self.gravity * dt
                streamBottom += streamBottomSpeed * dt
            } else {
                streamBottom = screenSize.y + 40
            }
            // Once the tap is off, the tail falls away after it.
            if pouringStopped {
                streamTopSpeed += Self.gravity * dt
                streamTop += streamTopSpeed * dt
                if streamTop >= min(surface, streamBottom) {
                    streamOn = false
                    streamTopSpeed = 0
                }
            }
        }
        let landed = streamOn && streamBottom >= surface
        let target: Float = landed ? 1 : 0
        impact += (target - impact) * min(1, dt * (landed ? 6 : 2.5))
        if impact < 0.002 { impact = 0 }
    }

    private func stepBubbles(dt: Float) {
        let surface = surfaceY
        let impactX = streamX * screenSize.x

        // Churned up where the stream plunges in.
        if impact > 0.05 && level > 0.002 && !isReturning {
            bubbleDebt += dt * 130 * impact
            let depthAvailable = screenSize.y - surface
            while bubbleDebt >= 1 {
                bubbleDebt -= 1
                guard bubbles.count < Self.maxBubbles, depthAvailable > 6 else { continue }
                let depth = min(depthAvailable - 3, Float.random(in: 6...170) * Float.random(in: 0.3...1))
                let radius = Float.random(in: 1.2...2.2) * Float.random(in: 1...2.8)
                bubbles.append(Bubble(position: SIMD2(impactX + Float.random(in: -1...1) * Float.random(in: 0...34), surface + depth),
                                      radius: radius,
                                      speed: 40 + radius * 22 + Float.random(in: 0...30),
                                      wobblePhase: Float.random(in: 0...(2 * .pi)),
                                      age: 0))
            }
        }

        for i in bubbles.indices {
            bubbles[i].age += dt
            bubbles[i].position.y -= bubbles[i].speed * dt
            bubbles[i].position.x += sin(bubbles[i].age * 7 + bubbles[i].wobblePhase) * bubbles[i].radius * 3 * dt
        }
        // Spray: droplets thrown up from the splash that fall back in.
        if impact > 0.05 && !isReturning {
            dropletDebt += dt * 45 * impact
            while dropletDebt >= 1 {
                dropletDebt -= 1
                guard droplets.count < 120 else { continue }
                droplets.append(Droplet(position: SIMD2(impactX + Float.random(in: -8...8), surface - 2),
                                        velocity: SIMD2(Float.random(in: -90...90), -Float.random(in: 60...260) * impact),
                                        radius: Float.random(in: 0.9...2.2)))
            }
        }
        for i in droplets.indices {
            droplets[i].velocity.y += Self.gravity * 0.6 * dt
            droplets[i].position += droplets[i].velocity * dt
        }
        for drop in droplets where drop.isDrip && drop.position.y > surface && level > 0 {
            // A drip landing: a small ring, a bubble or two.
            impact = min(1, impact + 0.1 + drop.radius * 0.02)
        }
        droplets.removeAll { ($0.velocity.y > 0 && $0.position.y > surface) || $0.position.y > screenSize.y + 10 || isReturning }

        // Pop at the surface (and anything left behind when the water drains past).
        bubbles.removeAll { $0.position.y - $0.radius < surface || $0.position.y > screenSize.y + 10 || isReturning }
    }

    /// Drops swelling under the notch and falling: a few before it gushes,
    /// a trickle after it stops, then one now and then, like a tap.
    private func stepDrips(dt: Float) {
        guard let spout, !isReturning else { hangingDrop = nil; return }
        if var drop = hangingDrop {
            drop.radius = min(drop.fullRadius, drop.radius + drop.growth * dt)
            if drop.radius >= drop.fullRadius {
                droplets.append(Droplet(position: SIMD2(drop.x, spout.y + drop.radius * 0.9),
                                        velocity: SIMD2(0, 30), radius: drop.radius, isDrip: true))
                hangingDrop = nil
            } else {
                hangingDrop = drop
            }
            return
        }
        // Seconds between drops, by phase.
        let gap: ClosedRange<Float>?
        switch phase {
        case .dripping(let until):
            // Faster and faster as the gush comes.
            let left = max(0, until - time) / Self.dripLead
            gap = (0.15 + 0.5 * left)...(0.25 + 0.8 * left)
        case .full(let since):
            let after = time - since
            gap = streamOn ? nil : after < 6 ? (0.2 + after * 0.15)...(0.4 + after * 0.3) : 4...12
        default:
            gap = nil
        }
        guard let gap else { return }
        if time >= nextDrip {
            let fullRadius = Float.random(in: 4.2...5.6)
            let swell = Float.random(in: 0.25...0.6)
            hangingDrop = (spout.x + Float.random(in: -1...1) * spout.width * 0.15, 0.6, fullRadius, (fullRadius - 0.6) / swell)
            nextDrip = time + swell + Float.random(in: gap)
        }
    }

    // MARK: Textures

    /// Draws with Core Graphics into a device-RGB bitmap and uploads it as
    /// an rgba8 texture. Device RGB, like the untagged Metal output, so
    /// screenshot colors come out as they were on screen.
    private static func makeTexture(width: Int, height: Int, device: MTLDevice, draw: (CGContext) -> Void) -> MTLTexture? {
        guard width > 0, height > 0,
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
              let data = context.data else { return nil }
        draw(context)

        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: false)
        descriptor.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        // Bitmap memory is top row first, which is also texture row 0 — no flip needed.
        texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0,
                        withBytes: data, bytesPerRow: context.bytesPerRow)
        return texture
    }
}
