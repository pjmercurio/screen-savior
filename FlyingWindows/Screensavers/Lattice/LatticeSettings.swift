import Foundation

/// Lattice's own settings, ported from the original's "Regular" default
/// preset (setDefaults(DEFAULTS1) in the original source).
final class LatticeSettings {

    static let shared = LatticeSettings()

    private let defaults = UserDefaults.standard

    private enum Key {
        static let longitude = "lattice.longitude"
        static let latitude = "lattice.latitude"
        static let thickness = "lattice.thickness"
        static let density = "lattice.density"
        static let depth = "lattice.depth"
        static let fov = "lattice.fov"
        static let pathRandomness = "lattice.pathRandomness"
        static let speed = "lattice.speed"
        static let texture = "lattice.texture"
        static let smooth = "lattice.smooth"
        static let fog = "lattice.fog"
    }

    private init() {
        defaults.register(defaults: [
            Key.longitude: 16,
            Key.latitude: 8,
            Key.thickness: 50,
            Key.density: 50,
            Key.depth: 5,
            Key.fov: 90,
            Key.pathRandomness: 7,
            Key.speed: 10,
            Key.texture: 0,
            Key.smooth: false,
            Key.fog: true
        ])
    }

    /// Segments around each torus tube's long way around.
    var longitude: Int {
        get { defaults.integer(forKey: Key.longitude) }
        set { defaults.set(newValue, forKey: Key.longitude) }
    }

    /// Segments around each torus tube's short way around (its cross-section).
    var latitude: Int {
        get { defaults.integer(forKey: Key.latitude) }
        set { defaults.set(newValue, forKey: Key.latitude) }
    }

    /// 0...100, torus tube thickness.
    var thickness: Int {
        get { defaults.integer(forKey: Key.thickness) }
        set { defaults.set(newValue, forKey: Key.thickness) }
    }

    /// 0...100, chance each potential torus slot in a lattice cell is filled.
    var density: Int {
        get { defaults.integer(forKey: Key.density) }
        set { defaults.set(newValue, forKey: Key.density) }
    }

    /// How many lattice cells deep the camera can see (draw distance / far plane).
    var depth: Int {
        get { defaults.integer(forKey: Key.depth) }
        set { defaults.set(newValue, forKey: Key.depth) }
    }

    var fov: Int {
        get { defaults.integer(forKey: Key.fov) }
        set { defaults.set(newValue, forKey: Key.fov) }
    }

    /// 0...10, how often the flight path changes direction at a lattice
    /// cell border (0 = never turns, 10 = turns constantly).
    var pathRandomness: Int {
        get { defaults.integer(forKey: Key.pathRandomness) }
        set { defaults.set(newValue, forKey: Key.pathRandomness) }
    }

    var speed: Int {
        get { defaults.integer(forKey: Key.speed) }
        set { defaults.set(newValue, forKey: Key.speed) }
    }

    /// 0 = plain lit color, 1 = ind (2-texture random), 2 = crystal,
    /// 3 = chrome, 4 = brass, 5 = shiny, 6 = ghostly, 7 = circuit, 8 = dough.
    var texture: Int {
        get { defaults.integer(forKey: Key.texture) }
        set { defaults.set(newValue, forKey: Key.texture) }
    }

    var smooth: Bool {
        get { defaults.bool(forKey: Key.smooth) }
        set { defaults.set(newValue, forKey: Key.smooth) }
    }

    var fog: Bool {
        get { defaults.bool(forKey: Key.fog) }
        set { defaults.set(newValue, forKey: Key.fog) }
    }
}
