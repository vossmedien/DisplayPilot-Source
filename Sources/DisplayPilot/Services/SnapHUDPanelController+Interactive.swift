import AppKit
import QuartzCore
import SwiftUI

@MainActor
extension SnapHUDPanelController {
    func scheduleInteractiveHUDWarmUp() {
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            self?.warmUpInteractiveHUD()
        }
    }

    func warmUpInteractiveHUD() {
        guard !didWarmUpInteractiveHUD, panel?.isVisible != true else { return }
        let panel = existingOrCreatePanel()
        let hostingView = existingOrCreateInteractiveHostingView()
        let previousFrame = panel.frame
        let previousAlpha = panel.alphaValue
        let previousIgnoresMouseEvents = panel.ignoresMouseEvents

        interactiveSession.prepareForWarmUp()
        let screenFrame = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
            ?? CGRect(x: 0, y: 0, width: 1200, height: 800)
        positionInteractive(
            panel,
            targetFrame: screenFrame,
            anchorPoint: CGPoint(x: screenFrame.midX, y: screenFrame.midY),
            spaceCount: 1,
            displayCount: 1
        )
        installInteractiveContent(hostingView, in: panel)
        hostingView.layoutSubtreeIfNeeded()
        panel.contentView?.layoutSubtreeIfNeeded()
        panel.alphaValue = 0
        panel.ignoresMouseEvents = true
        panel.orderFrontRegardless()
        panel.displayIfNeeded()
        if let bitmap = hostingView.bitmapImageRepForCachingDisplay(in: hostingView.bounds) {
            hostingView.cacheDisplay(in: hostingView.bounds, to: bitmap)
        }
        panel.orderOut(nil)
        interactiveSession.clear()
        hostingView.layoutSubtreeIfNeeded()
        panel.setFrame(previousFrame, display: false)
        panel.alphaValue = previousAlpha
        panel.ignoresMouseEvents = previousIgnoresMouseEvents
        didWarmUpInteractiveHUD = true
    }

    @discardableResult
    func showInteractive(target requestedTarget: WindowActionTarget, anchorPoint: CGPoint, isDragging: Bool = true) -> Bool {
        guard let service = windowLayoutStore.service as? WindowRecoveryService,
              let resolvedTarget = WindowTargetResolver.revalidate(requestedTarget)
        else {
            windowLayoutStore.lastError = WindowRecoveryError.targetIdentityChanged.localizedDescription
            return false
        }
        return showInteractive(
            target: resolvedTarget.target,
            service: service,
            anchorPoint: anchorPoint,
            placementFrame: resolvedTarget.target.frameFingerprint,
            spaceItems: service.windowSpaceTargets(for: resolvedTarget),
            isDragging: isDragging
        )
    }

    @discardableResult
    func showInteractive(
        resolvedTarget: ResolvedWindowActionTarget,
        anchorPoint: CGPoint
    ) -> Bool {
        guard let service = windowLayoutStore.service as? WindowRecoveryService else {
            windowLayoutStore.lastError = WindowRecoveryError.targetIdentityChanged.localizedDescription
            return false
        }
        return showInteractive(
            target: resolvedTarget.target,
            service: service,
            anchorPoint: anchorPoint,
            placementFrame: resolvedTarget.target.frameFingerprint,
            spaceItems: service.windowSpaceTargets(for: resolvedTarget)
        )
    }

    @discardableResult
    func showInteractiveDuringDrag(
        target: WindowActionTarget,
        anchorPoint: CGPoint,
        undoSnapshot: WindowGestureUndoSnapshot
    ) -> Bool {
        guard undoSnapshot.frame(for: target) != nil,
              WindowTargetResolver.hasLiveProcessIdentity(target),
              let service = windowLayoutStore.service as? WindowRecoveryService
        else {
            windowLayoutStore.lastError = WindowRecoveryError.targetIdentityChanged.localizedDescription
            return false
        }
        let pointerFrame = CGRect(origin: anchorPoint, size: CGSize(width: 1, height: 1))
        return showInteractive(
            target: target,
            service: service,
            anchorPoint: anchorPoint,
            placementFrame: pointerFrame,
            spaceItems: service.windowSpaceTargets(forWindowID: target.windowID),
            undoSnapshot: undoSnapshot
        )
    }

    func updateInteractive(pointerLocation: CGPoint) {
        guard let panel, interactiveSession.isActive else { return }
        interactiveSession.updatePointer(screenPoint: pointerLocation, panel: panel)
    }

    func finishInteractive(pointerLocation: CGPoint, target: WindowActionTarget?) {
        updateInteractive(pointerLocation: pointerLocation)
        guard let target else {
            windowLayoutStore.lastError = WindowRecoveryError.targetIdentityChanged.localizedDescription
            hide()
            return
        }
        interactiveTarget = target
        finishInteractive(with: interactiveSession.highlightedTargetID)
    }

    func cancelInteractive() {
        guard interactiveSession.isActive else { return }
        hide()
    }

    private func showInteractive(
        target: WindowActionTarget,
        service: WindowRecoveryService,
        anchorPoint: CGPoint,
        placementFrame: CGRect,
        spaceItems: [WindowSpaceTransferItem],
        isDragging: Bool = true,
        undoSnapshot: WindowGestureUndoSnapshot? = nil
    ) -> Bool {
        guard onRequestTransientPresentation?() != false else { return false }
        let performanceInterval = DisplayPilotPerformanceTracer.begin(
            "Window-Shake-HUD",
            budgetMilliseconds: 16.7
        )
        defer { DisplayPilotPerformanceTracer.end(performanceInterval) }
        windowLayoutStore.clearStatus()
        windowLayoutStore.clearFocusedApplication()

        let displayItems = makeDisplayItems(targetFrame: placementFrame)
        AppIconCache.shared.prewarm(bundleIdentifiers: [target.bundleIdentifier])

        interactivePresentationGeneration &+= 1
        let panel = existingOrCreatePanel()
        let hostingView = existingOrCreateInteractiveHostingView()
        removeDismissMonitors()
        panel.ignoresMouseEvents = isDragging
        interactiveTarget = target
        interactiveService = service
        interactiveDisplayItems = displayItems
        interactiveSpaceItems = spaceItems
        interactiveSession.begin(
            target: target,
            displayItems: displayItems,
            spaceItems: spaceItems,
            onSnap: { [weak self] action in self?.finishInteractive(with: "snap:\(action.rawValue)") },
            onMoveToDisplay: { [weak self] item in self?.finishInteractive(with: "display:\(item.id)") },
            onMoveToSpace: { [weak self] item in self?.finishInteractive(with: "space:\(item.id)") },
            undoSnapshot: undoSnapshot,
            isDragging: isDragging,
            canUndoTarget: service.canUndoWindowChange(for: target),
            onUndo: { [weak self] in self?.finishInteractive(with: "undo") },
            onClose: { [weak self] in self?.hide() }
        )
        interactiveSession.armPointer(at: anchorPoint)
        installInteractiveContent(hostingView, in: panel)
        positionInteractive(
            panel,
            targetFrame: placementFrame,
            anchorPoint: anchorPoint,
            spaceCount: spaceItems.filter { !$0.isSelected }.count,
            displayCount: displayItems.filter { !$0.isSelected }.count
        )
        hostingView.layoutSubtreeIfNeeded()
        panel.contentView?.layoutSubtreeIfNeeded()
        presentPreparedInteractivePanel(panel, pointerLocation: anchorPoint)
        installInteractiveEscapeMonitor()
        if !isDragging {
            // Keyboard follow-up needs app activation as well as a key panel.
            if let previous = NSWorkspace.shared.frontmostApplication,
               previous.processIdentifier != ProcessInfo.processInfo.processIdentifier {
                interactiveKeyboardPreviousApplication = previous
            }
            NSApp.activate()
            panel.makeKeyAndOrderFront(nil)
            installDismissMonitors(for: panel)
        }
        return true
    }

    private func existingOrCreateInteractiveHostingView() -> NSHostingView<WindowInteractiveSnapHUD> {
        if let interactiveHostingView { return interactiveHostingView }
        let hostingView = NSHostingView(rootView: WindowInteractiveSnapHUD(session: interactiveSession))
        hostingView.sizingOptions = []
        hostingView.wantsLayer = true
        interactiveHostingView = hostingView
        return hostingView
    }

    private func installInteractiveContent(
        _ hostingView: NSHostingView<WindowInteractiveSnapHUD>,
        in panel: NSPanel
    ) {
        guard panel.contentView !== hostingView else { return }
        panel.contentView = hostingView
        hostingView.frame = panel.contentLayoutRect
    }

}
