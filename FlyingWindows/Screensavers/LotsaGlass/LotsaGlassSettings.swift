import Foundation

/// Lotsa Glass' settings, carried over from the original screensaver
/// (LotsaGlass 1.3 from c3.cx, released into the public domain). Keys,
/// defaults and ranges are the
/// original's own, read out of its binary and configure-sheet nib.
final class LotsaGlassSettings {

    static let shared = LotsaGlassSettings()

    static let qualityRange = 0...4
    static let rateRange: ClosedRange<Double> = 0...1

    /// The original's "Clock:" pop-up. The clock's point size is the
    /// screen width divided by `divisor`.
    enum ClockSize: Int, CaseIterable {
        case none, small, medium, large

        var title: String {
            switch self {
            case .none: return "None"
            case .small: return "Small"
            case .medium: return "Medium"
            case .large: return "Large"
            }
        }

        var divisor: CGFloat? {
            switch self {
            case .none: return nil
            case .small: return 40
            case .medium: return 24
            case .large: return 16
            }
        }
    }

    private let defaults = UserDefaults.standard

    private enum Key {
        static let quality = "lotsaGlass.detail"
        static let rate = "lotsaGlass.rate"
        static let clockSize = "lotsaGlass.clockSize"
    }

    static let defaultQuality = 2
    static let defaultRate = 0.5
    static let defaultClockSize = ClockSize.none

    private init() {
        defaults.register(defaults: [
            Key.quality: Self.defaultQuality,
            Key.rate: Self.defaultRate,
            Key.clockSize: Self.defaultClockSize.rawValue
        ])
    }

    /// "Quality" 0 (low) … 4 (high): the glass mesh has 32·quality + 64
    /// segments around and from pole to pole.
    var quality: Int {
        get { defaults.integer(forKey: Key.quality).clamped(to: Self.qualityRange) }
        set { defaults.set(newValue.clamped(to: Self.qualityRange), forKey: Key.quality) }
    }

    /// "Rate of change" 0 (languid) … 1 (hyperactive): each shape holds for
    /// 4 + 100·(1 − rate)² seconds before morphing into the next.
    var rate: Double {
        get { defaults.double(forKey: Key.rate).clamped(to: Self.rateRange) }
        set { defaults.set(newValue.clamped(to: Self.rateRange), forKey: Key.rate) }
    }

    var clockSize: ClockSize {
        get { ClockSize(rawValue: defaults.integer(forKey: Key.clockSize)) ?? Self.defaultClockSize }
        set { defaults.set(newValue.rawValue, forKey: Key.clockSize) }
    }
}

private extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
