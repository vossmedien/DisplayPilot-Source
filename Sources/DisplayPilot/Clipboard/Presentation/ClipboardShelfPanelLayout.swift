import CoreGraphics

enum ClipboardShelfMetrics {
    static let itemSpacing: CGFloat = 12
    static let contentPadding: CGFloat = 16
    static let cardCornerRadius: CGFloat = 12
    static let cardContentInset: CGFloat = 4
    static let cardFocusRingWidth: CGFloat = 1
    static let cardHoverRingWidth: CGFloat = 1
    static let cardSourceAccentInset: CGFloat = 6
    static let headerHeight: CGFloat = 52
    static let scopeBarHeight: CGFloat = 42
    static let screenEdgeInset: CGFloat = 8
    static let overflowCardFraction: CGFloat = 0.5

    static func preferredCardWidth(for style: ClipboardOverlayStyle) -> CGFloat {
        style == .preview ? 260 : 240
    }

    static func cardWidth(
        for style: ClipboardOverlayStyle,
        itemCount: Int,
        viewportWidth: CGFloat
    ) -> CGFloat {
        let preferredWidth = preferredCardWidth(for: style)
        let usableWidth = max(viewportWidth - contentPadding * 2, preferredWidth)
        let fullCardCount = max(
            1,
            Int(floor((usableWidth + itemSpacing) / (preferredWidth + itemSpacing)))
        )
        guard itemCount > fullCardCount else { return preferredWidth }
        let spacingWidth = CGFloat(fullCardCount) * itemSpacing
        return (usableWidth - spacingWidth) / (CGFloat(fullCardCount) + overflowCardFraction)
    }

    static func cardHeight(for style: ClipboardOverlayStyle) -> CGFloat {
        style == .preview ? 296 : 232
    }

    static func panelHeight(for style: ClipboardOverlayStyle) -> CGFloat {
        cardHeight(for: style) + headerHeight + scopeBarHeight + contentPadding * 2 + 2
    }
}

enum ClipboardShelfPanelLayout {
    static func preferredWidth(
        style: ClipboardOverlayStyle,
        itemCount: Int,
        visibleFrameWidth: CGFloat
    ) -> CGFloat {
        _ = style
        _ = itemCount
        return max(visibleFrameWidth - ClipboardShelfMetrics.screenEdgeInset * 2, 320)
    }
}
