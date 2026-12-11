import Cocoa

/// A small ⓘ button that shows an explanatory popover while the pointer is
/// over it. Clicking it pins the popover open (until you click elsewhere),
/// for longer explanations.
final class HoverInfoButton: NSButton {

    /// Builds the popover's content each time it's shown, so it can reflect
    /// the window's current state.
    var makeContent: (() -> NSView)?

    private var popover: NSPopover?
    private var isPinned = false
    private var trackingArea: NSTrackingArea?

    init(accessibilityLabel: String, makeContent: @escaping () -> NSView) {
        self.makeContent = makeContent
        super.init(frame: NSRect(x: 0, y: 0, width: 18, height: 18))
        image = NSImage(systemSymbolName: "info.circle", accessibilityDescription: accessibilityLabel)
        imagePosition = .imageOnly
        isBordered = false
        contentTintColor = .secondaryLabelColor
        setAccessibilityLabel(accessibilityLabel)
        target = self
        action = #selector(clicked)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        contentTintColor = .controlAccentColor
        show()
    }

    override func mouseExited(with event: NSEvent) {
        contentTintColor = .secondaryLabelColor
        if !isPinned { popover?.performClose(nil) }
    }

    @objc private func clicked() {
        isPinned = true
        show()
        popover?.behavior = .transient
    }

    private func show() {
        if let popover, popover.isShown { return }
        guard let content = makeContent?() else { return }
        let controller = NSViewController()
        controller.view = content
        let popover = NSPopover()
        popover.contentViewController = controller
        popover.behavior = .applicationDefined
        popover.animates = true
        popover.delegate = self
        popover.show(relativeTo: bounds, of: self, preferredEdge: .maxX)
        self.popover = popover
    }

    /// A vertical stack of popover paragraphs and pictures, `width` wide,
    /// with standard margins.
    static func stack(_ views: [NSView], width: CGFloat) -> NSView {
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 14, left: 16, bottom: 14, right: 16)
        for view in views where view is NSTextField {
            view.widthAnchor.constraint(equalToConstant: width).isActive = true
        }
        stack.layoutSubtreeIfNeeded()
        stack.setFrameSize(stack.fittingSize)
        return stack
    }

    static func heading(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
        return label
    }

    static func paragraph(_ text: String) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = .systemFont(ofSize: NSFont.smallSystemFontSize + 1)
        label.textColor = .labelColor
        label.isSelectable = false
        return label
    }
}

extension HoverInfoButton: NSPopoverDelegate {
    func popoverDidClose(_ notification: Notification) {
        isPinned = false
        popover = nil
    }
}
