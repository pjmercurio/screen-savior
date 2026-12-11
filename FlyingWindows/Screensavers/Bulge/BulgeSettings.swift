import Foundation
import CoreGraphics

/// Bulge's own settings, namespaced with "bulge." — see `PhotoTowerSettings`
/// for the same pattern.
final class BulgeSettings {

    static let shared = BulgeSettings()

    private let defaults = UserDefaults.standard

    private enum Key {
        static let bulgeSize = "bulge.bulgeSize"
        static let bulgeAmount = "bulge.bulgeAmount"
        static let speedMultiplier = "bulge.speedMultiplier"
    }

    private init() {
        defaults.register(defaults: [
            Key.bulgeSize: 140.0,
            Key.bulgeAmount: 0.5,
            Key.speedMultiplier: 1.0
        ])
    }

    /// Radius, in points, of the lens-like bulge distortion.
    var bulgeSize: CGFloat {
        get { CGFloat(defaults.double(forKey: Key.bulgeSize)) }
        set { defaults.set(Double(newValue), forKey: Key.bulgeSize) }
    }

    /// How strongly the screenshot bulges outward — `CIBumpDistortion`'s
    /// `inputScale`, from barely-there (near 0) to a full dome (1).
    var bulgeAmount: CGFloat {
        get { CGFloat(defaults.double(forKey: Key.bulgeAmount)) }
        set { defaults.set(Double(newValue), forKey: Key.bulgeAmount) }
    }

    var speedMultiplier: CGFloat {
        get { CGFloat(defaults.double(forKey: Key.speedMultiplier)) }
        set { defaults.set(Double(newValue), forKey: Key.speedMultiplier) }
    }
}
