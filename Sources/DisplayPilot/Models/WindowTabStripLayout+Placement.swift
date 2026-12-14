import AppKit
import Foundation

extension WindowTabStripLayout {
    static func panelFrame(
        attachedTo windowFrame: CGRect,
        presentation: WindowTabGroupPresentation,
        within visibleFrame: CGRect
    ) -> CGRect {
        placement(
            attachedTo: windowFrame,
            preferredContentWidth: preferredContentWidth(for: presentation),
            within: visibleFrame,
            expandsCompactPlacement: false
        ).frame
    }

    /// Positions the strip as attached container chrome. The leading edge is
    /// stable; a width change therefore never recenters the complete strip.
    /// When there is room it lives directly above the foreign window and costs
    /// no content height. At the top screen edge it falls back into the titlebar
    /// area while leaving the traffic-light controls unobstructed.
    static func panelFrame(
        attachedTo windowFrame: CGRect,
        preferredContentWidth: CGFloat,
        within visibleFrame: CGRect
    ) -> CGRect {
        placement(
            attachedTo: windowFrame,
            preferredContentWidth: preferredContentWidth,
            within: visibleFrame,
            expandsCompactPlacement: false
        ).frame
    }

    /// Resolves both the frame and the chrome mode. At the screen edge a small
    /// in-window handle remains permanently reachable; hovering or clicking it
    /// expands the complete strip downward without resizing the foreign window.
    static func placement(
        attachedTo windowFrame: CGRect,
        preferredContentWidth: CGFloat,
        within visibleFrame: CGRect,
        expandsCompactPlacement: Bool
    ) -> WindowTabStripPlacement {
        let maximumWidth = max(
            1,
            min(windowFrame.width, visibleFrame.width)
        )
        let attachedAboveY = windowFrame.maxY + attachmentGap
        let canAttachAbove = attachedAboveY + height <= visibleFrame.maxY + 0.5

        if canAttachAbove {
            let width = min(preferredContentWidth, maximumWidth)
            let x = constrainedLeadingEdge(
                windowFrame.minX,
                width: width,
                windowFrame: windowFrame,
                visibleFrame: visibleFrame
            )
            return WindowTabStripPlacement(
                frame: CGRect(x: x, y: attachedAboveY, width: width, height: height),
                mode: .attachedAbove
            )
        }

        let insetAvailableWidth = max(
            1,
            min(
                windowFrame.width - compactLeadingInset - compactTrailingInset,
                visibleFrame.width
            )
        )
        let width = expandsCompactPlacement
            ? min(preferredContentWidth, insetAvailableWidth)
            : min(compactHandleWidth, insetAvailableWidth)
        // A centered handle reads as container chrome and avoids both the
        // traffic-light controls and mutable document titles. Expansion keeps
        // the same center so it never appears to jump sideways.
        let preferredX = windowFrame.midX - width / 2
        let x = constrainedLeadingEdge(
            preferredX,
            width: width,
            windowFrame: windowFrame,
            visibleFrame: visibleFrame
        )
        let resolvedHeight = expandsCompactPlacement ? height : compactHandleHeight
        let y = min(
            max(windowFrame.maxY - resolvedHeight - compactTopInset, visibleFrame.minY),
            visibleFrame.maxY - resolvedHeight - compactTopInset
        )
        return WindowTabStripPlacement(
            frame: CGRect(x: x, y: y, width: width, height: resolvedHeight),
            mode: .compactInside
        )
    }

    private static func constrainedLeadingEdge(
        _ preferredX: CGFloat,
        width: CGFloat,
        windowFrame: CGRect,
        visibleFrame: CGRect
    ) -> CGFloat {
        let lowerBound = max(windowFrame.minX, visibleFrame.minX)
        let upperBound = min(windowFrame.maxX, visibleFrame.maxX) - width
        guard upperBound >= lowerBound else {
            return min(max(preferredX, visibleFrame.minX), visibleFrame.maxX - width)
        }
        return min(max(preferredX, lowerBound), upperBound)
    }
}

