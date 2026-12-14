import AppKit

final class WindowDragSnapPreviewPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class WindowDragSnapPreviewContentView: NSVisualEffectView {
    enum Content: Equatable {
        case snap(title: String)
        case merge(applicationName: String, bundleIdentifier: String, isReady: Bool)

        var isReadyMerge: Bool {
            if case .merge(_, _, let isReady) = self { return isReady }
            return false
        }
    }

    let badge = NSVisualEffectView()
    let badgeBorder = WindowDragSnapBadgeBorderView()
    let iconView = NSImageView()
    let label = WindowDragSnapPreviewLabel()
    var content: Content?

    init() {
        super.init(frame: .zero)
        material = .hudWindow
        blendingMode = .behindWindow
        state = .active
        wantsLayer = true
        layer?.cornerRadius = 12
        layer?.cornerCurve = .continuous
        layer?.borderWidth = 1
        layer?.masksToBounds = true

        badge.material = .popover
        badge.blendingMode = .withinWindow
        badge.state = .active
        badge.wantsLayer = true
        badge.layer?.cornerRadius = 15
        badge.layer?.cornerCurve = .continuous

        badgeBorder.isHidden = true
        iconView.imageScaling = .scaleProportionallyDown
        label.font = .systemFont(
            ofSize: NSFont.smallSystemFontSize,
            weight: .semibold
        )

        addSubview(badge)
        badge.addSubview(iconView)
        badge.addSubview(label)
        addSubview(badgeBorder)
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func showSnap(title: String) {
        update(content: .snap(title: title))
    }

    func showMerge(
        applicationName: String,
        bundleIdentifier: String,
        isReady: Bool
    ) {
        update(content: .merge(
            applicationName: applicationName,
            bundleIdentifier: bundleIdentifier,
            isReady: isReady
        ))
    }

    override func layout() {
        super.layout()
        if case .merge = content {
            badge.frame = bounds
            badgeBorder.isHidden = true
            iconView.frame = CGRect(
                x: 10,
                y: floor((bounds.height - 18) / 2),
                width: 18,
                height: 18
            )
            label.frame = CGRect(
                x: 34,
                y: floor((bounds.height - 20) / 2),
                width: max(1, bounds.width - 44),
                height: 20
            )
            return
        }

        let availableWidth = max(80, bounds.width - 32)
        let labelWidth = ceil(label.intrinsicTextSize.width)
        let badgeWidth = min(availableWidth, max(118, labelWidth + 46))
        let badgeHeight: CGFloat = 30
        badge.frame = CGRect(
            x: floor(bounds.midX - badgeWidth / 2),
            y: floor((bounds.height - badgeHeight) / 2),
            width: badgeWidth,
            height: badgeHeight
        )
        badgeBorder.isHidden = false
        badgeBorder.frame = badge.frame
        iconView.frame = CGRect(x: 10, y: 7, width: 16, height: 16)
        label.frame = CGRect(
            x: 31,
            y: 0,
            width: max(1, badgeWidth - 41),
            height: badgeHeight
        )
    }

    func update(content: Content) {
        guard self.content != content else { return }
        self.content = content

        let accent = NSColor.controlAccentColor
        let borderAlpha: CGFloat
        let backgroundAlpha: CGFloat
        switch content {
        case .snap(let title):
            label.text = title
            iconView.image = NSImage(
                systemSymbolName: "rectangle.dashed",
                accessibilityDescription: nil
            )
            iconView.contentTintColor = accent
            borderAlpha = 0.56
            backgroundAlpha = 0.07
        case .merge(let applicationName, let bundleIdentifier, let isReady):
            label.text = WindowDragSnapOverlayLayout.mergeTitle(
                applicationName: applicationName,
                isReady: isReady
            )
            let source = AppIconCache.shared.icon(for: bundleIdentifier)
            let image = (source.copy() as? NSImage) ?? source
            image.size = CGSize(width: 18, height: 18)
            image.isTemplate = false
            iconView.image = image
            iconView.contentTintColor = nil
            borderAlpha = isReady ? 0.95 : 0.58
            backgroundAlpha = isReady ? 0.10 : 0.035
        }
        layer?.backgroundColor = accent.withAlphaComponent(backgroundAlpha).cgColor
        layer?.borderColor = accent.withAlphaComponent(borderAlpha).cgColor
        layer?.borderWidth = content.isReadyMerge ? 1.5 : 1
        badgeBorder.strokeColor = content.isReadyMerge
            ? accent.withAlphaComponent(0.78)
            : NSColor.separatorColor.withAlphaComponent(0.38)
        badgeBorder.lineWidth = content.isReadyMerge ? 1.5 : 1
        needsLayout = true
    }
}

/// Draws the badge outline inside the view bounds. A centered layer border on
/// the small material view loses its top edge at 1x, so the pill looked cut
/// off; this stroke stays complete on every backing scale.
@MainActor
final class WindowDragSnapBadgeBorderView: NSView {
    var strokeColor: NSColor = .separatorColor {
        didSet { needsDisplay = true }
    }
    var lineWidth: CGFloat = 1 {
        didSet { needsDisplay = true }
    }

    override var isOpaque: Bool { false }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        let width = max(1, lineWidth)
        let rect = bounds.insetBy(dx: width / 2, dy: width / 2)
        guard rect.width > 0, rect.height > 0 else { return }
        let radius = min(rect.height / 2, rect.width / 2)
        let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
        path.lineWidth = width
        strokeColor.setStroke()
        path.stroke()
    }
}

/// Centres the single-line title by its measured glyph box. NSTextField
/// aligns the text to the top of its frame, which pushed the title visibly
/// above the middle of the pill.
@MainActor
final class WindowDragSnapPreviewLabel: NSView {
    var text: String = "" {
        didSet { needsDisplay = true }
    }
    var font: NSFont = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold) {
        didSet { needsDisplay = true }
    }
    var textColor: NSColor = .labelColor {
        didSet { needsDisplay = true }
    }

    override var isOpaque: Bool { false }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    var intrinsicTextSize: CGSize {
        (text as NSString).size(withAttributes: attributes)
    }

    override func draw(_ dirtyRect: NSRect) {
        let size = intrinsicTextSize
        guard size.width > 0, size.height > 0 else { return }
        let width = min(size.width, bounds.width)
        let rect = CGRect(
            x: bounds.midX - width / 2,
            y: bounds.midY - size.height / 2,
            width: width,
            height: size.height
        )
        (text as NSString).draw(in: rect, withAttributes: attributes)
    }

    private var attributes: [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byTruncatingTail
        return [.font: font, .foregroundColor: textColor, .paragraphStyle: paragraph]
    }
}

