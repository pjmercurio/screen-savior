import Cocoa
import ScreenCaptureKit

/// Screenshot capture helpers shared by every screensaver module that
/// needs one via ScreenCaptureKit — either the desktop with every normal
/// window excluded (Flying Windows' real-desktop backdrop), or the screen
/// exactly as currently displayed, windows included (Bulge, Lotsa Water).
///
/// Neither path looks up a wallpaper file path —
/// `NSWorkspace.desktopImageURL(for:)` doesn't reliably resolve
/// Photos-library-backed or dynamic wallpapers like Photo Shuffle. A live
/// screenshot is correct regardless of wallpaper type.
enum DesktopBackgroundCapture {

    /// Captures the background for `screen`, reusing an already-fetched
    /// `SCShareableContent` and window-exclusion list (this is the path
    /// `WindowCaptureService` uses, since it fetches both in one pass).
    static func capture(for screen: NSScreen, content: SCShareableContent, excluding windows: [SCWindow]) async -> CGImage? {
        guard let displayID = screen.flyingWindowsDisplayID,
              let display = content.displays.first(where: { $0.displayID == displayID }) else {
            return nil
        }

        let scale = screen.backingScaleFactor
        let filter = SCContentFilter(display: display, excludingWindows: windows)
        let config = SCStreamConfiguration()
        // SCDisplay.width/.height are in points, not pixels — multiply by
        // the screen's real backing scale factor or a Retina capture comes
        // back at half (or less) native resolution and looks grainy.
        config.width = Int(CGFloat(display.width) * scale)
        config.height = Int(CGFloat(display.height) * scale)
        config.showsCursor = false

        return try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }

    /// Captures `screen` exactly as currently displayed — every open
    /// window included. Fetches its own `SCShareableContent` since,
    /// unlike `capture(for:content:excluding:)`, callers don't already
    /// need one for anything else.
    static func captureExactScreen(for screen: NSScreen) async -> CGImage? {
        guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true),
              let displayID = screen.flyingWindowsDisplayID,
              let display = content.displays.first(where: { $0.displayID == displayID }) else {
            return nil
        }

        let scale = screen.backingScaleFactor
        let filter = SCContentFilter(display: display, excludingWindows: [])
        let config = SCStreamConfiguration()
        config.width = Int(CGFloat(display.width) * scale)
        config.height = Int(CGFloat(display.height) * scale)
        config.showsCursor = false

        return try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }
}

extension NSScreen {
    var flyingWindowsDisplayID: CGDirectDisplayID? {
        guard let number = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return nil }
        return CGDirectDisplayID(number.uint32Value)
    }
}
