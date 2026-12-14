import AppKit
import Combine

@MainActor
extension WindowTabStripPanelController {
    func panelFrame(for presentation: WindowTabGroupPresentation) -> CGRect {
        panelFrame(for: presentation, attachedTo: presentation.frame)
    }

    func panelFrame(
        for presentation: WindowTabGroupPresentation,
        attachedTo attachedFrame: CGRect
    ) -> CGRect {
        panelPlacement(
            for: presentation,
            attachedTo: attachedFrame,
            expandsCompactPlacement: isCompactExpanded
        ).frame
    }

    func panelPlacement(
        for presentation: WindowTabGroupPresentation,
        attachedTo attachedFrame: CGRect,
        expandsCompactPlacement: Bool
    ) -> WindowTabStripPlacement {
        let screen = WindowRecoveryService.bestScreen(for: attachedFrame) ?? NSScreen.main
        let visible = screen?.visibleFrame ?? attachedFrame
        let placement = WindowTabStripLayout.placement(
            attachedTo: attachedFrame,
            preferredContentWidth: preferredContentWidth ??
                WindowTabStripLayout.preferredContentWidth(for: presentation),
            within: visible,
            expandsCompactPlacement: expandsCompactPlacement
        )
        return WindowTabStripPlacement(
            frame: pixelAligned(
                placement.frame,
                scale: screen?.backingScaleFactor ?? 1
            ),
            mode: placement.mode
        )
    }

    func pixelAligned(_ frame: CGRect, scale: CGFloat) -> CGRect {
        let scale = max(scale, 1)
        return CGRect(
            x: (frame.minX * scale).rounded() / scale,
            y: (frame.minY * scale).rounded() / scale,
            width: (frame.width * scale).rounded(.up) / scale,
            height: (frame.height * scale).rounded(.up) / scale
        )
    }

    func orderPanel(
        _ panel: NSPanel,
        above windowID: CGWindowID?,
        layering: WindowTabStripPanelLayering
    ) {
        if layering == .elevatedInsideForeignWindow {
            // Relative ordering is not reliable across process boundaries
            // when the complete panel overlaps the foreign window. The
            // coordinator removes the presentation on app-focus changes, so
            // this elevation remains scoped to the active group.
            panel.orderFrontRegardless()
        } else if let windowID {
            panel.order(.above, relativeTo: Int(windowID))
        } else if !panel.isVisible {
            panel.orderFrontRegardless()
        }
    }
}

