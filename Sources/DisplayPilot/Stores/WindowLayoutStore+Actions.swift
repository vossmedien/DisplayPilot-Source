import Foundation

extension WindowLayoutStore {
    @discardableResult
    func restoreSelectedLayout(displaySnapshot: DisplaySnapshot? = nil) -> Bool {
        guard requireWindowLayoutActionAccess() else {
            return false
        }
        guard let selectedSnapshot else {
            lastError = L10n.string("windows.layout.noneSelected", "Kein Fensterlayout ausgewählt.")
            return false
        }

        if let displaySnapshot {
            bindSnapshot(selectedSnapshot.id, to: displaySnapshot)
        }
        return restore(snapshot: selectedSnapshot)
    }

    @discardableResult
    func restoreSnapshot(withID id: String, displaySnapshot: DisplaySnapshot? = nil) -> Bool {
        guard requireWindowLayoutActionAccess() else {
            return false
        }
        guard let snapshot = snapshot(withID: id) else {
            lastError = L10n.string("windows.layout.notFound", "Fensterlayout nicht gefunden.")
            return false
        }

        selectedSnapshotID = snapshot.id
        persist()
        if let displaySnapshot {
            bindSnapshot(snapshot.id, to: displaySnapshot)
        }
        return restore(snapshot: snapshot)
    }

    @discardableResult
    func snapFocusedWindow(_ action: WindowSnapAction) -> Bool {
        guard requireWindowManagementActionAccess() else {
            return false
        }
        beginWork()
        defer {
            isWorking = false
            refreshUndoState()
        }

        do {
            let result = try service.snapFocusedWindow(action)
            if result.didMove {
                lastMessage = result.message
                return true
            } else {
                lastError = WindowRecoveryError.geometryNotApplied.localizedDescription
            }
        } catch {
            lastError = error.localizedDescription
        }

        return false
    }

    func snapFocusedWindowAwaitingCompletion(_ action: WindowSnapAction) async -> Bool {
        guard requireWindowManagementActionAccess() else { return false }
        return await performFocusedAction { [self] in
            do {
                let result: WindowSnapResult
                if let recoveryService = service as? WindowRecoveryService {
                    result = try await recoveryService.snapFocusedWindowAwaitingCompletion(action)
                } else {
                    result = try service.snapFocusedWindow(action)
                }
                guard !Task.isCancelled, canPerformWindowManagementActions else { return false }
                guard result.didMove else {
                    lastError = WindowRecoveryError.geometryNotApplied.localizedDescription
                    return false
                }
                lastMessage = result.message
                return true
            } catch {
                guard !Task.isCancelled else { return false }
                lastError = error.localizedDescription
                return false
            }
        }
    }

    @discardableResult
    func moveFocusedWindow(toDisplayID displayID: String) -> Bool {
        guard requireWindowManagementActionAccess() else {
            return false
        }
        beginWork()
        defer {
            isWorking = false
            refreshUndoState()
        }

        do {
            let result = try service.moveFocusedWindow(toDisplayID: displayID)
            if result.didMove {
                lastMessage = result.message
                return true
            } else {
                lastError = WindowRecoveryError.geometryNotApplied.localizedDescription
            }
        } catch {
            lastError = error.localizedDescription
        }

        return false
    }

    func moveFocusedWindowAwaitingCompletion(toDisplayID displayID: String) async -> Bool {
        guard requireWindowManagementActionAccess() else { return false }
        return await performFocusedAction { [self] in
            do {
                let result: WindowMoveResult
                if let recoveryService = service as? WindowRecoveryService {
                    result = try await recoveryService.moveFocusedWindowAwaitingCompletion(toDisplayID: displayID)
                } else {
                    result = try service.moveFocusedWindow(toDisplayID: displayID)
                }
                guard !Task.isCancelled, canPerformWindowManagementActions else { return false }
                guard result.didMove else {
                    lastError = WindowRecoveryError.geometryNotApplied.localizedDescription
                    return false
                }
                lastMessage = result.message
                return true
            } catch {
                guard !Task.isCancelled else { return false }
                lastError = error.localizedDescription
                return false
            }
        }
    }

    func moveFocusedWindow(toSpace reference: WindowSpaceReference) {
        guard requireWindowManagementActionAccess() else {
            return
        }
        beginWork()

        do {
            let result = try service.moveFocusedWindow(toSpace: reference)
            if result.outcome == .moved || result.outcome == .unchanged {
                lastMessage = result.message
            } else {
                lastError = result.message
            }
            if result.outcome == .moved {
                markFocusedWindowSpaceAndRefresh(reference)
            } else {
                refreshFocusedWindowSpaceItems()
            }
        } catch {
            lastError = error.localizedDescription
        }

        isWorking = false
    }

    @discardableResult
    func undoLastFocusedWindowChange() -> Bool {
        guard canUndoFocusedWindowChange,
              requireWindowManagementActionAccess()
        else { return false }
        beginWork()
        defer {
            isWorking = false
            refreshUndoState()
        }

        do {
            let result = try service.undoLastFocusedWindowChange()
            if result.didRestore {
                lastMessage = result.message
                return true
            }
            lastError = result.missingWindow
                ? L10n.string("windows.undo.missing", "Das Fenster ist nicht mehr verfügbar.")
                : WindowRecoveryError.geometryNotApplied.localizedDescription
        } catch {
            lastError = error.localizedDescription
        }

        return false
    }

    func undoLastFocusedWindowChangeAwaitingCompletion() async -> Bool {
        guard canUndoFocusedWindowChange,
              requireWindowManagementActionAccess()
        else { return false }
        return await performFocusedAction { [self] in
            do {
                let result: WindowUndoResult
                if let recoveryService = service as? WindowRecoveryService {
                    result = try await recoveryService.undoLastFocusedWindowChangeAwaitingCompletion()
                } else {
                    result = try service.undoLastFocusedWindowChange()
                }
                guard !Task.isCancelled, canPerformWindowManagementActions else { return false }
                guard result.didRestore else {
                    lastError = result.missingWindow
                        ? L10n.string("windows.undo.missing", "Das Fenster ist nicht mehr verfügbar.")
                        : WindowRecoveryError.geometryNotApplied.localizedDescription
                    return false
                }
                lastMessage = result.message
                return true
            } catch {
                guard !Task.isCancelled else { return false }
                lastError = error.localizedDescription
                return false
            }
        }
    }

}
