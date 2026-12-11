import Foundation

/// Christmas Lights' settings: the blinking pattern, how dark the screen
/// gets, how strongly the bulbs light it, and the bulbs' style and size.
final class ChristmasLightsSettings {

    static let shared = ChristmasLightsSettings()

    enum Pattern: Int, CaseIterable {
        case steady = 0
        case twinkle = 1
        case chase = 2
        case fade = 3

        var title: String {
            switch self {
            case .steady: return "Steady"
            case .twinkle: return "Twinkle"
            case .chase: return "Chase"
            case .fade: return "Slow Fade"
            }
        }
    }

    enum BulbStyle: Int, CaseIterable {
        case c9 = 0
        case tomato = 1
        case mini = 2
        case icicle = 3
        case globe = 4

        /// Bulbs in slim square plastic bases (rather than C-style sockets).
        var isMini: Bool { self == .mini || self == .icicle || self == .globe }
        /// Tomatoes only come in red, so the color choice doesn't apply.
        var hasColorChoice: Bool { self != .tomato }

        var title: String {
            switch self {
            case .c9: return "C9 Glass"
            case .tomato: return "Tomato"
            case .mini: return "Mini"
            case .icicle: return "Icicle"
            case .globe: return "Globe"
            }
        }
    }

    enum BulbColor: Int, CaseIterable {
        case rainbow = 0
        case softWhite = 1
        case red = 2
        case blue = 3
        case green = 4

        var title: String {
            switch self {
            case .rainbow: return "Rainbow"
            case .softWhite: return "Soft White"
            case .red: return "Red"
            case .blue: return "Blue"
            case .green: return "Green"
            }
        }
    }

    static let defaultPattern: Pattern = .fade
    static let defaultBulbColor: BulbColor = .rainbow
    static let defaultBulbStyle: BulbStyle = .icicle
    /// How bright the screen stays underneath the lights (1 = not dimmed).
    static let defaultDim: Float = 0.1
    static let dimRange: ClosedRange<Float> = 0.05...0.8
    static let defaultGlow: Float = 0.85
    static let glowRange: ClosedRange<Float> = 0.25...2.0
    static let defaultBulbSize: Float = 0.8
    static let bulbSizeRange: ClosedRange<Float> = 0.6...1.6

    private let defaults = UserDefaults.standard

    private enum Key {
        static let pattern = "christmasLights.pattern"
        static let bulbStyle = "christmasLights.bulbStyle"
        static let bulbColor = "christmasLights.bulbColor"
        static let dim = "christmasLights.dim"
        static let glow = "christmasLights.glow"
        static let bulbSize = "christmasLights.bulbSize"
    }

    private init() {
        defaults.register(defaults: [
            Key.pattern: Self.defaultPattern.rawValue,
            Key.bulbStyle: Self.defaultBulbStyle.rawValue,
            Key.bulbColor: Self.defaultBulbColor.rawValue,
            Key.dim: Double(Self.defaultDim),
            Key.glow: Double(Self.defaultGlow),
            Key.bulbSize: Double(Self.defaultBulbSize)
        ])
    }

    var pattern: Pattern {
        get { Pattern(rawValue: defaults.integer(forKey: Key.pattern)) ?? Self.defaultPattern }
        set { defaults.set(newValue.rawValue, forKey: Key.pattern) }
    }

    var bulbStyle: BulbStyle {
        get { BulbStyle(rawValue: defaults.integer(forKey: Key.bulbStyle)) ?? Self.defaultBulbStyle }
        set { defaults.set(newValue.rawValue, forKey: Key.bulbStyle) }
    }

    var bulbColor: BulbColor {
        get { BulbColor(rawValue: defaults.integer(forKey: Key.bulbColor)) ?? Self.defaultBulbColor }
        set { defaults.set(newValue.rawValue, forKey: Key.bulbColor) }
    }

    /// Soft white (clear glass, warm filaments) in effect: chosen, and the bulb shape allows it.
    var isSoftWhite: Bool { bulbStyle.hasColorChoice && bulbColor == .softWhite }

    var dim: Float {
        get { Float(defaults.double(forKey: Key.dim)).clamped(to: Self.dimRange) }
        set { defaults.set(Double(newValue.clamped(to: Self.dimRange)), forKey: Key.dim) }
    }

    var glow: Float {
        get { Float(defaults.double(forKey: Key.glow)).clamped(to: Self.glowRange) }
        set { defaults.set(Double(newValue.clamped(to: Self.glowRange)), forKey: Key.glow) }
    }

    var bulbSize: Float {
        get { Float(defaults.double(forKey: Key.bulbSize)).clamped(to: Self.bulbSizeRange) }
        set { defaults.set(Double(newValue.clamped(to: Self.bulbSizeRange)), forKey: Key.bulbSize) }
    }
}

/// Everything about how the lights look, as one value: the saved settings,
/// or the unsaved choices in the Options window's preview.
struct ChristmasLightsLook: Equatable {
    var pattern: ChristmasLightsSettings.Pattern
    var bulbStyle: ChristmasLightsSettings.BulbStyle
    var bulbColor: ChristmasLightsSettings.BulbColor
    var dim: Float
    var glow: Float
    var bulbSize: Float

    var isSoftWhite: Bool { bulbStyle.hasColorChoice && bulbColor == .softWhite }

    init(pattern: ChristmasLightsSettings.Pattern, bulbStyle: ChristmasLightsSettings.BulbStyle,
         bulbColor: ChristmasLightsSettings.BulbColor, dim: Float, glow: Float, bulbSize: Float) {
        self.pattern = pattern
        self.bulbStyle = bulbStyle
        self.bulbColor = bulbColor
        self.dim = dim
        self.glow = glow
        self.bulbSize = bulbSize
    }

    init(_ settings: ChristmasLightsSettings) {
        self.init(pattern: settings.pattern, bulbStyle: settings.bulbStyle, bulbColor: settings.bulbColor,
                  dim: settings.dim, glow: settings.glow, bulbSize: settings.bulbSize)
    }
}

private extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
