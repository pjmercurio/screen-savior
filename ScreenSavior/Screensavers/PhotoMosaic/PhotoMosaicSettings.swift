import Foundation

/// Photo Mosaic's settings.
final class PhotoMosaicSettings {

    static let shared = PhotoMosaicSettings()

    static let tilesAcrossRange = 30...120
    static let tintRange: ClosedRange<Double> = 0...1
    static let speedRange: ClosedRange<Double> = 0.5...2
    /// Up to four GPU texture arrays' worth of thumbnails (2,048 each).
    static let databaseSizeRange = 500...8000
    static let databaseSizeStep = 500

    static let defaultTilesAcross = 60
    static let defaultTint = 0.3
    static let defaultSpeed = 1.0
    static let defaultDatabaseSize = 2000

    private let defaults = UserDefaults.standard

    private enum Key {
        static let tilesAcross = "photoMosaic.tilesAcross"
        static let tint = "photoMosaic.tint"
        static let speed = "photoMosaic.speed"
        static let databaseSize = "photoMosaic.databaseSize"
    }

    private init() {
        defaults.register(defaults: [
            Key.tilesAcross: Self.defaultTilesAcross,
            Key.tint: Self.defaultTint,
            Key.speed: Self.defaultSpeed,
            Key.databaseSize: Self.defaultDatabaseSize
        ])
    }

    /// How many tiles across (and down — every tile has the screen's shape,
    /// so the grid is square in tiles) each mosaic has.
    var tilesAcross: Int {
        get { defaults.integer(forKey: Key.tilesAcross).clamped(to: Self.tilesAcrossRange) }
        set { defaults.set(newValue.clamped(to: Self.tilesAcrossRange), forKey: Key.tilesAcross) }
    }

    /// 0 shows each tile photo exactly as it is; 1 shifts its average colour
    /// all the way to the colour of the patch it stands in for.
    var tint: Double {
        get { defaults.double(forKey: Key.tint).clamped(to: Self.tintRange) }
        set { defaults.set(newValue.clamped(to: Self.tintRange), forKey: Key.tint) }
    }

    /// How many photos the database samples from the library (the variety
    /// of tiles to choose from).
    var databaseSize: Int {
        get { defaults.integer(forKey: Key.databaseSize).clamped(to: Self.databaseSizeRange) }
        set { defaults.set(newValue.clamped(to: Self.databaseSizeRange), forKey: Key.databaseSize) }
    }

    /// Multiplies the pace of the whole cycle (hold, zoom, dissolve).
    var speed: Double {
        get { defaults.double(forKey: Key.speed).clamped(to: Self.speedRange) }
        set { defaults.set(newValue.clamped(to: Self.speedRange), forKey: Key.speed) }
    }
}

private extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
