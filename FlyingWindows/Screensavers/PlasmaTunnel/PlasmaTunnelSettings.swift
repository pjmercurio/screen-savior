import Foundation
import simd

/// Plasma Tunnel's own settings, carried over from the original
/// screensaver (Plasma Tunnel v1.4 by awe^fruitz of dojo): wall color, fog
/// color, fog start and "Randomize Settings". Defaults and the fog-start
/// range are the original's own values, read out of its binary and nib.
///
/// The original's fifth option, "Display On All Screens", isn't carried
/// over: this app only ever shows screensavers on the main display.
final class PlasmaTunnelSettings {

    static let shared = PlasmaTunnelSettings()

    static let defaultWallColor = SIMD3<Float>(0.3569, 1.0, 1.0)  // 0x3eb6b6b9, 1, 1
    static let defaultFogColor = SIMD3<Float>(1.0, 0.2941, 1.0)   // 1, 0x3e969698, 1
    static let defaultFogStart: Float = 1.0
    /// The original's fog-start slider range (and the clamp in its setter).
    static let fogStartRange: ClosedRange<Float> = 0.1...8.0
    /// Not in the original (which always flew at 1×) — scales only how
    /// fast the tunnel flies by; caustics and Randomize drift are unchanged.
    static let defaultSpeed: Float = 1.0
    static let speedRange: ClosedRange<Float> = 0.25...3.0

    private let defaults = UserDefaults.standard

    private enum Key {
        static let wallColor = "plasmaTunnel.wallColor"
        static let fogColor = "plasmaTunnel.fogColor"
        static let fogStart = "plasmaTunnel.fogStart"
        static let randomize = "plasmaTunnel.randomize"
        static let speed = "plasmaTunnel.speed"
    }

    private init() {
        defaults.register(defaults: [
            Key.wallColor: Self.array(Self.defaultWallColor),
            Key.fogColor: Self.array(Self.defaultFogColor),
            Key.fogStart: Double(Self.defaultFogStart),
            Key.randomize: false,
            Key.speed: Double(Self.defaultSpeed)
        ])
    }

    var wallColor: SIMD3<Float> {
        get { color(forKey: Key.wallColor, fallback: Self.defaultWallColor) }
        set { defaults.set(Self.array(newValue), forKey: Key.wallColor) }
    }

    var fogColor: SIMD3<Float> {
        get { color(forKey: Key.fogColor, fallback: Self.defaultFogColor) }
        set { defaults.set(Self.array(newValue), forKey: Key.fogColor) }
    }

    /// Eye-space distance where the fog begins (it always ends at 10).
    var fogStart: Float {
        get { Float(defaults.double(forKey: Key.fogStart)).clamped(to: Self.fogStartRange) }
        set { defaults.set(Double(newValue.clamped(to: Self.fogStartRange)), forKey: Key.fogStart) }
    }

    /// "Get a random tunnel appearance as time passes by." — wall color,
    /// fog color and fog start all drift on their own instead.
    var randomize: Bool {
        get { defaults.bool(forKey: Key.randomize) }
        set { defaults.set(newValue, forKey: Key.randomize) }
    }

    /// Flight speed multiplier, 1 = the original's speed.
    var speed: Float {
        get { Float(defaults.double(forKey: Key.speed)).clamped(to: Self.speedRange) }
        set { defaults.set(Double(newValue.clamped(to: Self.speedRange)), forKey: Key.speed) }
    }

    func resetToDefaults() {
        wallColor = Self.defaultWallColor
        fogColor = Self.defaultFogColor
        fogStart = Self.defaultFogStart
        randomize = false
        speed = Self.defaultSpeed
    }

    private func color(forKey key: String, fallback: SIMD3<Float>) -> SIMD3<Float> {
        guard let values = defaults.array(forKey: key) as? [Double], values.count == 3 else { return fallback }
        return SIMD3<Float>(Float(values[0]), Float(values[1]), Float(values[2]))
    }

    private static func array(_ color: SIMD3<Float>) -> [Double] {
        [Double(color.x), Double(color.y), Double(color.z)]
    }
}

private extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
