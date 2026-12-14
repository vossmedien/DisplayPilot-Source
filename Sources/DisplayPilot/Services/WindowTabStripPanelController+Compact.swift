import AppKit
import Combine

@MainActor
extension WindowTabStripPanelController {
    func handlePointerPresenceChanged(_ isInside: Bool) {
        isPointerInside = isInside
        if isInside {
            compactCollapseTask?.cancel()
            compactCollapseTask = nil
            guard !isCompactExpanded,
                  let presentation = currentPresentation,
                  panelPlacement(
                      for: presentation,
                      attachedTo: liveGeometryPreviewFrame ?? presentation.frame,
                      expandsCompactPlacement: false
                  ).mode == .compactInside
            else { return }
            compactExpansionTask?.cancel()
            compactExpansionTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(90))
                guard let self, !Task.isCancelled, isPointerInside else { return }
                setCompactExpanded(true)
                compactExpansionTask = nil
            }
        } else {
            compactExpansionTask?.cancel()
            compactExpansionTask = nil
            guard isCompactExpanded else { return }
            compactCollapseTask?.cancel()
            compactCollapseTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(240))
                guard let self, !Task.isCancelled, !isPointerInside else { return }
                setCompactExpanded(false)
                compactCollapseTask = nil
            }
        }
    }

    func expandCompactHandle() {
        compactExpansionTask?.cancel()
        compactExpansionTask = nil
        setCompactExpanded(true)
    }

    func setCompactExpanded(_ expanded: Bool) {
        guard isCompactExpanded != expanded else { return }
        isCompactExpanded = expanded
        refresh()
    }

    @discardableResult
    func applyPanelFrame(_ frame: CGRect, to panel: NSPanel) -> Bool {
        guard !WindowRecoveryService.framesMatch(panel.frame, frame, tolerance: 0.25)
        else { return false }

        let sizeMatches = abs(panel.frame.width - frame.width) <= 0.25 &&
            abs(panel.frame.height - frame.height) <= 0.25
        if sizeMatches {
            panel.setFrameOrigin(frame.origin)
        } else {
            panel.setFrame(frame, display: false, animate: false)
        }
        return true
    }
}

