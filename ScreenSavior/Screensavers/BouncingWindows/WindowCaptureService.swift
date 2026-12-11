import Cocoa
import ScreenCaptureKit

enum WindowCaptureError: Error {
    case noPermission
}

/// What one capture pass produces: every real window's screenshot plus a
/// screenshot of the desktop itself (wallpaper + icons, windows excluded).
struct CaptureResult {
    let windows: [CapturedWindow]
    let backgroundImage: CGImage?
}

/// Captures window screenshots and the desktop background, all via
/// ScreenCaptureKit. Unlike a screensaver plugin, this is a normal app
/// process, so it goes through the standard Screen Recording permission
/// flow in System Settings — no sandboxed host process getting in the way.
///
/// The desktop background is captured the same way as the windows —
/// literally a screenshot of the display with every real window excluded
/// — rather than looked up as a wallpaper file. That matters because
/// `NSWorkspace.desktopImageURL(for:)` (the old file-based API) doesn't
/// reliably resolve Photos-library-backed or dynamic wallpapers like Photo
/// Shuffle; a live screenshot is correct regardless of wallpaper type.
enum WindowCaptureService {

    static func captureEverything(for screen: NSScreen, captureBackground: Bool = true) async throws -> CaptureResult {
        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch {
            throw WindowCaptureError.noPermission
        }

        let scale = screen.backingScaleFactor
        let ownBundleID = Bundle.main.bundleIdentifier

        // Every normal, on-screen window — used both as the candidate list
        // for cards and as the exclusion list for the background capture.
        let allNormalWindows = content.windows.filter { window in
            window.isOnScreen && window.windowLayer == 0
        }

        let candidateWindows = allNormalWindows.filter { window in
            guard let app = window.owningApplication else { return false }
            guard app.bundleIdentifier != ownBundleID else { return false }
            guard window.frame.width >= 80, window.frame.height >= 60 else { return false }
            return true
        }

        var capturedWindows: [CapturedWindow] = []
        for window in candidateWindows {
            let filter = SCContentFilter(desktopIndependentWindow: window)
            let config = SCStreamConfiguration()
            config.width = max(1, Int(window.frame.width * scale))
            config.height = max(1, Int(window.frame.height * scale))
            config.showsCursor = false

            guard let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config) else {
                continue
            }

            let cocoaFrame = convertToCocoaCoordinates(window.frame)
            let title = window.title?.isEmpty == false ? window.title! : (window.owningApplication?.applicationName ?? "Window")
            capturedWindows.append(CapturedWindow(image: image, frame: cocoaFrame, title: title))
        }

        let backgroundImage = captureBackground
            ? await DesktopBackgroundCapture.capture(for: screen, content: content, excluding: allNormalWindows)
            : nil

        return CaptureResult(windows: capturedWindows, backgroundImage: backgroundImage)
    }

    /// ScreenCaptureKit/CoreGraphics window frames use a top-left origin on
    /// the primary screen; AppKit uses bottom-left. Convert so the overlay
    /// (an ordinary NSView) can place cards at the right spot.
    private static func convertToCocoaCoordinates(_ frame: CGRect) -> CGRect {
        let primaryScreenHeight = (NSScreen.screens.first(where: { $0.frame.origin == .zero }) ?? NSScreen.main)?.frame.height ?? frame.maxY
        let y = primaryScreenHeight - frame.origin.y - frame.height
        return CGRect(x: frame.origin.x, y: y, width: frame.width, height: frame.height)
    }
}
