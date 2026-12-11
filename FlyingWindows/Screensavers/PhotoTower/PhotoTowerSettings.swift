import Foundation
import CoreGraphics

/// Photo Tower's own settings. Plain UserDefaults now that this runs as a
/// normal app (not a screensaver plugin) — no more ScreenSaverDefaults
/// cross-process caching or Tahoe multi-instance workarounds needed.
/// Keys are namespaced with "photoTower." since UserDefaults.standard is
/// now shared across every screensaver module in this app.
final class PhotoTowerSettings {

    enum PhotoSource: String {
        case folder
        case photosLibrary
    }

    static let shared = PhotoTowerSettings()

    private let defaults = UserDefaults.standard

    private enum Key {
        static let tileCount = "photoTower.tileCount"
        static let photoSize = "photoTower.photoSize"
        static let speedMultiplier = "photoTower.speedMultiplier"
        static let photoFolderBookmark = "photoTower.photoFolderBookmark"
        static let photoSource = "photoTower.photoSource"
    }

    private init() {
        defaults.register(defaults: [
            Key.tileCount: 60,
            Key.photoSize: 90.0,
            Key.speedMultiplier: 1.0,
            Key.photoSource: PhotoSource.folder.rawValue
        ])
    }

    /// Where Photo Tower draws its tile images from. Defaults to `.folder`
    /// so existing setups (a bookmarked folder, or none yet) keep working
    /// unchanged.
    var photoSource: PhotoSource {
        get {
            let raw = defaults.string(forKey: Key.photoSource) ?? PhotoSource.folder.rawValue
            return PhotoSource(rawValue: raw) ?? .folder
        }
        set { defaults.set(newValue.rawValue, forKey: Key.photoSource) }
    }

    /// Total number of photo tiles used to build the tower (also the pool
    /// size drawn from free-flying tiles between formations).
    var tileCount: Int {
        get { defaults.integer(forKey: Key.tileCount) }
        set { defaults.set(newValue, forKey: Key.tileCount) }
    }

    /// Width, in points, of each photo tile (height follows the same 4:3
    /// aspect ratio). Larger tiles also request a higher-resolution
    /// thumbnail from `PhotoLibraryProvider` so they stay sharp instead of
    /// just upscaling a blurrier image — see `PhotoTowerOverlayView`.
    var photoSize: CGFloat {
        get { CGFloat(defaults.double(forKey: Key.photoSize)) }
        set { defaults.set(Double(newValue), forKey: Key.photoSize) }
    }

    var speedMultiplier: CGFloat {
        get { CGFloat(defaults.double(forKey: Key.speedMultiplier)) }
        set { defaults.set(Double(newValue), forKey: Key.speedMultiplier) }
    }

    /// Security-scoped bookmark for the user-chosen photo folder. `nil`
    /// until they've picked one in Options.
    var photoFolderBookmark: Data? {
        get { defaults.data(forKey: Key.photoFolderBookmark) }
        set { defaults.set(newValue, forKey: Key.photoFolderBookmark) }
    }
}
