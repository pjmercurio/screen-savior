import Cocoa

/// Identifies each available screensaver module. Add a case here (and
/// register the module in `ScreensaverRegistry`) to add a new one.
enum ScreensaverKind: String, CaseIterable {
    case bouncingWindows
    case photoTower
    case bulge
    case lotsaWater
    case hills
    case lattice
    case plasmaTunnel
    case fenetresVolantes
    case lotsaGlass
    case lotsaSnow
    case photoMosaic
    case movingPhotos3D
    case pipes
    case christmasLights
    case waterTank
    case flyingObjects
    case maze
    case jetSetter

    var displayName: String {
        switch self {
        case .bouncingWindows: return "Bouncing Windows"
        case .photoTower: return "Photo Tower"
        case .bulge: return "Bulge"
        case .lotsaWater: return "Lotsa Water"
        case .hills: return "Hills"
        case .lattice: return "Lattice"
        case .plasmaTunnel: return "Plasma Tunnel"
        case .fenetresVolantes: return "Fenêtres Volantes"
        case .lotsaGlass: return "Lotsa Glass"
        case .lotsaSnow: return "Lotsa Snow"
        case .photoMosaic: return "Photo Mosaic"
        case .movingPhotos3D: return "3D Photos"
        case .pipes: return "Pipes"
        case .christmasLights: return "Christmas Lights"
        case .waterTank: return "Water Tank"
        case .flyingObjects: return "Flying Objects"
        case .maze: return "Maze"
        case .jetSetter: return "Jet Setter"
        }
    }

    /// SF Symbol shown next to this screensaver's entry in the menu bar's
    /// Screensaver submenu.
    var menuIconSymbolName: String {
        switch self {
        case .bouncingWindows: return "macwindow.on.rectangle"
        case .photoTower: return "square.stack.3d.up"
        case .bulge: return "dot.arrowtriangles.up.right.down.left.circle"
        case .lotsaWater: return "drop"
        case .hills: return "mountain.2"
        case .lattice: return "circles.hexagongrid"
        case .plasmaTunnel: return "scope"
        case .fenetresVolantes: return "rectangle.3.group"
        case .lotsaGlass: return "drop.halffull"
        case .lotsaSnow: return "snowflake"
        case .photoMosaic: return "square.grid.3x3.square"
        case .movingPhotos3D: return "cube.transparent"
        case .pipes: return "point.3.connected.trianglepath.dotted"
        case .christmasLights: return "lightbulb.led"
        case .waterTank: return "spigot"
        case .flyingObjects: return "sparkles"
        case .maze: return "square.grid.3x3.middle.filled"
        case .jetSetter: return "airplane.circle"
        }
    }

    /// Hidden for now: left out of the menu and the random pick, and never
    /// used even if it was the saved choice. The module itself stays.
    /// Jet Setter is listed once the Jet Setter app has installed its screen saver.
    var isHidden: Bool { self == .photoTower || (self == .jetSetter && !JetSetterScreensaver.isInstalled) }

    /// The screensavers offered in the menu and picked from at random.
    static var visibleCases: [ScreensaverKind] { allCases.filter { !$0.isHidden } }

    /// A custom icon from the asset catalog (a one-color template image, so it
    /// tints like the SF Symbols), for screensavers no symbol suits; nil to use
    /// `menuIconSymbolName`.
    var menuIconImageName: String? {
        switch self {
        case .bouncingWindows: return "BouncingWindowsMenuIcon"
        case .pipes: return "PipesMenuIcon"
        case .christmasLights: return "ChristmasLightsMenuIcon"
        case .plasmaTunnel: return "PlasmaTunnelMenuIcon"
        case .bulge: return "BulgeMenuIcon"
        case .lotsaGlass: return "LotsaGlassMenuIcon"
        case .lotsaWater: return "LotsaWaterMenuIcon"
        case .movingPhotos3D: return "MovingPhotos3DMenuIcon"
        default: return nil
        }
    }

    /// The icon shown next to this screensaver in the menu.
    var menuIcon: NSImage? {
        if let name = menuIconImageName, let image = NSImage(named: name) {
            image.isTemplate = true
            image.accessibilityDescription = displayName
            return image
        }
        let symbol = NSImage(systemSymbolName: menuIconSymbolName, accessibilityDescription: displayName)
        if let pointSize = menuIconPointSize {
            return symbol?.withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: pointSize, weight: .regular))
        }
        return symbol
    }

    /// Symbols that look small next to the others are drawn at this size
    /// instead of the menu's default (about 13 pt).
    private var menuIconPointSize: CGFloat? {
        switch self {
        case .lotsaSnow: return 15.5
        default: return nil
        }
    }
}

enum ScreensaverError: Error {
    /// Thrown when there's nothing meaningful to show (e.g. no windows
    /// found to capture) — the caller should just quietly stop rather
    /// than show an empty overlay.
    case nothingToShow
}

/// A single "screensaver": something that can be plugged into the shared
/// overlay/idle-trigger/wake-detection machinery in `AppDelegate`.
///
/// View creation and async setup are deliberately separate methods.
/// `makeOverlayView` is synchronous and must be called on the main thread
/// (it only constructs plain AppKit/CALayer objects). `configureAndStart`
/// does whatever async work the screensaver needs (capturing windows,
/// loading photos, etc.) and then configures the already-created view —
/// keeping NSView/CALayer construction itself off of background threads.
protocol Screensaver: AnyObject {
    var kind: ScreensaverKind { get }
    var hasConfigureSheet: Bool { get }
    /// Whether this screensaver needs Screen Recording access (i.e. it
    /// captures anything via ScreenCaptureKit). `AppDelegate` only prompts
    /// for the permission when the selected screensaver actually needs it.
    var needsScreenRecordingPermission: Bool { get }

    func makeConfigureWindow(onSave: @escaping () -> Void) -> NSWindow?

    func makeOverlayView(frame: NSRect) -> ScreensaverOverlayView

    func configureAndStart(_ view: ScreensaverOverlayView, screen: NSScreen) async throws

    /// Whether everything this screensaver needs beyond permissions is in
    /// place (e.g. Photo Mosaic's photo database). Random mode skips
    /// screensavers that aren't ready.
    var isReadyToShow: Bool { get }
}

extension Screensaver {
    var isReadyToShow: Bool { true }
}

/// Central registry mapping each `ScreensaverKind` to its module instance.
/// Add a new case to `ScreensaverKind` and register it here to add a
/// screensaver.
enum ScreensaverRegistry {
    static let all: [ScreensaverKind: Screensaver] = [
        .bouncingWindows: BouncingWindowsScreensaver(),
        .photoTower: PhotoTowerScreensaver(),
        .bulge: BulgeScreensaver(),
        .lotsaWater: LotsaWaterScreensaver(),
        .hills: HillsScreensaver(),
        .lattice: LatticeScreensaver(),
        .plasmaTunnel: PlasmaTunnelScreensaver(),
        .fenetresVolantes: FenetresVolantesScreensaver(),
        .lotsaGlass: LotsaGlassScreensaver(),
        .lotsaSnow: LotsaSnowScreensaver(),
        .photoMosaic: PhotoMosaicScreensaver(),
        .movingPhotos3D: MovingPhotos3DScreensaver(),
        .pipes: PipesScreensaver(),
        .christmasLights: ChristmasLightsScreensaver(),
        .waterTank: WaterTankScreensaver(),
        .flyingObjects: FlyingObjectsScreensaver(),
        .maze: MazeScreensaver(),
        .jetSetter: JetSetterScreensaver()
    ]

    static func module(for kind: ScreensaverKind) -> Screensaver {
        guard let module = all[kind] else {
            fatalError("No Screensaver registered for \(kind)")
        }
        return module
    }
}
