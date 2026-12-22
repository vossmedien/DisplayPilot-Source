import Foundation

@MainActor
extension WindowTabGroupStore {
    func setRuntimeActive(_ active: Bool) {
        isRuntimeActive = active && isEnabled && !isSessionSecuritySuspended
        if isRuntimeActive {
            runtimeGeneration &+= 1
            revealGeneration &+= 1
            revealTask?.cancel()
            revealTask = nil
            activeShutdownGeneration = nil
            pendingRevealGeneration = nil
            scheduleSynchronization()
            resumeDeferredCloseReconciliation()
        } else {
            stopRuntime()
        }
    }

    func stopRuntime(revealsWindows: Bool = false) {
        let pendingSelectionTask = selectionTask
        isRuntimeActive = false
        if let existingGeneration = activeShutdownGeneration,
           revealTask != nil {
            if revealsWindows {
                if revealTask?.isCancelled == true {
                    restartCancelledShutdownAsReveal()
                    clearStoppedRuntimeState()
                    return
                }
                pendingRevealGeneration = existingGeneration
            } else {
                pendingRevealGeneration = nil
                revealGeneration &+= 1
                windowService.cancelPendingAXTransactions()
                revealTask?.cancel()
            }
            clearStoppedRuntimeState()
            return
        }
        let shutdownGeneration: UInt64
        runtimeGeneration &+= 1
        shutdownGeneration = runtimeGeneration
        activeShutdownGeneration = shutdownGeneration
        pendingRevealGeneration = revealsWindows ? shutdownGeneration : nil
        revealGeneration &+= 1

        windowService.cancelPendingAXTransactions()
        pendingSelectionTask?.cancel()
        selectionTask = nil
        synchronizationTask?.cancel()
        synchronizationTask = nil
        closeReconciliationTask?.cancel()
        closeReconciliationTask = nil
        scheduleShutdownDrainIfNeeded(
            pendingSelectionTask: pendingSelectionTask,
            shutdownGeneration: shutdownGeneration
        )
        clearStoppedRuntimeState()
    }

    /// Stops the runtime and returns only once parked members are on screen
    /// again. The session security barrier must not have run yet.
    func revealForTermination() async {
        stopRuntime(revealsWindows: true)
        await revealTask?.value
    }

    private func restartCancelledShutdownAsReveal() {
        let cancelledDrain = revealTask
        runtimeGeneration &+= 1
        let replacementGeneration = runtimeGeneration
        activeShutdownGeneration = replacementGeneration
        pendingRevealGeneration = replacementGeneration
        revealGeneration &+= 1
        revealTask = nil
        let drainWaiter = Task { @MainActor in
            await cancelledDrain?.value
            return false
        }
        scheduleShutdownDrainIfNeeded(
            pendingSelectionTask: drainWaiter,
            shutdownGeneration: replacementGeneration
        )
    }

    func cancelPendingWindowLayoutRestore() {
        windowService.cancelPendingAXTransactions()
    }

    var permitsDetachmentCancellationRollback: Bool {
        !Task.isCancelled
            || (!isSessionSecuritySuspended && pendingRevealGeneration == runtimeGeneration)
    }

    func isCloseReconciliationCurrent(_ generation: UInt64) -> Bool {
        generation == runtimeGeneration
            && allowsRuntimeMutation
            && !Task.isCancelled
    }

    func allowsRuntimeMutation(generation: UInt64) -> Bool {
        generation == runtimeGeneration
            && allowsRuntimeMutation
            && !Task.isCancelled
    }

    private func scheduleShutdownDrainIfNeeded(
        pendingSelectionTask: Task<Bool, Never>?,
        shutdownGeneration: UInt64
    ) {
        guard revealTask == nil else { return }
        let scheduledRevealGeneration = revealGeneration
        let members = groups.flatMap(\.members)
        revealTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.finishShutdownDrain(generation: shutdownGeneration) }
            _ = await pendingSelectionTask?.value
            guard !Task.isCancelled,
                  revealGeneration == scheduledRevealGeneration,
                  activeShutdownGeneration == shutdownGeneration,
                  runtimeGeneration == shutdownGeneration,
                  !isRuntimeActive
            else { return }
            clearStoppedRuntimeState()
            guard pendingRevealGeneration == shutdownGeneration,
                  !isSessionSecuritySuspended
            else { return }
            let result = await windowService.reveal(members)
            guard !Task.isCancelled,
                  revealGeneration == scheduledRevealGeneration,
                  activeShutdownGeneration == shutdownGeneration,
                  runtimeGeneration == shutdownGeneration,
                  !isRuntimeActive
            else { return }
            guard pendingRevealGeneration == shutdownGeneration,
                  !isSessionSecuritySuspended
            else { return }
            if !result.succeeded {
                lastError = WindowTabGroupWindowError.visibilityRejected.localizedDescription
            }
        }
    }

    private func finishShutdownDrain(generation: UInt64) {
        guard activeShutdownGeneration == generation else { return }
        activeShutdownGeneration = nil
        pendingRevealGeneration = nil
        revealTask = nil
    }

    private func clearStoppedRuntimeState() {
        isSwitching = false
        selectionIntent = nil
        activeGroupID = nil
        presentation = nil
        passivePresentations = []
        pendingMember = nil
        availableMemberIDs = []
        lastActivationResult = nil
        containerFrameByGroupID = [:]
    }
}
