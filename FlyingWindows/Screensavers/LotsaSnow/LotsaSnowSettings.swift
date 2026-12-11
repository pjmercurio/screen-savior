import Foundation

/// Lotsa Snow's settings, carried over from the original screensaver
/// (LotsaSnow 1.6 from c3.cx, released into the public domain). Defaults
/// and ranges are the original's own, read out of its binary and
/// configure-sheet nib.
final class LotsaSnowSettings {

    static let shared = LotsaSnowSettings()

    static let growthRateRange: ClosedRange<Double> = 0...1
    static let desktopFadeRange: ClosedRange<Double> = 0...1

    /// The original's "Clock:" pop-up. The clock's point size is the
    /// screen width divided by `divisor`.
    enum ClockSize: Int, CaseIterable {
        case none, small, medium, big

        var title: String {
            switch self {
            case .none: return "None"
            case .small: return "Small"
            case .medium: return "Medium"
            case .big: return "Big"
            }
        }

        var divisor: CGFloat? {
            switch self {
            case .none: return nil
            case .small: return 40
            case .medium: return 24
            case .big: return 16
            }
        }
    }

    /// An RGB colour, as the original's colour wells stored them.
    struct Color: Equatable {
        var red: Double
        var green: Double
        var blue: Double

        var simd: SIMD3<Float> { SIMD3(Float(red), Float(green), Float(blue)) }
    }

    private let defaults = UserDefaults.standard

    private enum Key {
        static let growthRate = "lotsaSnow.growthRate"
        static let topColor = "lotsaSnow.topColor"
        static let bottomColor = "lotsaSnow.bottomColor"
        static let glareColor = "lotsaSnow.glareColor"
        static let useDesktop = "lotsaSnow.useDesktop"
        static let desktopFade = "lotsaSnow.desktopFade"
        static let clockSize = "lotsaSnow.clockSize"
    }

    static let defaultGrowthRate = 0.5
    static let defaultTopColor = Color(red: 0.6, green: 0.7, blue: 1.0)
    static let defaultBottomColor = Color(red: 0.2, green: 0.3, blue: 0.6)
    static let defaultGlareColor = Color(red: 0.6, green: 0.6, blue: 0.6)
    static let defaultUseDesktop = false
    static let defaultDesktopFade = 0.25
    static let defaultClockSize = ClockSize.none

    private init() {
        defaults.register(defaults: [
            Key.growthRate: Self.defaultGrowthRate,
            Key.topColor: Self.components(Self.defaultTopColor),
            Key.bottomColor: Self.components(Self.defaultBottomColor),
            Key.glareColor: Self.components(Self.defaultGlareColor),
            Key.useDesktop: Self.defaultUseDesktop,
            Key.desktopFade: Self.defaultDesktopFade,
            Key.clockSize: Self.defaultClockSize.rawValue
        ])
    }

    /// "Growth rate" 0 (low) … 1 (high): the flakes grow at
    /// 100 + 4000·rate² steps per second, so more of them fall.
    var growthRate: Double {
        get { defaults.double(forKey: Key.growthRate).clamped(to: Self.growthRateRange) }
        set { defaults.set(newValue.clamped(to: Self.growthRateRange), forKey: Key.growthRate) }
    }

    /// The sky gradient's colour at the top of the screen.
    var topColor: Color {
        get { color(forKey: Key.topColor) ?? Self.defaultTopColor }
        set { defaults.set(Self.components(newValue), forKey: Key.topColor) }
    }

    /// The sky gradient's colour at the bottom of the screen.
    var bottomColor: Color {
        get { color(forKey: Key.bottomColor) ?? Self.defaultBottomColor }
        set { defaults.set(Self.components(newValue), forKey: Key.bottomColor) }
    }

    /// The glow spreading from the top-right corner.
    var glareColor: Color {
        get { color(forKey: Key.glareColor) ?? Self.defaultGlareColor }
        set { defaults.set(Self.components(newValue), forKey: Key.glareColor) }
    }

    /// "Snow falling on desktop": the snow falls over a dimmed screenshot
    /// of the desktop instead of the coloured sky (needs Screen Recording).
    var useDesktop: Bool {
        get { defaults.bool(forKey: Key.useDesktop) }
        set { defaults.set(newValue, forKey: Key.useDesktop) }
    }

    /// "Fade down" 0 (dark) … 1 (normal): how bright the desktop stays
    /// behind the snow.
    var desktopFade: Double {
        get { defaults.double(forKey: Key.desktopFade).clamped(to: Self.desktopFadeRange) }
        set { defaults.set(newValue.clamped(to: Self.desktopFadeRange), forKey: Key.desktopFade) }
    }

    var clockSize: ClockSize {
        get { ClockSize(rawValue: defaults.integer(forKey: Key.clockSize)) ?? Self.defaultClockSize }
        set { defaults.set(newValue.rawValue, forKey: Key.clockSize) }
    }

    private func color(forKey key: String) -> Color? {
        guard let values = defaults.array(forKey: key) as? [Double], values.count == 3 else { return nil }
        return Color(red: values[0].clamped(to: 0...1), green: values[1].clamped(to: 0...1),
                     blue: values[2].clamped(to: 0...1))
    }

    private static func components(_ color: Color) -> [Double] {
        [color.red, color.green, color.blue]
    }
}

private extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
