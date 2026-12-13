import AppKit

final class WindowTabStripFlippedView: NSView {
    override var isFlipped: Bool { true }
}

final class WindowTabStripUtilityButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }
}

@MainActor
final class WindowTabStripTearOffPreviewController {
    let panel: NSPanel

    init(member: WindowTabGroupPresentation.Member, at screenPoint: CGPoint) {
        let size = CGSize(
            width: WindowTabStripLayout.tearOffPreviewWidth(for: member),
            height: WindowTabStripLayout.itemHeight
        )
        panel = NSPanel(
            contentRect: CGRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.contentView = WindowTabStripTearOffPreviewView(member: member, frame: CGRect(origin: .zero, size: size))
        move(to: screenPoint)
        panel.orderFrontRegardless()
    }

    func move(to screenPoint: CGPoint) {
        let origin = CGPoint(
            x: screenPoint.x - panel.frame.width / 2,
            y: screenPoint.y - panel.frame.height / 2
        )
        panel.setFrameOrigin(origin)
    }

    func close() {
        panel.orderOut(nil)
        panel.close()
    }
}

@MainActor
final class WindowTabStripTearOffPreviewView: NSVisualEffectView {
    init(member: WindowTabGroupPresentation.Member, frame: CGRect) {
        super.init(frame: frame)
        material = .popover
        blendingMode = .behindWindow
        state = .active
        wantsLayer = true
        layer?.cornerRadius = 7
        layer?.cornerCurve = .continuous
        layer?.borderWidth = 0.5
        layer?.borderColor = NSColor.separatorColor.withAlphaComponent(0.48).cgColor

        let icon = NSImageView(frame: CGRect(
            x: WindowTabStripLayout.tabHorizontalPadding,
            y: floor((bounds.height - WindowTabStripLayout.tabIconSize) / 2),
            width: WindowTabStripLayout.tabIconSize,
            height: WindowTabStripLayout.tabIconSize
        ))
        let source = AppIconCache.shared.icon(for: member.bundleIdentifier)
        icon.image = (source.copy() as? NSImage) ?? source
        icon.imageScaling = .scaleProportionallyDown
        addSubview(icon)

        let labelX = icon.frame.maxX + 6
        let label = NSTextField(labelWithString: member.title)
        label.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
        label.lineBreakMode = .byTruncatingTail
        label.frame = CGRect(
            x: labelX,
            y: floor((bounds.height - 17) / 2),
            width: max(1, bounds.width - labelX - WindowTabStripLayout.tabHorizontalPadding),
            height: 17
        )
        addSubview(label)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
