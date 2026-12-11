import Foundation
import CoreGraphics

/// Lotsa Water's own settings, namespaced with "lotsaWater." — see
/// `PhotoTowerSettings` for the same pattern. Ranges/defaults match the
/// original LotsaWater screensaver's config sheet exactly (recovered from
/// its .nib): Detail 0-5, Accuracy 0-4, Slow motion/Rainfall/Depth 0-1.
final class LotsaWaterSettings {

    static let shared = LotsaWaterSettings()

    private let defaults = UserDefaults.standard

    private enum Key {
        static let detail = "lotsaWater.detail"
        static let accuracy = "lotsaWater.accuracy"
        static let slowMotion = "lotsaWater.slowMotion"
        static let rainfall = "lotsaWater.rainfall"
        static let depth = "lotsaWater.depth"
    }

    private init() {
        defaults.register(defaults: [
            Key.detail: 2,
            Key.accuracy: 1,
            Key.slowMotion: 0.0,
            Key.rainfall: 0.5,
            Key.depth: 0.5
        ])
    }

    /// Simulation grid resolution, as a level 0-5 (see `gridSize`).
    var detail: Int {
        get { defaults.integer(forKey: Key.detail) }
        set { defaults.set(newValue, forKey: Key.detail) }
    }

    /// Number of Fourier wave modes per axis, as a level 0-4 (see `maxModes`).
    var accuracy: Int {
        get { defaults.integer(forKey: Key.accuracy) }
        set { defaults.set(newValue, forKey: Key.accuracy) }
    }

    /// 0 = real time, 1 = quarter speed (see `WaterSurface`'s `t_div`-style use).
    var slowMotion: CGFloat {
        get { CGFloat(defaults.double(forKey: Key.slowMotion)) }
        set { defaults.set(Double(newValue), forKey: Key.slowMotion) }
    }

    /// 0 = light drizzle, 1 = heavy rain.
    var rainfall: CGFloat {
        get { CGFloat(defaults.double(forKey: Key.rainfall)) }
        set { defaults.set(Double(newValue), forKey: Key.rainfall) }
    }

    /// 0 = shallow (subtle refraction), 1 = deep (pronounced refraction).
    var depth: CGFloat {
        get { CGFloat(defaults.double(forKey: Key.depth)) }
        set { defaults.set(Double(newValue), forKey: Key.depth) }
    }

    /// Simulation grid side length for the current `detail` level.
    var gridSize: Int {
        switch detail {
        case 0: return 24
        case 1: return 32
        case 2: return 48
        case 3: return 64
        case 4: return 96
        default: return 128
        }
    }

    /// Fourier modes per axis for the current `accuracy` level.
    var maxModes: Int {
        switch accuracy {
        case 0: return 12
        case 1: return 16
        case 2: return 24
        case 3: return 32
        default: return 64
        }
    }
}
