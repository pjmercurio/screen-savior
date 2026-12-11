import Foundation

/// One-time carry-over of settings saved under the app's old identity.
///
/// The app was once "Flying Windows", with the bundle ID
/// `com.example.FlyingWindows` and its first screensaver stored as
/// `flyingWindows`. On the first launch under the current bundle ID this
/// copies the old preferences across (never overwriting anything already
/// set), then renames the keys and values that changed along with the
/// Bouncing Windows screensaver. Run it before anything reads UserDefaults.
enum SettingsMigration {

    private static let oldDomain = "com.example.FlyingWindows"
    private static let doneKey = "settingsMigratedFromFlyingWindows"

    static func run() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: doneKey) else { return }

        if let old = defaults.persistentDomain(forName: oldDomain),
           Bundle.main.bundleIdentifier != oldDomain {
            for (key, value) in old where defaults.object(forKey: key) == nil {
                defaults.set(value, forKey: key)
            }
        }

        // Bouncing Windows used to be stored as `flyingWindows`.
        let oldPrefix = "flyingWindows.", newPrefix = "bouncingWindows."
        for (key, value) in defaults.dictionaryRepresentation() where key.hasPrefix(oldPrefix) {
            let newKey = newPrefix + key.dropFirst(oldPrefix.count)
            if defaults.object(forKey: newKey) == nil { defaults.set(value, forKey: newKey) }
            defaults.removeObject(forKey: key)
        }
        if defaults.string(forKey: "selectedScreensaver") == "flyingWindows" {
            defaults.set("bouncingWindows", forKey: "selectedScreensaver")
        }

        defaults.set(true, forKey: doneKey)
    }
}
