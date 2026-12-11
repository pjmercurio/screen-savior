import Foundation

/// 3D Photos' settings, after the original MovingPhotos3D's options
/// (Adjust and Shapes tabs), with its ranges and defaults.
final class MovingPhotos3DSettings {

    static let shared = MovingPhotos3DSettings()

    static let moveTimeRange: ClosedRange<Double> = 0.5...8
    static let gridSizeRange = 2...10
    static let maxInAirRange = 1...601
    static let qualityRange = 0...4

    static let defaultMoveTime = 2.0
    static let defaultGridSize = 6
    static let defaultMaxInAir = 201
    static let defaultQuality = 2
    static let defaultText = "Hello, Photos"

    enum PhotoSource: Int {
        case photosLibrary, folder
    }

    private let defaults = UserDefaults.standard

    private enum Key {
        static let moveTime = "movingPhotos3D.moveTime"
        static let gridSize = "movingPhotos3D.gridSize"
        static let maxInAir = "movingPhotos3D.maxInAir"
        static let quality = "movingPhotos3D.quality"
        static let text = "movingPhotos3D.text"
        static let excludedShapes = "movingPhotos3D.excludedShapes"
        static let photoSource = "movingPhotos3D.photoSource"
        static let folderBookmark = "movingPhotos3D.folderBookmark"
        static let backgroundBookmark = "movingPhotos3D.backgroundBookmark"
    }

    private init() {
        defaults.register(defaults: [
            Key.moveTime: Self.defaultMoveTime,
            Key.gridSize: Self.defaultGridSize,
            Key.maxInAir: Self.defaultMaxInAir,
            Key.quality: Self.defaultQuality,
            Key.text: Self.defaultText,
            Key.excludedShapes: [String](),
            Key.photoSource: PhotoSource.photosLibrary.rawValue
        ])
    }

    /// Seconds each photo takes to fly to its place ("Fast" … "Slow").
    var moveTime: Double {
        get { defaults.double(forKey: Key.moveTime).clamped(to: Self.moveTimeRange) }
        set { defaults.set(newValue.clamped(to: Self.moveTimeRange), forKey: Key.moveTime) }
    }

    /// "Fewer Photos" … "Many": photos are 1/gridSize of the screen wide,
    /// and shapes use about gridSize³ of them.
    var gridSize: Int {
        get { defaults.integer(forKey: Key.gridSize).clamped(to: Self.gridSizeRange) }
        set { defaults.set(newValue.clamped(to: Self.gridSizeRange), forKey: Key.gridSize) }
    }

    /// "Move Few at Once" … "Many": the most photos in flight together.
    var maxInAir: Int {
        get { defaults.integer(forKey: Key.maxInAir).clamped(to: Self.maxInAirRange) }
        set { defaults.set(newValue.clamped(to: Self.maxInAirRange), forKey: Key.maxInAir) }
    }

    /// "Lower Quality" … "Higher": photos are loaded at 64·2^quality pixels.
    var quality: Int {
        get { defaults.integer(forKey: Key.quality).clamped(to: Self.qualityRange) }
        set { defaults.set(newValue.clamped(to: Self.qualityRange), forKey: Key.quality) }
    }

    var maxImagePixelSize: Int { 64 << quality }

    /// What "Photos form words" spells; several, separated by commas.
    var text: String {
        get { defaults.string(forKey: Key.text) ?? Self.defaultText }
        set { defaults.set(newValue, forKey: Key.text) }
    }

    /// Shapes turned off on the Shapes list, by `MovingPhotos3DShape.id`.
    var excludedShapes: Set<String> {
        get { Set(defaults.stringArray(forKey: Key.excludedShapes) ?? []) }
        set { defaults.set(Array(newValue).sorted(), forKey: Key.excludedShapes) }
    }

    var photoSource: PhotoSource {
        get { PhotoSource(rawValue: defaults.integer(forKey: Key.photoSource)) ?? .photosLibrary }
        set { defaults.set(newValue.rawValue, forKey: Key.photoSource) }
    }

    var folderBookmark: Data? {
        get { defaults.data(forKey: Key.folderBookmark) }
        set { defaults.set(newValue, forKey: Key.folderBookmark) }
    }

    /// The original's "Choose Background…": an image shown behind the photos.
    var backgroundBookmark: Data? {
        get { defaults.data(forKey: Key.backgroundBookmark) }
        set { defaults.set(newValue, forKey: Key.backgroundBookmark) }
    }

    static func resolve(_ bookmark: Data?) -> URL? {
        guard let bookmark else { return nil }
        var stale = false
        return try? URL(resolvingBookmarkData: bookmark, options: [.withSecurityScope], relativeTo: nil,
                        bookmarkDataIsStale: &stale)
    }
}

private extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
