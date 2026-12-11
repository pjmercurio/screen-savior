import Foundation

/// App-wide settings, shared across all screensaver modules. Each
/// module's own settings (e.g. Photo Tower's tile count) live in that
/// module's own settings type instead — see `PhotoTowerSettings`.
final class AppSettings {

    static let shared = AppSettings()

    private let defaults = UserDefaults.standard

    private enum Key {
        static let idleTimeoutSeconds = "idleTimeoutSeconds"
        static let selectedScreensaver = "selectedScreensaver"
        static let randomScreensaver = "randomScreensaver"
    }

    private init() {
        defaults.register(defaults: [
            Key.idleTimeoutSeconds: 300.0, // 5 minutes
            Key.selectedScreensaver: ScreensaverKind.bouncingWindows.rawValue,
            Key.randomScreensaver: false
        ])
    }

    var idleTimeoutSeconds: TimeInterval {
        get { defaults.double(forKey: Key.idleTimeoutSeconds) }
        set { defaults.set(newValue, forKey: Key.idleTimeoutSeconds) }
    }

    var selectedScreensaver: ScreensaverKind {
        get {
            let raw = defaults.string(forKey: Key.selectedScreensaver) ?? ScreensaverKind.bouncingWindows.rawValue
            guard let kind = ScreensaverKind(rawValue: raw), !kind.isHidden else { return .bouncingWindows }
            return kind
        }
        set { defaults.set(newValue.rawValue, forKey: Key.selectedScreensaver) }
    }

    /// When on, each screensaver session picks a random module instead of
    /// `selectedScreensaver` (which is kept, so turning Random back off
    /// restores the last specific choice).
    var randomScreensaver: Bool {
        get { defaults.bool(forKey: Key.randomScreensaver) }
        set { defaults.set(newValue, forKey: Key.randomScreensaver) }
    }

    /// Run the screensaver on every connected display (each showing its
    /// own copy of the same screensaver). Always on: the menu no longer
    /// offers a main-display-only mode, and any old saved choice is ignored.
    var allDisplays: Bool { true }
}
