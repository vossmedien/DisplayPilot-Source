import AppKit

@MainActor
final class WindowTabStripMemberButton: NSControl {
    let onSelect: (String) -> Void
    let onDetach: (String) -> Void
    let onClose: (String) -> Void
    let onTearOff: (String, CGPoint) -> Void
    let onOpenSettings: () -> Void
    let iconView = NSImageView()
    let titleLabel = NSTextField(labelWithString: "")
    let closeButton = WindowTabStripUtilityButton()
    var trackingAreaReference: NSTrackingArea?
    var isHovered = false
    var isPressedForTracking = false

    var member: WindowTabGroupPresentation.Member
    var memberID: String { member.id }

    init(
        member: WindowTabGroupPresentation.Member,
        onSelect: @escaping (String) -> Void,
        onDetach: @escaping (String) -> Void,
        onClose: @escaping (String) -> Void,
        onTearOff: @escaping (String, CGPoint) -> Void,
        onOpenSettings: @escaping () -> Void
    ) {
        self.member = member
        self.onSelect = onSelect
        self.onDetach = onDetach
        self.onClose = onClose
        self.onTearOff = onTearOff
        self.onOpenSettings = onOpenSettings
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 7
        layer?.cornerCurve = .continuous

        iconView.imageScaling = .scaleProportionallyDown
        iconView.setAccessibilityElement(false)
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.maximumNumberOfLines = 1
        titleLabel.setAccessibilityElement(false)

        closeButton.title = ""
        closeButton.isBordered = false
        closeButton.bezelStyle = .inline
        closeButton.image = NSImage(
            systemSymbolName: "xmark",
            accessibilityDescription: nil
        )
        closeButton.imageScaling = .scaleProportionallyDown
        closeButton.contentTintColor = .secondaryLabelColor
        closeButton.target = self
        closeButton.action = #selector(closeMember)
        closeButton.setAccessibilityElement(true)
        addSubview(iconView)
        addSubview(titleLabel)
        addSubview(closeButton)
        setAccessibilityElement(true)
        update(member: member)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var wantsUpdateLayer: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override var acceptsFirstResponder: Bool { member.isAvailable }

    override var focusRingMaskBounds: NSRect {
        bounds.insetBy(dx: 2, dy: 2)
    }

    override func drawFocusRingMask() {
        NSBezierPath(
            roundedRect: focusRingMaskBounds,
            xRadius: 6,
            yRadius: 6
        ).fill()
    }

    override func accessibilityPerformPress() -> Bool {
        guard member.isAvailable else { return false }
        activateMember()
        return true
    }

    override func layout() {
        super.layout()
        let padding = WindowTabStripLayout.tabHorizontalPadding
        let iconSize = WindowTabStripLayout.tabIconSize
        let closeSize = WindowTabStripLayout.closeButtonSize
        let centerY = floor(bounds.midY)
        iconView.frame = CGRect(
            x: padding,
            y: centerY - iconSize / 2,
            width: iconSize,
            height: iconSize
        )
        closeButton.frame = CGRect(
            x: bounds.maxX - padding - closeSize,
            y: centerY - closeSize / 2,
            width: closeSize,
            height: closeSize
        )
        let labelX = iconView.frame.maxX + 6
        titleLabel.frame = CGRect(
            x: labelX,
            y: centerY - 9,
            width: max(
                1,
                closeButton.frame.minX - WindowTabStripLayout.closeAccessorySpacing - labelX
            ),
            height: 18
        )
    }

    override func updateLayer() {
        super.updateLayer()
        let backgroundColor: NSColor
        if member.isSelected {
            backgroundColor = .controlAccentColor.withAlphaComponent(isPressedForTracking ? 0.31 : 0.22)
        } else if isPressedForTracking {
            backgroundColor = .labelColor.withAlphaComponent(0.14)
        } else if isHovered {
            backgroundColor = .labelColor.withAlphaComponent(0.08)
        } else {
            backgroundColor = .clear
        }
        layer?.backgroundColor = backgroundColor.cgColor
        layer?.borderWidth = member.isSelected ? 0.5 : 0
        layer?.borderColor = NSColor.controlAccentColor.withAlphaComponent(0.48).cgColor
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingAreaReference { removeTrackingArea(trackingAreaReference) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self
        )
        addTrackingArea(area)
        trackingAreaReference = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        updateCloseVisibility()
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        updateCloseVisibility()
        needsDisplay = true
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }
}
