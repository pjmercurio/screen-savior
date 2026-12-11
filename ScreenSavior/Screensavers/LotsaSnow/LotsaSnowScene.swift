import Foundation

/// A finished flake's image: `LotsaSnowGrower.imageWidth × imageHeight`
/// bytes of coverage. A class, so the renderer can key its texture by it.
final class LotsaSnowFlakeImage {
    let pixels: [UInt8]

    init(pixels: [UInt8]) {
        self.pixels = pixels
    }
}

/// One falling snowflake (the original's `LSSnowFlake`): drifts straight
/// down while spinning, at a speed and size set by its depth `z` (0 near,
/// 1 far). Coordinates are the original's: y from −1 (bottom of the screen)
/// to 1 (top), x from −aspect to aspect.
struct LotsaSnowFlake {
    let image: LotsaSnowFlakeImage
    let z: Float
    let size: Float
    let x: Float
    let y0: Float
    private(set) var y: Float
    private(set) var angle: Float
    let spin: Float
    private(set) var age: Float = 0

    init(image: LotsaSnowFlakeImage, aspect: Float, random: inout LotsaSnowRandom) {
        self.image = image
        z = random.nextFloat()
        size = Float(0.13 / Double(z + 1))
        y0 = size + 1
        y = y0
        // Each of these is one draw, doubled — exactly as the original did.
        let xRandom = random.nextFloat()
        x = (xRandom + xRandom - 1) * (aspect + size)
        let angleRandom = random.nextFloat()
        angle = Float(Double(angleRandom + angleRandom) * Double.pi)
        let spinRandom = random.nextFloat()
        spin = Float(Double(spinRandom + spinRandom - 1) * 0.3)
    }

    /// Advances by `dt` seconds; returns `true` once the flake has fallen
    /// off the bottom of the screen ("melted").
    mutating func move(by dt: Double) -> Bool {
        age = Float(Double(age) + dt)
        y = Float(Double(y0) + Double(age) * -0.1 / Double(z + 1))
        angle = Float(Double(angle) + Double(spin) * dt)
        return y < -1 - size
    }

    /// The flake's grey level: far flakes are dimmer, but never below
    /// `minimumBrightness`.
    func brightness(minimum: Float) -> Float {
        (1 - minimum) * (1 - z) + minimum
    }
}

/// LotsaSnow's simulation state (the original's `LSLotsaSnowView`): one
/// snowflake at a time grows in the background at `growthRate`, and each
/// finished flake starts falling from the top of the screen.
struct LotsaSnowScene {

    /// The grower's grid size (the original's 64).
    static let flakeGridSize = 64
    /// Flakes stop growing after this many steps even if still small.
    static let maximumGrowthSteps = 256

    let grower: LotsaSnowGrower
    /// Growth steps per second: 100 + 4000·rate².
    let growthStepsPerSecond: Float
    let aspect: Float

    /// Seconds since the show started.
    private(set) var time: Double = 0
    /// Falling flakes, farthest first (the order they're drawn in).
    private(set) var flakes: [LotsaSnowFlake] = []
    private var growthCounter: Double = 0
    private var flakeGrowth = 0
    private var random: LotsaSnowRandom

    init(growthRate: Float, aspect: Float, seed: UInt32 = UInt32(truncatingIfNeeded: Darwin.time(nil))) {
        var random = LotsaSnowRandom(seed: seed)
        grower = LotsaSnowGrower(size: Self.flakeGridSize, seed: random.next())
        self.random = random
        growthStepsPerSecond = growthRate * growthRate * 4000 + 100
        self.aspect = aspect
    }

    /// Advances by `dt` seconds: grows the current flake (releasing any
    /// that finish), then moves every falling flake, dropping melted ones.
    mutating func advance(by dt: Double) {
        time += dt
        growthCounter = min(Double(growthStepsPerSecond) * dt + growthCounter, 1000)
        while growthCounter > 0 {
            grower.randomWalkParameters()
            grower.grow()
            flakeGrowth += 1
            growthCounter -= 1
            if flakeGrowth >= Self.maximumGrowthSteps || grower.isOvergrown {
                let flake = LotsaSnowFlake(image: LotsaSnowFlakeImage(pixels: grower.makeImage()), aspect: aspect, random: &random)
                // Farthest (largest z) first, as the original's sort kept them.
                let index = flakes.firstIndex { $0.z < flake.z } ?? flakes.endIndex
                flakes.insert(flake, at: index)
                grower.restart(seed: random.next())
                flakeGrowth = 0
            }
        }

        var index = 0
        while index < flakes.count {
            if flakes[index].move(by: dt) {
                flakes.remove(at: index)
            } else {
                index += 1
            }
        }
    }
}
