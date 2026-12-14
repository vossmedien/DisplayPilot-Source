import AppKit
import Combine

@MainActor
extension WindowTabStripPanelController {
    func beginGeometryTracking(attachedTo frame: CGRect) {
        isFollowingLiveGeometry = true
        liveGeometryPreviewFrame = frame
        updatePanelPresentationMode()
        _ = previewLiveGeometry(attachedTo: frame)
    }

    @discardableResult
    func previewGeometryTracking(attachedTo frame: CGRect) -> Bool {
        previewLiveGeometry(attachedTo: frame)
    }

    func endGeometryTracking() {
        isFollowingLiveGeometry = false
        liveGeometryPreviewFrame = nil
        updatePanelPresentationMode()
    }

    func beginNativeDrag(attachedTo frame: CGRect) {
        isFollowingLiveGeometry = true
        liveGeometryPreviewFrame = frame
        updatePanelPresentationMode()
        _ = previewLiveGeometry(attachedTo: frame)
    }

    /// Moves only the compositor-level panel frame. Its AppKit content is not
    /// rebuilt during a foreign-window drag, which keeps the strip pointer-locked
    /// without layout work on every global mouse sample.
    @discardableResult
    func previewNativeDrag(attachedTo frame: CGRect) -> Bool {
        previewLiveGeometry(attachedTo: frame)
    }

    @discardableResult
    func previewLiveGeometry(attachedTo frame: CGRect) -> Bool {
        liveGeometryPreviewFrame = frame
        guard !isProgrammaticTransitionActive,
              let presentation = currentPresentation
        else { return false }
        let panel = existingOrCreatePanel()
        let panelAttachmentFrame = panelFrame(
            for: presentation,
            attachedTo: frame
        )
        return applyPanelFrame(panelAttachmentFrame, to: panel)
    }

    func endNativeDrag() {
        endGeometryTracking()
    }

    func beginProgrammaticTransition() {
        isProgrammaticTransitionActive = true
        isFollowingLiveGeometry = false
        liveGeometryPreviewFrame = nil
        updatePanelPresentationMode()
    }

    func endProgrammaticTransition() {
        isProgrammaticTransitionActive = false
        updatePanelPresentationMode()
    }

    func updatePanelPresentationMode() {
        guard let panel else { return }
        switch WindowTabStripPanelPresentationMode.resolve(
            isFollowingLiveGeometry: isFollowingLiveGeometry,
            isProgrammaticTransitionActive: isProgrammaticTransitionActive
        ) {
        case .tracking:
            elevatePanelForForeignWindowTransition(panel)
            panel.ignoresMouseEvents = true
            panel.alphaValue = 1
        case .frozen:
            elevatePanelForForeignWindowTransition(panel)
            panel.ignoresMouseEvents = true
            panel.alphaValue = 1
        case .interactive:
            // Reattach in the same main-actor turn. The temporary transition
            // elevation is replaced by the placement-specific settled level.
            panel.ignoresMouseEvents = false
            panel.alphaValue = 1
            // `refresh()` chooses the settled level. Compact chrome lives
            // inside a foreign window and must remain elevated; attached
            // chrome returns to relative normal-window ordering.
            refresh()
        }
    }

    func elevatePanelForForeignWindowTransition(_ panel: NSPanel) {
        panel.level = .floating
        guard lastRenderedPresentation != nil || currentPresentation != nil else { return }
        // Raising or maximizing a foreign window otherwise places it above a
        // normal-level auxiliary panel until the next settled refresh. Keeping
        // the strip elevated for the bounded transition makes the visual hand-
        // off atomic without turning it into a permanent global overlay.
        panel.orderFrontRegardless()
    }
}

