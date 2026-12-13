import Foundation

extension DisplayStore {
    func runDisplayTask(
        capturesDisplayLayout: Bool = false,
        restoresRememberedLayout: Bool = false,
        requiresDisplayControlAccess: Bool = false,
        successMessage: (@Sendable (DisplaySnapshot) -> String?)? = nil,
        validationError: (@Sendable (DisplaySnapshot) -> String?)? = nil,
        completion: ((DisplayPilotActionResult) -> Void)? = nil,
        _ operation: @escaping @Sendable (DisplayControlling) throws -> DisplaySnapshot
    ) {
        guard !isSessionSecuritySuspended else {
            pendingRefresh = false
            if requiresDisplayControlAccess || completion != nil {
                rejectDisplayControlAction(completion: completion)
            }
            return
        }
        guard !requiresDisplayControlAccess || allowsDisplayControlActions else {
            rejectDisplayControlAction(completion: completion)
            if !isWorking { runPendingDisplayOperationIfNeeded() }
            return
        }

        displayTaskGeneration &+= 1
        let generation = displayTaskGeneration
        isWorking = true
        lastMessage = nil
        lastError = nil
        activeDisplayTaskRequiresAccess = requiresDisplayControlAccess
        activeDisplayCompletion = completion

        let controller = displayController
        let task = Task { [weak self] in
            guard let self else { return }
            guard isCurrentDisplayTask(generation, requiresAccess: requiresDisplayControlAccess) else {
                denyActiveDisplayTaskIfCurrent(generation)
                return
            }
            do {
                let worker = Task.detached(priority: .userInitiated) {
                    try operation(controller)
                }
                let newSnapshot = try await worker.value
                guard isCurrentDisplayTask(generation, requiresAccess: requiresDisplayControlAccess) else {
                    denyActiveDisplayTaskIfCurrent(generation)
                    return
                }

                let previousSnapshot = snapshot
                snapshot = newSnapshot
                DisplayPilotLog.display.info(
                    "Display task snapshot: \(Self.logSummary(for: newSnapshot), privacy: .public)"
                )
                let rememberedLayoutToRestore = handleDisplayLayoutMemory(
                    snapshot: newSnapshot,
                    capturesDisplayLayout: capturesDisplayLayout,
                    restoresRememberedLayout: restoresRememberedLayout
                )
                let result: DisplayPilotActionResult
                if let validationError = validationError?(newSnapshot) {
                    lastError = validationError
                    DiagnosticsEventStore.shared.recordError(source: "DisplayControl", message: lastError)
                    DisplayPilotLog.display.error("Display validation failed: \(validationError, privacy: .public)")
                    result = .failure(validationError)
                } else {
                    lastMessage = successMessage?(newSnapshot)
                    DiagnosticsEventStore.shared.recordInfo(source: "DisplayControl", message: lastMessage)
                    result = .success(lastMessage ?? L10n.string(
                        "display.apply.done",
                        "Display-Konfiguration angewendet."
                    ))
                }
                // A read-only refresh of an unchanged layout must not re-run the
                // dependent refresh (caches, adaptive brightness, window restore).
                if requiresDisplayControlAccess || !newSnapshot.hasSameLayout(as: previousSnapshot) {
                    onLayoutChanged?()
                }
                deliverActiveDisplayResult(result, generation: generation)

                guard isCurrentDisplayTask(generation, requiresAccess: requiresDisplayControlAccess) else {
                    return
                }
                if let rememberedLayoutToRestore {
                    finishActiveDisplayTask(generation, runsPendingOperation: false)
                    applyRememberedDisplayLayout(rememberedLayoutToRestore)
                    return
                }
            } catch {
                guard isCurrentDisplayTask(generation, requiresAccess: requiresDisplayControlAccess) else {
                    denyActiveDisplayTaskIfCurrent(generation)
                    return
                }
                lastError = error.localizedDescription
                DisplayPilotLog.display.error(
                    "Display task failed: \(PrivacyRedactor.redactSensitiveText(error.localizedDescription), privacy: .public)"
                )
                DiagnosticsEventStore.shared.recordError(source: "DisplayControl", message: lastError)
                deliverActiveDisplayResult(.failure(error.localizedDescription), generation: generation)
            }

            finishActiveDisplayTask(generation, runsPendingOperation: true)
        }
        activeDisplayTask = task
    }

    func cancelActiveDisplayMutation() {
        guard activeDisplayTaskRequiresAccess else { return }
        displayTaskGeneration &+= 1
        activeDisplayTask?.cancel()
        activeDisplayTask = nil
        activeDisplayTaskRequiresAccess = false
        isWorking = false
        pendingRefresh = false
        let completion = activeDisplayCompletion
        activeDisplayCompletion = nil
        rejectDisplayControlAction(completion: completion)
    }

    func cancelActiveDisplayTaskForSessionSecurity() {
        displayTaskGeneration &+= 1
        activeDisplayTask?.cancel()
        activeDisplayTask = nil
        let shouldReject = activeDisplayTaskRequiresAccess || activeDisplayCompletion != nil
        let rejectedCompletion = activeDisplayCompletion
        activeDisplayTaskRequiresAccess = false
        activeDisplayCompletion = nil
        isWorking = false
        pendingRefresh = false
        if shouldReject {
            rejectDisplayControlAction(completion: rejectedCompletion)
        }
    }

    private func isCurrentDisplayTask(_ generation: UInt64, requiresAccess: Bool) -> Bool {
        guard !isSessionSecuritySuspended,
              generation == displayTaskGeneration,
              !Task.isCancelled
        else { return false }
        return !requiresAccess || allowsDisplayControlActions
    }

    private func denyActiveDisplayTaskIfCurrent(_ generation: UInt64) {
        guard generation == displayTaskGeneration else { return }
        activeDisplayTaskRequiresAccess = true
        cancelActiveDisplayMutation()
    }

    private func deliverActiveDisplayResult(_ result: DisplayPilotActionResult, generation: UInt64) {
        guard generation == displayTaskGeneration else { return }
        let completion = activeDisplayCompletion
        activeDisplayCompletion = nil
        completion?(result)
    }

    private func finishActiveDisplayTask(_ generation: UInt64, runsPendingOperation: Bool) {
        guard generation == displayTaskGeneration else { return }
        activeDisplayTask = nil
        activeDisplayTaskRequiresAccess = false
        activeDisplayCompletion = nil
        isWorking = false
        if runsPendingOperation { runPendingDisplayOperationIfNeeded() }
    }
}
