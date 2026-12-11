import Foundation
import Metal
import simd

/// What Water Tank's school needs from a fish, whatever it's made of: a
/// built-in fish, a model from the user's fish folder, or one supplied by
/// another module through `WaterTankFishSources.extra`. The school decides
/// where fish go; each fish animates and draws itself.
///
/// World space: left-handed, y up, the camera at (0, 0, −20) looking along +z.
protocol WaterTankFish: AnyObject {
    var position: SIMD3<Float> { get set }
    var direction: SIMD3<Float> { get set }
    var speed: Float { get set }
    /// Nose-to-tail length as drawn, in world units.
    var length: Float { get }
    /// Usual swimming speed (world units per second) and fastest turn (radians per second).
    var cruise: Float { get }
    var turnRate: Float { get }
    /// Called after each move, with the heading before it.
    func animate(dt: Float, previousDirection: SIMD3<Float>)
    func draw(_ context: WaterTankFishDrawContext)
}

/// One kind of fish the school can send in.
protocol WaterTankFishSpecies: AnyObject {
    var name: String { get }
    /// A new fish at `position` heading along `direction`, or nil if its model can't be loaded.
    func makeFish(position: SIMD3<Float>, direction: SIMD3<Float>) -> WaterTankFish?
}

/// What a fish needs to draw itself into the school's offscreen layer.
struct WaterTankFishDrawContext {
    let encoder: MTLRenderCommandEncoder
    let viewProjection: simd_float4x4
    let eye: SIMD3<Float>
    let time: Float
}

/// A source of fish that isn't part of Water Tank itself: `name` is shown in
/// the Fish pop-up in Water Tank's options, and `species` builds its fish
/// (on the main thread, when a tank starts). Other modules add theirs to
/// `WaterTankFishSources.extra` when they're set up.
struct WaterTankFishSource {
    let name: String
    let species: (MTLDevice, MTLLibrary) -> [WaterTankFishSpecies]
}

enum WaterTankFishSources {
    static var extra: [WaterTankFishSource] = []

    /// Where users drop their own fish models (.usdz or .obj, with any textures beside them).
    static var customFolder: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return support.appendingPathComponent("Screen Savior/Water Tank Fish", isDirectory: true)
    }

    /// Every species for the chosen source (see `WaterTankSettings.fishSource`).
    /// Falls back to the built-in fish when the choice has none, so the tank
    /// always has fish.
    static func species(for source: String, device: MTLDevice, library: MTLLibrary) -> [WaterTankFishSpecies] {
        let shared = WaterTankMeshFishRenderer.shared(device: device, library: library)
        var builtIn: [WaterTankFishSpecies] { shared.map(WaterTankBuiltInFish.species(renderer:)) ?? [] }
        var custom: [WaterTankFishSpecies] { shared.map { WaterTankFishLoader.species(in: customFolder, renderer: $0) } ?? [] }
        var found: [WaterTankFishSpecies]
        switch source {
        case WaterTankSettings.FishSource.builtIn: found = builtIn
        case WaterTankSettings.FishSource.custom: found = custom
        case WaterTankSettings.FishSource.all:
            found = builtIn + custom + extra.flatMap { $0.species(device, library) }
        default:
            found = extra.first(where: { $0.name == source })?.species(device, library) ?? []
        }
        if found.isEmpty { found = builtIn }
        return found
    }
}
