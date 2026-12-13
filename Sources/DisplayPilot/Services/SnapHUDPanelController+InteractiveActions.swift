import AppKit

@MainActor
extension SnapHUDPanelController {
    func finishInteractive(with targetID: String?) {
        guard let targetID,
              let target = interactiveTarget,
              let service = interactiveService
        else {
            hide()
            return
        }
        if targetID.hasPrefix("snap:"),
           let action = WindowSnapAction(rawValue: String(targetID.dropFirst("snap:".count))) {
            guard let originalFrame = interactiveSession.presentation?.undoSnapshot.frame(for: target) else {
                presentSettledTargetFailure()
                hide()
                return
            }
            performAfterInteractiveDragSettlement { [weak self] in
                guard let settledTarget = service.revalidatedStableTarget(target) else {
                    self?.presentSettledTargetFailure()
                    return
                }
                self?.snapWindow(settledTarget, action: action, using: service, undoFrame: originalFrame)
            }
            return
        }
        if targetID == "undo", service.canUndoWindowChange(for: target) {
            performAfterInteractiveDragSettlement { [weak self] in
                self?.undoWindow(target, using: service)
            }
            return
        }
        if targetID.hasPrefix("space:"),
           let item = interactiveSpaceItems.first(where: { "space:\($0.id)" == targetID }) {
            performAfterInteractiveDragSettlement { [weak self] in
                guard let settledTarget = service.revalidatedStableTarget(target) else {
                    self?.presentSettledTargetFailure()
                    return
                }
                self?.moveWindow(settledTarget, to: item, using: service)
            }
            return
        }
        if targetID.hasPrefix("display:"),
           let item = interactiveDisplayItems.first(where: { "display:\($0.id)" == targetID }) {
            performAfterInteractiveDragSettlement { [weak self] in
                guard let settledTarget = service.revalidatedStableTarget(target) else {
                    self?.presentSettledTargetFailure()
                    return
                }
                self?.moveWindow(settledTarget, to: item, using: service)
            }
            return
        }
        hide()
    }

    func endInteractiveSession() {
        interactivePresentationGeneration &+= 1
        panel?.alphaValue = 1
        interactiveSession.clear()
        interactiveTarget = nil
        interactiveService = nil
        interactiveDisplayItems = []
        interactiveSpaceItems = []
        let previous = interactiveKeyboardPreviousApplication
        interactiveKeyboardPreviousApplication = nil
        // Do not override an intentional switch to another app or app window.
        if let previous, !previous.isTerminated, NSApp.isActive,
           NSApp.keyWindow == nil || NSApp.keyWindow === panel {
            NSApp.yieldActivation(to: previous)
            _ = previous.activate(options: [])
        }
    }

    func presentSettledTargetFailure() {
        windowLayoutStore.beginWork()
        windowLayoutStore.lastError = WindowRecoveryError.targetIdentityChanged.localizedDescription
        windowLayoutStore.isWorking = false
        windowLayoutStore.refreshUndoState()
    }

    private func performAfterInteractiveDragSettlement(
        _ action: @escaping @MainActor () -> Void
    ) {
        hide()
        interactiveCompletionTask = Task { @MainActor [weak self] in
            try? await Task.sleep(
                nanoseconds: WindowDragSnapService.nativeDragSettlementDelayNanoseconds
            )
            guard let self, !Task.isCancelled else { return }
            defer { interactiveCompletionTask = nil }
            action()
        }
    }
}
