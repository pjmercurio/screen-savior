import Cocoa

/// A view that never intercepts mouse/keyboard events. Used for purely
/// decorative content hosts (backgrounds, card/tile layers), so
/// hit-testing always falls through to whichever ancestor actually needs
/// to see mouse moves and key presses — standard AppKit pattern for
/// click-through decorative views.
final class PassthroughView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
