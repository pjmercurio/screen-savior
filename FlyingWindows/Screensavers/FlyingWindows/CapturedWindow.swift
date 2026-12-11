import CoreGraphics

/// One captured window: its screenshot plus the real position it should
/// fly back to when the animation ends.
struct CapturedWindow {
    let image: CGImage
    /// Cocoa screen coordinates (bottom-left origin), matching NSWindow/NSView.
    let frame: CGRect
    let title: String
}
