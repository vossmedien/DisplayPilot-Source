import Foundation

extension ClipboardLibraryStore {
    func beginProductivityAction() -> ClipboardProductivityActionToken? {
        guard !isSessionSecuritySuspended, isEnabled, !isPerformingAction else { return nil }
        productivityActionSerial += 1
        activeProductivityActionSerial = productivityActionSerial
        isPerformingAction = true
        return ClipboardProductivityActionToken(
            serial: productivityActionSerial,
            contentGeneration: generation
        )
    }

    func isCurrentProductivityAction(_ token: ClipboardProductivityActionToken) -> Bool {
        !Task.isCancelled
            && activeProductivityActionSerial == token.serial
            && generation == token.contentGeneration
            && !isSessionSecuritySuspended
            && isEnabled
    }

    func finishProductivityAction(_ token: ClipboardProductivityActionToken) {
        guard activeProductivityActionSerial == token.serial else { return }
        activeProductivityActionSerial = nil
        isPerformingAction = false
    }

    func invalidateProductivityActions() {
        productivityActionSerial &+= 1
        activeProductivityActionSerial = nil
        cleanURLActionSerial &+= 1
        cleanURLActionTask?.cancel()
        cleanURLActionTask = nil
        isPerformingAction = false
    }
}

struct ClipboardProductivityActionToken: Equatable {
    let serial: Int
    let contentGeneration: Int
}
