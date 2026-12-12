import Foundation

/// Maze's settings, saved in UserDefaults under "maze.*".
final class MazeSettings {

    static let shared = MazeSettings()

    enum WallStyle: String, CaseIterable {
        case brick, stone, hedge

        var title: String {
            switch self {
            case .brick: return "Brick"
            case .stone: return "Stone"
            case .hedge: return "Hedge"
            }
        }
    }

    static let defaultWallStyle = WallStyle.brick
    /// Walking speed; 1 = about a cell and a half a second.
    static let defaultSpeed: Double = 1.0
    static let speedRange: ClosedRange<Double> = 0.3...3.0
    /// Cells along each side of the (square) maze.
    static let defaultSize: Double = 10
    static let sizeRange: ClosedRange<Double> = 5...25
    static let defaultShowsItems = true

    private let defaults = UserDefaults.standard

    private enum Key {
        static let wallStyle = "maze.wallStyle"
        static let speed = "maze.speed"
        static let size = "maze.size"
        static let showsItems = "maze.showsItems"
    }

    private init() {
        defaults.register(defaults: [
            Key.wallStyle: Self.defaultWallStyle.rawValue,
            Key.speed: Self.defaultSpeed,
            Key.size: Self.defaultSize,
            Key.showsItems: Self.defaultShowsItems
        ])
    }

    var wallStyle: WallStyle {
        get { WallStyle(rawValue: defaults.string(forKey: Key.wallStyle) ?? "") ?? Self.defaultWallStyle }
        set { defaults.set(newValue.rawValue, forKey: Key.wallStyle) }
    }

    var speed: Double {
        get { min(max(defaults.double(forKey: Key.speed), Self.speedRange.lowerBound), Self.speedRange.upperBound) }
        set { defaults.set(newValue, forKey: Key.speed) }
    }

    var size: Int {
        get { Int(min(max(defaults.double(forKey: Key.size), Self.sizeRange.lowerBound), Self.sizeRange.upperBound).rounded()) }
        set { defaults.set(Double(newValue), forKey: Key.size) }
    }

    /// Whether the spinning items that flip the view or speed you up appear.
    var showsItems: Bool {
        get { defaults.bool(forKey: Key.showsItems) }
        set { defaults.set(newValue, forKey: Key.showsItems) }
    }
}
