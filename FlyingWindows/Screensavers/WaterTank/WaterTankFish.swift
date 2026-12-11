import Foundation
import Metal
import MetalKit
import simd

/// The fish swimming into the filled Water Tank: built-in fish, the
/// user's own models, or fish from another source (see
/// `WaterTankFishSources`). Only where the fish go is decided here: in
/// from off either side of the screen, then wandering about the water,
/// keeping below the surface and away from the edges. Each fish animates
/// and draws itself.
///
/// World space: left-handed, y up, the camera at (0, 0, −20) looking
/// along +z with a 30.8° vertical view.
final class WaterTankFishSchool {

    private final class Swimmer {
        let fish: WaterTankFish
        var target: SIMD3<Float>
        var retarget: Float
        var entering = true
        var cruise: Float
        init(fish: WaterTankFish, target: SIMD3<Float>, cruise: Float) {
            self.fish = fish
            self.target = target
            self.cruise = cruise
            retarget = Float.random(in: 8...16)
        }
    }

    private static let eye = SIMD3<Float>(0, 0, -20)
    private static let fovY: Float = 30.8
    private static let halfHeightPerDepth = tan(fovY * .pi / 360)
    /// How deep into the tank fish swim (nearer fish look bigger).
    private static let depthRange: ClosedRange<Float> = 0...9
    private static let spawnInterval: ClosedRange<Float> = 1.5...4

    private let depthState: MTLDepthStencilState
    private let species: [WaterTankFishSpecies]
    private var speciesQueue: [WaterTankFishSpecies] = []
    private var swimmers: [Swimmer] = []
    private var spawnTimer: Float = 0
    private var time: Float = 0

    /// Visible water, in pixels from the top: fish keep below `surfaceY`.
    private var surfaceY: Float = 0
    private var size = SIMD2<Float>(1, 1)

    var isEmpty: Bool { swimmers.isEmpty }

    /// Fish from `source` (see `WaterTankSettings.fishSource`).
    init?(device: MTLDevice, library: MTLLibrary, source: String) {
        let depth = MTLDepthStencilDescriptor()
        depth.depthCompareFunction = .lessEqual
        depth.isDepthWriteEnabled = true
        guard let depthState = device.makeDepthStencilState(descriptor: depth) else { return nil }
        self.depthState = depthState
        species = WaterTankFishSources.species(for: source, device: device, library: library)
        guard !species.isEmpty else { return nil }
    }

    // MARK: Simulation

    /// Moves every fish. New ones swim in while `spawning` and there are
    /// fewer than `count`; `surfaceY` is the water level in pixels from the
    /// top of a `size`-pixel screen.
    func update(dt: Float, spawning: Bool, count: Int, surfaceY: Float, size: SIMD2<Float>) {
        time += dt
        self.surfaceY = surfaceY
        self.size = size

        if spawning && swimmers.count < count {
            spawnTimer -= dt
            if spawnTimer <= 0 {
                spawn()
                spawnTimer = Float.random(in: Self.spawnInterval)
            }
        }
        if swimmers.count > count {
            // Fewer wanted (the setting changed): let the newest ones go.
            swimmers.removeLast(swimmers.count - count)
        }

        for swimmer in swimmers { steer(swimmer, dt: dt) }
    }

    private func spawn() {
        if speciesQueue.isEmpty { speciesQueue = species.shuffled() }
        let kind = speciesQueue.removeFirst()
        let z = Float.random(in: Self.depthRange)
        let fromLeft = Bool.random()
        let heading = SIMD3<Float>(fromLeft ? 1 : -1, Float.random(in: -0.1...0.1), Float.random(in: -0.15...0.15))
        // Placed for real once its length is known.
        guard let fish = kind.makeFish(position: SIMD3(0, 0, z), direction: heading) else { return }
        let water = waterBox(z: z, margin: margin(for: fish))
        guard water.minY < water.maxY else { return }
        let reach = fish.length
        let x = fromLeft ? water.minX - water.margin - reach * 1.2 : water.maxX + water.margin + reach * 1.2
        let y = Float.random(in: water.minY...water.maxY)
        fish.position = SIMD3(x, y, z)
        let target = SIMD3<Float>(fromLeft ? Float.random(in: water.minX...(water.minX + (water.maxX - water.minX) * 0.6))
                                           : Float.random(in: (water.maxX - (water.maxX - water.minX) * 0.6)...water.maxX),
                                  y, z + Float.random(in: -1.5...1.5))
        // A touch livelier than in the aquarium, which is viewed from much further away.
        let cruise = fish.cruise * Float.random(in: 1.0...1.4)
        fish.speed = cruise
        swimmers.append(Swimmer(fish: fish, target: target, cruise: cruise))
    }

    /// How far a fish keeps from the edges of the water.
    private func margin(for fish: WaterTankFish) -> Float {
        0.35 + 0.45 * fish.length
    }

    /// The water visible at depth `z`, shrunk by `margin`, in world units.
    private func waterBox(z: Float, margin: Float) -> (minX: Float, maxX: Float, minY: Float, maxY: Float, margin: Float) {
        let halfHeight = (z - Self.eye.z) * Self.halfHeightPerDepth
        let halfWidth = halfHeight * size.x / max(size.y, 1)
        let surfaceNDC = 1 - 2 * surfaceY / max(size.y, 1)
        let top = min(surfaceNDC, 1) * halfHeight
        return (-halfWidth + margin, halfWidth - margin, -halfHeight + margin, top - margin * 1.15, margin)
    }

    private func randomTarget(near position: SIMD3<Float>, margin: Float) -> SIMD3<Float> {
        let z = min(max(position.z + Float.random(in: -3...3), Self.depthRange.lowerBound), Self.depthRange.upperBound)
        let water = waterBox(z: z, margin: margin)
        guard water.minX < water.maxX, water.minY < water.maxY else { return SIMD3(0, 0, z) }
        // Mostly across the tank, at roughly the same depth in the water.
        let y = min(max(position.y + Float.random(in: -3...3), water.minY), water.maxY)
        return SIMD3(Float.random(in: water.minX...water.maxX), y, z)
    }

    private func steer(_ swimmer: Swimmer, dt: Float) {
        let fish = swimmer.fish
        let margin = margin(for: fish)
        let water = waterBox(z: fish.position.z, margin: margin)

        if swimmer.entering && fish.position.x > water.minX && fish.position.x < water.maxX { swimmer.entering = false }
        swimmer.retarget -= dt
        if !swimmer.entering && (swimmer.retarget <= 0 || simd_distance(fish.position, swimmer.target) < 1.2) {
            swimmer.target = randomTarget(near: fish.position, margin: margin)
            swimmer.retarget = Float.random(in: 8...16)
            swimmer.cruise = fish.cruise * Float.random(in: 0.9...1.5)
        }

        var desired = swimmer.target - fish.position
        desired = simd_length(desired) > 1e-4 ? simd_normalize(desired) : fish.direction
        // Keep inside the water: push back from the sides (once in), the bottom and the surface.
        let p = fish.position
        if !swimmer.entering {
            if p.x < water.minX { desired.x += (water.minX - p.x) * 1.5 }
            if p.x > water.maxX { desired.x -= (p.x - water.maxX) * 1.5 }
        }
        if p.y < water.minY { desired.y += (water.minY - p.y) * 1.5 }
        if p.y > water.maxY { desired.y -= (p.y - water.maxY) * 2.5 }
        if p.z < Self.depthRange.lowerBound { desired.z += Self.depthRange.lowerBound - p.z }
        if p.z > Self.depthRange.upperBound { desired.z -= p.z - Self.depthRange.upperBound }
        // Give each other room.
        for other in swimmers where other !== swimmer {
            let d = p - other.fish.position, l = simd_length(d)
            let room = 0.5 * (fish.length + other.fish.length)
            if l < room, l > 1e-4 { desired += d / l * (room - l) / room * 1.2 }
        }
        // Mostly side-on to the glass, never steep.
        desired.y = max(-0.35, min(0.35, desired.y))
        desired.z = max(-0.4, min(0.4, desired.z))
        desired = simd_length(desired) > 1e-4 ? simd_normalize(desired) : fish.direction

        // Turn toward it at the species' rate, easing in: sideways turns by
        // yaw (about the vertical), climbs and dives by a gentle pitch, so
        // a fish turning round swings its head across, never nose-down.
        let previous = fish.direction
        let yaw = atan2(previous.z, previous.x)
        let pitch = asin(max(-1, min(1, previous.y)))
        let wantYaw = atan2(desired.z, desired.x)
        let wantPitch = max(-0.35, min(0.35, asin(max(-1, min(1, desired.y)))))
        var yawError = wantYaw - yaw
        if yawError > .pi { yawError -= 2 * .pi }
        if yawError < -.pi { yawError += 2 * .pi }
        let rate = fish.turnRate * 1.2 * dt
        let newYaw = yaw + max(-rate, min(rate, yawError * min(1, abs(yawError) * 2 + 0.25)))
        let newPitch = pitch + max(-rate * 0.6, min(rate * 0.6, (wantPitch - pitch) * 0.8))
        fish.direction = SIMD3(cos(newPitch) * cos(newYaw), sin(newPitch), cos(newPitch) * sin(newYaw))

        fish.speed += (swimmer.cruise - fish.speed) * min(1, dt * 0.8)
        fish.position += fish.direction * fish.speed * dt
        fish.animate(dt: dt, previousDirection: previous)
    }

    // MARK: Drawing

    /// Draws every fish into `pass` (cleared to transparent): an offscreen
    /// layer the water shader then shows through the water.
    func encode(pass: MTLRenderPassDescriptor, commandBuffer: MTLCommandBuffer) {
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        defer { encoder.endEncoding() }
        guard !swimmers.isEmpty else { return }

        encoder.setDepthStencilState(depthState)
        let context = WaterTankFishDrawContext(encoder: encoder, viewProjection: viewProjection(), eye: Self.eye, time: time)
        // Far to near, so the fins' soft edges blend over what's behind them.
        for fish in swimmers.map(\.fish).sorted(by: { $0.position.z > $1.position.z }) {
            fish.draw(context)
        }
    }

    /// A left-handed perspective, from (0, 0, −20) along +z.
    private func viewProjection() -> simd_float4x4 {
        let eye = Self.eye
        let view = simd_float4x4(rows: [
            SIMD4(1, 0, 0, -eye.x),
            SIMD4(0, 1, 0, -eye.y),
            SIMD4(0, 0, 1, -eye.z),
            SIMD4(0, 0, 0, 1)
        ])
        let ys = 1 / Self.halfHeightPerDepth
        let xs = ys * size.y / max(size.x, 1)
        let n: Float = 5, f: Float = 500
        let projection = simd_float4x4(rows: [
            SIMD4(xs, 0, 0, 0),
            SIMD4(0, ys, 0, 0),
            SIMD4(0, 0, f / (f - n), -n * f / (f - n)),
            SIMD4(0, 0, 1, 0)
        ])
        return projection * view
    }
}
