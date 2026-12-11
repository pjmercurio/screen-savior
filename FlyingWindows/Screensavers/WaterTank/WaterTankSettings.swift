import Foundation

/// Water Tank's settings: how long the tank takes to fill, how many fish
/// swim in once it's full, and how the water looks.
final class WaterTankSettings {

    static let shared = WaterTankSettings()

    /// Seconds from empty to full.
    static let defaultFillTime: Float = 60
    static let fillTimeRange: ClosedRange<Float> = 20...300
    /// How full the tank gets: 1 is the top of the screen.
    static let defaultFillLevel: Float = 1.0
    static let fillLevelRange: ClosedRange<Float> = 0.2...1.0
    /// Fish that swim in once the tank is full.
    static let defaultFishCount = 8
    static let fishCountRange: ClosedRange<Int> = 0...20
    static let defaultCaustics: Float = 1.0
    static let causticsRange: ClosedRange<Float> = 0...2
    static let defaultTint: Float = 0.4
    static let tintRange: ClosedRange<Float> = 0...1

    /// Which fish swim in: one of `FishSource`'s values, or the name of an
    /// extra source (see `WaterTankFishSources.extra`).
    enum FishSource {
        static let all = "all"
        static let builtIn = "builtIn"
        static let custom = "custom"
    }

    private let defaults = UserDefaults.standard

    private enum Key {
        static let fillTime = "waterTank.fillTime"
        static let fillLevel = "waterTank.fillLevel"
        static let fishCount = "waterTank.fishCount"
        static let fishSource = "waterTank.fishSource"
        static let caustics = "waterTank.caustics"
        static let tint = "waterTank.tint"
    }

    private init() {
        defaults.register(defaults: [
            Key.fillTime: Double(Self.defaultFillTime),
            Key.fillLevel: Double(Self.defaultFillLevel),
            Key.fishCount: Self.defaultFishCount,
            Key.fishSource: FishSource.all,
            Key.caustics: Double(Self.defaultCaustics),
            Key.tint: Double(Self.defaultTint)
        ])
    }

    var fillTime: Float {
        get { Float(defaults.double(forKey: Key.fillTime)).clamped(to: Self.fillTimeRange) }
        set { defaults.set(Double(newValue.clamped(to: Self.fillTimeRange)), forKey: Key.fillTime) }
    }

    var fillLevel: Float {
        get { Float(defaults.double(forKey: Key.fillLevel)).clamped(to: Self.fillLevelRange) }
        set { defaults.set(Double(newValue.clamped(to: Self.fillLevelRange)), forKey: Key.fillLevel) }
    }

    var fishCount: Int {
        get { defaults.integer(forKey: Key.fishCount).clamped(to: Self.fishCountRange) }
        set { defaults.set(newValue.clamped(to: Self.fishCountRange), forKey: Key.fishCount) }
    }

    var fishSource: String {
        get { defaults.string(forKey: Key.fishSource) ?? FishSource.all }
        set { defaults.set(newValue, forKey: Key.fishSource) }
    }

    var caustics: Float {
        get { Float(defaults.double(forKey: Key.caustics)).clamped(to: Self.causticsRange) }
        set { defaults.set(Double(newValue.clamped(to: Self.causticsRange)), forKey: Key.caustics) }
    }

    var tint: Float {
        get { Float(defaults.double(forKey: Key.tint)).clamped(to: Self.tintRange) }
        set { defaults.set(Double(newValue.clamped(to: Self.tintRange)), forKey: Key.tint) }
    }
}

private extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
