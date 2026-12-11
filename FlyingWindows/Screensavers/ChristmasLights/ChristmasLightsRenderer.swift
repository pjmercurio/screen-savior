import Cocoa
import Metal
import MetalKit
import simd

/// Must match `ChristmasLightsUniforms` in ChristmasLightsShaders.metal.
private struct ChristmasLightsUniforms {
    var size: SIMD2<Float>
    var dim: Float
    var glow: Float
    var glowRadius: Float
    var glassLength: Float
    var bulbCount: UInt32
    var visibility: Float
    var style: UInt32
    var clearGlass: UInt32
}

/// Must match `ChristmasLightsBulb` in ChristmasLightsShaders.metal.
private struct ChristmasLightsBulb {
    var light: SIMD4<Float>
    var color: SIMD4<Float>
    var glass: SIMD4<Float>
}

/// Renders Christmas Lights: the screenshot dimmed and lit by every bulb,
/// then the cord and sockets (drawn once with Core Graphics), then the
/// glass bulbs themselves. Bulbs switch on one after another around the
/// string at the start, blink in the chosen pattern, and everything fades
/// back to the plain screen on wake.
final class ChristmasLightsRenderer: NSObject, MTKViewDelegate {

    private static let fadeInDuration: Float = 1.2
    private static let fadeOutDuration: Float = 0.6
    /// When the first and last bulbs switch on.
    private static let switchOnStart: Float = 0.4
    private static let switchOnSpan: Float = 1.4

    private let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private let backgroundPipeline: MTLRenderPipelineState
    private let stringPipeline: MTLRenderPipelineState
    private let bulbPipeline: MTLRenderPipelineState
    private let sampler: MTLSamplerState

    private let settings = ChristmasLightsSettings.shared
    /// Set by the Options window's preview to show unsaved choices; nil uses the saved settings.
    var previewLook: ChristmasLightsLook?
    /// Lay out a short string across the top (as in the Options preview) instead of around the whole screen.
    var isPreview = false
    private var look: ChristmasLightsLook { previewLook ?? ChristmasLightsLook(settings) }
    /// What the current layout was built for; a change means rebuilding it.
    private var layoutKey: (style: ChristmasLightsSettings.BulbStyle, color: ChristmasLightsSettings.BulbColor, size: Float)?
    private var screenshot: MTLTexture?
    /// The notch, if any, as a fraction of the screen's width and height
    /// (origin top-left), so it scales to whatever size the drawable is.
    var notch: CGRect?
    private var layout: ChristmasLightsLayout?
    private var stringTexture: MTLTexture?

    private var time: Float = 0
    private var visibility: Float = 0
    private var isReturning = false
    private var lastFrameTime: CFTimeInterval?

    // Twinkle state, per bulb.
    private var levels: [Float] = []
    private var nextBlink: [Float] = []
    private var offUntil: [Float] = []

    /// True once a wake has faded everything back to the plain screen.
    var isFullyOff: Bool { isReturning && visibility <= 0 }

    init?(device: MTLDevice, library: MTLLibrary? = nil) {
        self.device = device
        guard let queue = device.makeCommandQueue(),
              let library = library ?? device.makeDefaultLibrary(),
              let fullScreen = library.makeFunction(name: "christmasLightsFullScreenVertex"),
              let backgroundFragment = library.makeFunction(name: "christmasLightsBackgroundFragment"),
              let stringFragment = library.makeFunction(name: "christmasLightsStringFragment"),
              let bulbVertex = library.makeFunction(name: "christmasLightsBulbVertex"),
              let bulbFragment = library.makeFunction(name: "christmasLightsBulbFragment") else {
            NSLog("Christmas Lights: could not load Metal shaders")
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
        guard let background = pipeline(fullScreen, backgroundFragment, blended: false),
              let string = pipeline(fullScreen, stringFragment, blended: true),
              let bulbs = pipeline(bulbVertex, bulbFragment, blended: true) else {
            NSLog("Christmas Lights: failed to build pipeline states")
            return nil
        }
        backgroundPipeline = background
        stringPipeline = string
        bulbPipeline = bulbs

        let samplerDescriptor = MTLSamplerDescriptor()
        samplerDescriptor.minFilter = .linear
        samplerDescriptor.magFilter = .linear
        samplerDescriptor.sAddressMode = .clampToEdge
        samplerDescriptor.tAddressMode = .clampToEdge
        guard let sampler = device.makeSamplerState(descriptor: samplerDescriptor) else { return nil }
        self.sampler = sampler

        super.init()
    }

    func setScreenshot(_ image: CGImage?) {
        guard let image else { screenshot = nil; return }
        screenshot = Self.makeTexture(width: image.width, height: image.height, device: device) { context in
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
    }

    /// Start fading back to the plain screen.
    func beginReturn() {
        isReturning = true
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
        encodeFrame(dt: Float(dt), size: size, renderPass: renderPass, commandBuffer: commandBuffer)
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }

    /// Advances the animation by `dt` seconds and encodes one frame of
    /// `size` pixels into `renderPass`.
    func encodeFrame(dt: Float, size: SIMD2<Float>, renderPass: MTLRenderPassDescriptor, commandBuffer: MTLCommandBuffer) {
        guard size.x > 0, size.y > 0 else { return }
        let look = self.look
        if layout?.size != size || layoutKey?.style != look.bulbStyle || layoutKey?.color != look.bulbColor
            || layoutKey?.size != look.bulbSize {
            rebuildLayout(size: size, look: look)
        }
        guard let layout, let stringTexture else { return }

        step(dt: dt, bulbCount: layout.bulbs.count)

        let bulbs = layout.bulbs.enumerated().map { index, bulb -> ChristmasLightsBulb in
            let center = layout.lightCenter(of: bulb)
            let glass = bulb.glassStart(socketLength: layout.socketLength + layout.bulbLength * 0.01)
            let color = layout.colors[bulb.colorIndex]
            return ChristmasLightsBulb(light: SIMD4(center.x, center.y, bulb.axis.x, bulb.axis.y),
                                       color: SIMD4(color, brightness(of: index, colorIndex: bulb.colorIndex, count: layout.bulbs.count, pattern: look.pattern)),
                                       glass: SIMD4(glass.x, glass.y, 0, 0))
        }
        var uniforms = ChristmasLightsUniforms(
            size: size,
            dim: 1 + (look.dim - 1) * visibility,
            // Icicles have several times as many bulbs: each gives less light.
            glow: look.glow * (look.bulbStyle == .icicle ? 0.55 : 1),
            glowRadius: layout.bulbLength * 1.15,
            glassLength: layout.glassLength,
            bulbCount: UInt32(bulbs.count),
            visibility: visibility,
            style: UInt32(look.bulbStyle.rawValue),
            clearGlass: look.isSoftWhite ? 1 : 0)

        guard let bulbBuffer = device.makeBuffer(bytes: bulbs, length: max(1, bulbs.count) * MemoryLayout<ChristmasLightsBulb>.stride),
              let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: renderPass) else { return }
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<ChristmasLightsUniforms>.stride, index: 0)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<ChristmasLightsUniforms>.stride, index: 0)
        encoder.setVertexBuffer(bulbBuffer, offset: 0, index: 1)
        encoder.setFragmentBuffer(bulbBuffer, offset: 0, index: 1)
        encoder.setFragmentSamplerState(sampler, index: 0)

        if let screenshot {
            encoder.setRenderPipelineState(backgroundPipeline)
            encoder.setFragmentTexture(screenshot, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }

        encoder.setRenderPipelineState(stringPipeline)
        encoder.setFragmentTexture(stringTexture, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)

        encoder.setRenderPipelineState(bulbPipeline)
        if let screenshot { encoder.setFragmentTexture(screenshot, index: 0) }
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: bulbs.count)
        encoder.endEncoding()
    }

    // MARK: Animation

    private func step(dt: Float, bulbCount: Int) {
        time += dt
        if isReturning {
            visibility = max(0, visibility - dt / Self.fadeOutDuration)
        } else {
            visibility = min(1, visibility + dt / Self.fadeInDuration)
        }

        if levels.count != bulbCount {
            levels = Array(repeating: 1, count: bulbCount)
            offUntil = Array(repeating: 0, count: bulbCount)
            nextBlink = (0..<bulbCount).map { _ in time + Float.random(in: 1...10) }
        }
        for i in 0..<bulbCount {
            if time >= nextBlink[i] {
                offUntil[i] = time + Float.random(in: 0.25...1.0)
                nextBlink[i] = offUntil[i] + Float.random(in: 2...10)
            }
            let target: Float = time < offUntil[i] ? 0.08 : 1
            levels[i] += (target - levels[i]) * min(1, dt * 14)
        }
    }

    private func brightness(of index: Int, colorIndex: Int, count: Int, pattern lookPattern: ChristmasLightsSettings.Pattern) -> Float {
        // Switching on, one bulb after another around the string.
        let switchOnAt = Self.switchOnStart + Self.switchOnSpan * Float(index) / Float(max(count, 1))
        let switchedOn = min(max((time - switchOnAt) / 0.08, 0), 1)

        let pattern: Float
        switch lookPattern {
        case .steady:
            pattern = 1
        case .twinkle:
            pattern = levels[index]
        case .chase:
            let wave = 0.5 + 0.5 * cos(2 * .pi * (Float(index) / 4 - time * 0.5))
            pattern = 0.12 + 0.88 * wave * wave
        case .fade:
            pattern = 0.1 + 0.9 * (0.5 + 0.5 * sin(time * 0.8 + Float(colorIndex) * .pi / 2))
        }
        let flicker = 1 + 0.03 * sin(time * 13 + Float(index) * 1.7)
        let fadeOut: Float = isReturning ? visibility : 1
        return pattern * switchedOn * flicker * fadeOut
    }

    // MARK: Layout and textures

    private func rebuildLayout(size: SIMD2<Float>, look: ChristmasLightsLook) {
        layoutKey = (look.bulbStyle, look.bulbColor, look.bulbSize)
        let notchPixels = notch.map {
            CGRect(x: $0.minX * CGFloat(size.x), y: $0.minY * CGFloat(size.y),
                   width: $0.width * CGFloat(size.x), height: $0.height * CGFloat(size.y))
        }
        let layout = ChristmasLightsLayout(size: size, bulbSize: look.bulbSize, style: look.bulbStyle,
                                           color: look.bulbColor, notch: notchPixels, preview: isPreview)
        self.layout = layout
        stringTexture = Self.makeTexture(width: Int(size.x), height: Int(size.y), device: device, opaque: false) { context in
            layout.drawString(in: context)
        }
    }

    /// Draws with Core Graphics into a device-RGB bitmap and uploads it as
    /// an rgba8 texture (premultiplied alpha). Device RGB, like the untagged
    /// Metal output, so screenshot colors come out as they were on screen.
    private static func makeTexture(width: Int, height: Int, device: MTLDevice, opaque: Bool = true,
                                     draw: (CGContext) -> Void) -> MTLTexture? {
        guard width > 0, height > 0,
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: (opaque ? CGImageAlphaInfo.noneSkipLast : .premultipliedLast).rawValue),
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
