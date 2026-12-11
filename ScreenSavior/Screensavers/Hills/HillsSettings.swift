import Foundation
import AppKit

/// Hills' own settings, ported from the original screensaver's
/// Defaults.plist. Plain UserDefaults, namespaced like every other
/// module's settings in this app.
final class HillsSettings {

    static let shared = HillsSettings()

    private let defaults = UserDefaults.standard

    private enum Key {
        static let speed = "hills.speed"
        static let lookAhead = "hills.lookAhead"
        static let hillsHeight = "hills.hillsHeight"
        static let cameraHeight = "hills.cameraHeight"
        static let fogDensity = "hills.fogDensity"
        static let fogColorData = "hills.fogColorData"
        static let gridSize = "hills.gridSize"
        static let wireframe = "hills.wireframe"
    }

    private init() {
        defaults.register(defaults: [
            Key.speed: 12.1,
            Key.lookAhead: 5.0,
            Key.hillsHeight: 3.75,
            Key.cameraHeight: 2.0,
            Key.fogDensity: 0.0,
            Key.gridSize: 151,
            Key.wireframe: false
        ])
    }

    var speed: Double {
        get { defaults.double(forKey: Key.speed) }
        set { defaults.set(newValue, forKey: Key.speed) }
    }

    var lookAhead: Double {
        get { defaults.double(forKey: Key.lookAhead) }
        set { defaults.set(newValue, forKey: Key.lookAhead) }
    }

    var hillsHeight: Double {
        get { defaults.double(forKey: Key.hillsHeight) }
        set { defaults.set(newValue, forKey: Key.hillsHeight) }
    }

    var cameraHeight: Double {
        get { defaults.double(forKey: Key.cameraHeight) }
        set { defaults.set(newValue, forKey: Key.cameraHeight) }
    }

    /// 0...1, matching the original's stored-as-percentage (0...100)
    /// value divided by 100. 0 disables fog entirely.
    var fogDensity: Double {
        get { defaults.double(forKey: Key.fogDensity) }
        set { defaults.set(newValue, forKey: Key.fogDensity) }
    }
    
    var fogColor: NSColor {
        get {
            guard let data = defaults.data(forKey: Key.fogColorData),
                  let color = try? NSKeyedUnarchiver.unarchivedObject(ofClass: NSColor.self, from: data) else {
                return .blue
            }
            return color
        }
        set {
            guard let data = try? NSKeyedArchiver.archivedData(withRootObject: newValue, requiringSecureCoding: true) else { return }
            defaults.set(data, forKey: Key.fogColorData)
        }
    }

    var gridSize: Int {
        get { defaults.integer(forKey: Key.gridSize) }
        set { defaults.set(newValue, forKey: Key.gridSize) }
    }

    var wireframe: Bool {
        get { defaults.bool(forKey: Key.wireframe) }
        set { defaults.set(newValue, forKey: Key.wireframe) }
    }
}
