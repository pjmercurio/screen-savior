import Foundation

/// Fenêtres Volantes' settings, carried over from the original screensaver
/// (Fenêtres Volantes 1.1, objective-cocoa.org). Defaults and ranges are
/// the original's own, read out of its binary and configure-sheet nib.
///
/// Not carried over: "Display frame per second", "debug mode" and the
/// multi-screen display mode — this app only shows screensavers on the
/// main display.
final class FenetresVolantesSettings {

    static let shared = FenetresVolantesSettings()

    static let windowsRange = 3...14
    static let velocityRange = 1...10
    static let startDelayRange: ClosedRange<Double> = 2...20
    static let backDelayRange: ClosedRange<Double> = 0.2...2

    private let defaults = UserDefaults.standard

    private enum Key {
        static let windowsNumber = "fenetresVolantes.windowsNumber"
        static let velocity = "fenetresVolantes.velocity"
        static let startDelay = "fenetresVolantes.startDelay"
        static let backDelay = "fenetresVolantes.backDelay"
        static let displayGradient = "fenetresVolantes.displayGradient"
        static let backgroundFlies = "fenetresVolantes.backgroundFlies"
        static let realisticReflection = "fenetresVolantes.realisticReflection"
    }

    static let defaultValues: [String: Any] = [
        Key.windowsNumber: 5,
        Key.velocity: 5,
        Key.startDelay: 8.0,
        Key.backDelay: 0.8,
        Key.displayGradient: true,
        Key.backgroundFlies: false,
        Key.realisticReflection: false
    ]

    private init() {
        defaults.register(defaults: Self.defaultValues)
    }

    /// Maximum number of windows that fly (the frontmost ones on screen).
    var windowsNumber: Int {
        get { defaults.integer(forKey: Key.windowsNumber).clamped(to: Self.windowsRange) }
        set { defaults.set(newValue.clamped(to: Self.windowsRange), forKey: Key.windowsNumber) }
    }

    /// 1 (slow) … 10 (fast).
    var velocity: Int {
        get { defaults.integer(forKey: Key.velocity).clamped(to: Self.velocityRange) }
        set { defaults.set(newValue.clamped(to: Self.velocityRange), forKey: Key.velocity) }
    }

    /// Seconds the screen takes to pull back into the 3D scene.
    var startDelay: Double {
        get { defaults.double(forKey: Key.startDelay).clamped(to: Self.startDelayRange) }
        set { defaults.set(newValue.clamped(to: Self.startDelayRange), forKey: Key.startDelay) }
    }

    /// Seconds everything takes to fly back into place on wake.
    var backDelay: Double {
        get { defaults.double(forKey: Key.backDelay).clamped(to: Self.backDelayRange) }
        set { defaults.set(newValue.clamped(to: Self.backDelayRange), forKey: Key.backDelay) }
    }

    /// "Display a gray-to-black gradient in background screen."
    var displayGradient: Bool {
        get { defaults.bool(forKey: Key.displayGradient) }
        set { defaults.set(newValue, forKey: Key.displayGradient) }
    }

    /// "Make fly desktop picture (instead of shrinking it and placing it at
    /// center of screen)."
    var backgroundFlies: Bool {
        get { defaults.bool(forKey: Key.backgroundFlies) }
        set { defaults.set(newValue, forKey: Key.backgroundFlies) }
    }

    var realisticReflection: Bool {
        get { defaults.bool(forKey: Key.realisticReflection) }
        set { defaults.set(newValue, forKey: Key.realisticReflection) }
    }
}

private extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
