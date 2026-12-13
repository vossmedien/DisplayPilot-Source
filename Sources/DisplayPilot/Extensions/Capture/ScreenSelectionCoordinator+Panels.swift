import AppKit
import CoreGraphics

@MainActor
extension ScreenSelectionCoordinator {
    func createPanels(mode: ScreenSelectionMode, frozenImages: [CGDirectDisplayID: CGImage], windows: [ScreenSelectionWindowTarget]) {
        panels = panelCache.contexts(for: mode)
        panels.forEach { context in
            context.view.frozenImage = frozenImages[context.displayID]
            let mainHeight = CGDisplayBounds(CGMainDisplayID()).height
            context.view.windowCandidates = windows.map { window in
                ScreenSelectionWindowCandidate(target: window, localRect: CGRect(
                    x: window.frame.minX - context.panel.frame.minX,
                    y: mainHeight - window.frame.maxY - context.panel.frame.minY,
                    width: window.frame.width, height: window.frame.height
                ))
            }
            bind(view: context.view, panel: context.panel, displayID: context.displayID)
        }
    }

    private func bind(view: ScreenSelectionView, panel: ScreenSelectionPanel, displayID: CGDirectDisplayID) {
        panel.onCancel = { [weak self] in self?.cancel() }
        view.onCancel = { [weak self] in self?.cancel() }
        view.onPointMoved = { [weak self, weak panel] localPoint in
            guard let self, let panel else { return }
            self.handlePoint(localPoint, panel: panel, displayID: displayID, selects: false)
        }
        view.onPointSelected = { [weak self, weak panel] localPoint in
            guard let self, let panel else { return }
            self.handlePoint(localPoint, panel: panel, displayID: displayID, selects: true)
        }
        view.onRegionSelected = { [weak self, weak panel] localRect in
            guard let self, let panel else { return }
            self.handleRegion(localRect, panel: panel, displayID: displayID)
        }
        view.onWindowSelected = { [weak self] window in
            self?.handleWindow(window, displayID: displayID)
        }
        view.onKeyboardMove = { [weak self] vector in
            self?.moveSystemCursor(by: vector)
        }
    }
}
