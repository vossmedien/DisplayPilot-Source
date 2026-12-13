import Foundation

struct ClipboardShelfActionToken: Equatable, Sendable {
    let serial: Int
    let presentationGeneration: Int
}

@MainActor
extension ClipboardShelfStore {
    func beginTrackedAction() -> ClipboardShelfActionToken? {
        guard isPresented,
              !isSessionSecuritySuspended,
              runtimeAccessProvider(.clipboardShelf),
              !isPerformingAction
        else { return nil }
        actionSerial &+= 1
        activeActionSerial = actionSerial
        isPerformingAction = true
        return ClipboardShelfActionToken(
            serial: actionSerial,
            presentationGeneration: presentationGeneration
        )
    }

    func bindActionTask(_ task: Task<Void, Never>, to token: ClipboardShelfActionToken) {
        guard isTrackedActionCurrent(token) else {
            task.cancel()
            return
        }
        actionTask = task
    }

    func isTrackedActionCurrent(_ token: ClipboardShelfActionToken) -> Bool {
        !Task.isCancelled
            && !isSessionSecuritySuspended
            && (isPresented || isPasting)
            && runtimeAccessProvider(.clipboardShelf)
            && activeActionSerial == token.serial
            && presentationGeneration == token.presentationGeneration
    }

    func finishTrackedAction(_ token: ClipboardShelfActionToken) {
        guard activeActionSerial == token.serial else { return }
        actionTask = nil
        activeActionSerial = nil
        if activeCleanURLActionSerial == token.serial {
            activeCleanURLActionSerial = nil
        }
        isPerformingAction = false
    }

    func invalidateTrackedActions() {
        if let token = protectedVaultAuthenticationToken {
            _ = finishProtectedVaultAuthentication(token, restoringPresentation: false)
        }
        actionSerial &+= 1
        activeActionSerial = nil
        activeCleanURLActionSerial = nil
        customScriptService.cancelAll()
        actionTask?.cancel()
        actionTask = nil
        isPerformingAction = false
        isPasting = false
    }
}
