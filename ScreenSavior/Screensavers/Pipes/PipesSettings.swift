import Foundation

/// Pipes' settings: growth speed, how many pipes grow at once, how long a
/// scene runs before it fades out and starts over, and the joint style
/// (smooth elbows like the reference video, ball joints, or a random mix),
/// and "3D Review" — turning the finished structure 270° before starting over.
final class PipesSettings {

    static let shared = PipesSettings()

    enum JointStyle: Int, CaseIterable {
        case elbows = 0
        case balls = 1
        case mixed = 2

        var title: String {
            switch self {
            case .elbows: return "Elbows"
            case .balls: return "Ball Joints"
            case .mixed: return "Mixed"
            }
        }
    }

    static let defaultSpeed: Float = 1.0
    static let speedRange: ClosedRange<Float> = 0.25...3.0
    static let defaultPipeCount = 1
    static let pipeCountRange: ClosedRange<Int> = 1...6
    static let defaultSceneDuration: Double = 30
    static let sceneDurationRange: ClosedRange<Double> = 10...120
    static let defaultJointStyle: JointStyle = .elbows
    static let defaultReview3D = false

    private let defaults = UserDefaults.standard

    private enum Key {
        static let speed = "pipes.speed"
        static let pipeCount = "pipes.pipeCount"
        static let sceneDuration = "pipes.sceneDuration"
        static let jointStyle = "pipes.jointStyle"
        static let review3D = "pipes.review3D"
    }

    private init() {
        defaults.register(defaults: [
            Key.speed: Double(Self.defaultSpeed),
            Key.pipeCount: Self.defaultPipeCount,
            Key.sceneDuration: Self.defaultSceneDuration,
            Key.jointStyle: Self.defaultJointStyle.rawValue,
            Key.review3D: Self.defaultReview3D
        ])
    }

    /// Growth speed multiplier; 1× ≈ thirteen grid cells per second.
    var speed: Float {
        get { Float(defaults.double(forKey: Key.speed)).clamped(to: Self.speedRange) }
        set { defaults.set(Double(newValue.clamped(to: Self.speedRange)), forKey: Key.speed) }
    }

    /// How many pipes grow at the same time.
    var pipeCount: Int {
        get { defaults.integer(forKey: Key.pipeCount).clamped(to: Self.pipeCountRange) }
        set { defaults.set(newValue.clamped(to: Self.pipeCountRange), forKey: Key.pipeCount) }
    }

    /// Seconds before the scene fades to black and starts over.
    var sceneDuration: Double {
        get { defaults.double(forKey: Key.sceneDuration).clamped(to: Self.sceneDurationRange) }
        set { defaults.set(newValue.clamped(to: Self.sceneDurationRange), forKey: Key.sceneDuration) }
    }

    /// When a scene is done, turn the finished structure 270° in 3D before fading out.
    var review3D: Bool {
        get { defaults.bool(forKey: Key.review3D) }
        set { defaults.set(newValue, forKey: Key.review3D) }
    }

    var jointStyle: JointStyle {
        get { JointStyle(rawValue: defaults.integer(forKey: Key.jointStyle)) ?? Self.defaultJointStyle }
        set { defaults.set(newValue.rawValue, forKey: Key.jointStyle) }
    }
}

private extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
