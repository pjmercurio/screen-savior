import Cocoa
import ScreenSaver

/// The Jet Setter screen saver: your flights flown again on a globe, with photos from
/// each trip. It lives in the Jet Setter app, which installs it as
/// ~/Library/Screen Savers/Jet Setter.saver; this module hosts that bundle's view, so
/// it's listed only when Jet Setter has installed it.
final class JetSetterScreensaver: Screensaver {

    let kind: ScreensaverKind = .jetSetter
    /// The options (globe or map, day or night, photos) are the screen saver's own,
    /// shared with System Settings › Screen Saver.
    var hasConfigureSheet: Bool { Self.isInstalled }
    let needsScreenRecordingPermission = false

    static var bundleURL: URL? {
        let fm = FileManager.default
        let places = [
            fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Screen Savers/Jet Setter.saver"),
            URL(fileURLWithPath: "/Library/Screen Savers/Jet Setter.saver"),
        ]
        return places.first { fm.fileExists(atPath: $0.path) }
    }

    static var isInstalled: Bool { bundleURL != nil }

    var isReadyToShow: Bool { Self.isInstalled }

    /// A small copy of the screen saver, kept to own its Options window.
    private var optionsHost: ScreenSaverView?

    func makeConfigureWindow(onSave: @escaping () -> Void) -> NSWindow? {
        if optionsHost == nil {
            optionsHost = Self.makeView(frame: NSRect(x: 0, y: 0, width: 320, height: 200), isPreview: true)
        }
        return optionsHost?.configureSheet
    }

    /// The screen saver's own view, from the bundle Jet Setter installed.
    static func makeView(frame: NSRect, isPreview: Bool) -> ScreenSaverView? {
        guard let url = bundleURL, let bundle = Bundle(url: url), bundle.isLoaded || bundle.load(),
              let type = bundle.principalClass as? ScreenSaverView.Type else { return nil }
        return type.init(frame: frame, isPreview: isPreview)
    }

    func makeOverlayView(frame: NSRect) -> ScreensaverOverlayView {
        JetSetterOverlayView(frame: frame)
    }

    func configureAndStart(_ view: ScreensaverOverlayView, screen: NSScreen) async throws {
        guard let view = view as? JetSetterOverlayView else { return }
        try await MainActor.run { try view.configure() }
    }
}

/// Holds the screen saver's own view (a ScreenSaverView from the bundle) full-screen.
final class JetSetterOverlayView: ScreensaverOverlayView {
    private var saver: ScreenSaverView?

    func configure() throws {
        guard let view = JetSetterScreensaver.makeView(frame: bounds, isPreview: false) else {
            throw ScreensaverError.nothingToShow
        }
        view.autoresizingMask = [.width, .height]
        addSubview(view)
        saver = view
        startShow()
    }

    override func contentDidLaunch() { saver?.startAnimation() }

    override func contentShouldReturnHome() { saver?.stopAnimation() }
}
