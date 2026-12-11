import Cocoa

/// Flying Objects' settings: which object flies, which way, and how fast,
/// how many, how big, how quickly they fade into the distance and how much
/// they spin. Saved in UserDefaults under "flyingObjects.*".
final class FlyingObjectsSettings {

    static let shared = FlyingObjectsSettings()

    /// What flies: one of the built-in kinds, emojis, every built-in kind
    /// mixed together, or the images in the user's folder.
    enum Choice: Equatable {
        case builtIn(FlyingObjectsKind)
        case emojis
        case mix
        case myImages

        var rawValue: String {
            switch self {
            case .builtIn(let kind): return kind.rawValue
            case .emojis: return "emojis"
            case .mix: return "mix"
            case .myImages: return "myImages"
            }
        }

        init?(rawValue: String) {
            switch rawValue {
            case "emojis": self = .emojis
            case "mix": self = .mix
            case "myImages": self = .myImages
            default:
                guard let kind = FlyingObjectsKind(rawValue: rawValue) else { return nil }
                self = .builtIn(kind)
            }
        }
    }

    enum Direction: String, CaseIterable {
        case towardYou
        case awayFromYou

        var title: String {
            switch self {
            case .towardYou: return "Toward you"
            case .awayFromYou: return "Away from you"
            }
        }
    }

    static let defaultChoice = Choice.builtIn(.stars)
    static let defaultDirection = Direction.towardYou
    /// 1 = the whole depth of the field is crossed in about three seconds.
    static let defaultSpeed: Double = 1.0
    static let speedRange: ClosedRange<Double> = 0.1...4.0
    /// How many objects are in flight at once.
    static let defaultDensity: Double = 500
    static let densityRange: ClosedRange<Double> = 20...2000
    static let defaultSize: Double = 1.0
    static let sizeRange: ClosedRange<Double> = 0.3...4.0
    /// 0 = objects are fully bright however far away; 1 = only the nearest
    /// ones are bright and the rest fade into the background.
    static let defaultFalloff: Double = 0.3
    static let falloffRange: ClosedRange<Double> = 0...1
    /// 0 = no spin; 1 = up to about half a turn a second.
    static let defaultSpin: Double = 0.3
    static let spinRange: ClosedRange<Double> = 0...1
    /// 0 = sharp; 1 = each object trails a long streak behind it.
    static let defaultMotionBlur: Double = 0
    static let motionBlurRange: ClosedRange<Double> = 0...1
    static let defaultBackground = NSColor.black
    /// The emojis that fly when the object is Emojis.
    static let defaultEmojis = "😀🥳😍🤩😎🦄🐶🐱🦊🐼🐸🐙🦋🌈🌸🌻🍕🍩🍓🍉🎈🎉🎁🚀🪐⭐️❤️💎⚡️🔥"

    private let defaults = UserDefaults.standard

    private enum Key {
        static let choice = "flyingObjects.object"
        static let direction = "flyingObjects.direction"
        static let speed = "flyingObjects.speed"
        static let density = "flyingObjects.density"
        static let size = "flyingObjects.size"
        static let falloff = "flyingObjects.falloff"
        static let spin = "flyingObjects.spin"
        static let motionBlur = "flyingObjects.motionBlur"
        static let background = "flyingObjects.background"
        static let emojis = "flyingObjects.emojis"
    }

    private init() {
        defaults.register(defaults: [
            Key.choice: Self.defaultChoice.rawValue,
            Key.direction: Self.defaultDirection.rawValue,
            Key.speed: Self.defaultSpeed,
            Key.density: Self.defaultDensity,
            Key.size: Self.defaultSize,
            Key.falloff: Self.defaultFalloff,
            Key.spin: Self.defaultSpin,
            Key.motionBlur: Self.defaultMotionBlur,
            Key.emojis: Self.defaultEmojis
        ])
    }

    var choice: Choice {
        get { Choice(rawValue: defaults.string(forKey: Key.choice) ?? "") ?? Self.defaultChoice }
        set { defaults.set(newValue.rawValue, forKey: Key.choice) }
    }

    var direction: Direction {
        get { Direction(rawValue: defaults.string(forKey: Key.direction) ?? "") ?? Self.defaultDirection }
        set { defaults.set(newValue.rawValue, forKey: Key.direction) }
    }

    var speed: Double {
        get { defaults.double(forKey: Key.speed).clamped(to: Self.speedRange) }
        set { defaults.set(newValue.clamped(to: Self.speedRange), forKey: Key.speed) }
    }

    var density: Double {
        get { defaults.double(forKey: Key.density).clamped(to: Self.densityRange) }
        set { defaults.set(newValue.clamped(to: Self.densityRange), forKey: Key.density) }
    }

    var size: Double {
        get { defaults.double(forKey: Key.size).clamped(to: Self.sizeRange) }
        set { defaults.set(newValue.clamped(to: Self.sizeRange), forKey: Key.size) }
    }

    var falloff: Double {
        get { defaults.double(forKey: Key.falloff).clamped(to: Self.falloffRange) }
        set { defaults.set(newValue.clamped(to: Self.falloffRange), forKey: Key.falloff) }
    }

    var spin: Double {
        get { defaults.double(forKey: Key.spin).clamped(to: Self.spinRange) }
        set { defaults.set(newValue.clamped(to: Self.spinRange), forKey: Key.spin) }
    }

    var motionBlur: Double {
        get { defaults.double(forKey: Key.motionBlur).clamped(to: Self.motionBlurRange) }
        set { defaults.set(newValue.clamped(to: Self.motionBlurRange), forKey: Key.motionBlur) }
    }

    /// Any text: every emoji in it flies (anything else is ignored).
    var emojis: String {
        get { defaults.string(forKey: Key.emojis) ?? Self.defaultEmojis }
        set { defaults.set(newValue, forKey: Key.emojis) }
    }

    var background: NSColor {
        get {
            guard let values = defaults.array(forKey: Key.background) as? [Double], values.count == 3 else {
                return Self.defaultBackground
            }
            return NSColor(srgbRed: values[0], green: values[1], blue: values[2], alpha: 1)
        }
        set {
            let c = newValue.usingColorSpace(.sRGB) ?? Self.defaultBackground
            defaults.set([Double(c.redComponent), Double(c.greenComponent), Double(c.blueComponent)], forKey: Key.background)
        }
    }
}

private extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
