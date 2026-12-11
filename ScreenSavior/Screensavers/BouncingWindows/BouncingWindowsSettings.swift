import Cocoa

/// Bouncing Windows' own settings. Keys are namespaced with
/// "bouncingWindows." since UserDefaults.standard is shared across every
/// screensaver module in this app — see `PhotoTowerSettings` for the same
/// pattern.
final class BouncingWindowsSettings {

    enum BackgroundMode: String {
        case desktop
        case color
    }

    static let shared = BouncingWindowsSettings()

    private let defaults = UserDefaults.standard

    private enum Key {
        static let speedMultiplier = "bouncingWindows.speedMultiplier"
        static let backgroundMode = "bouncingWindows.backgroundMode"
        static let backgroundColor = "bouncingWindows.backgroundColor"
    }

    private init() {
        defaults.register(defaults: [
            Key.speedMultiplier: 1.0,
            Key.backgroundMode: BackgroundMode.desktop.rawValue
        ])
    }

    var speedMultiplier: CGFloat {
        get { CGFloat(defaults.double(forKey: Key.speedMultiplier)) }
        set { defaults.set(Double(newValue), forKey: Key.speedMultiplier) }
    }

    var backgroundMode: BackgroundMode {
        get {
            let raw = defaults.string(forKey: Key.backgroundMode) ?? BackgroundMode.desktop.rawValue
            return BackgroundMode(rawValue: raw) ?? .desktop
        }
        set { defaults.set(newValue.rawValue, forKey: Key.backgroundMode) }
    }

    /// Solid backdrop color used when `backgroundMode == .color`. Falls
    /// back to black until the user picks one.
    var backgroundColor: NSColor {
        get {
            guard let data = defaults.data(forKey: Key.backgroundColor),
                  let color = try? NSKeyedUnarchiver.unarchivedObject(ofClass: NSColor.self, from: data) else {
                return .black
            }
            return color
        }
        set {
            guard let data = try? NSKeyedArchiver.archivedData(withRootObject: newValue, requiringSecureCoding: true) else { return }
            defaults.set(data, forKey: Key.backgroundColor)
        }
    }
}
