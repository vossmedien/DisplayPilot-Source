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

    func restoreSnapshotAwaitingCompletion(
        withID id: String,
        displaySnapshot: DisplaySnapshot? = nil
    ) async -> Bool {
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
        return await restoreAwaitingCompletion(snapshot: snapshot)
    }

    func snapFocusedWindow(_ action: WindowSnapAction) {
        guard requireWindowManagementActionAccess() else {
            return
        }
        beginWork()
        defer { refreshUndoState() }

        do {
            let result = try service.snapFocusedWindow(action)
            if result.didMove {
                lastMessage = result.message
            } else {
                lastError = WindowRecoveryError.geometryNotApplied.localizedDescription
            }
        } catch {
            lastError = error.localizedDescription
        }

        isWorking = false
    }

    func moveFocusedWindow(toDisplayID displayID: String) {
        guard requireWindowManagementActionAccess() else {
            return
        }
        beginWork()
        defer { refreshUndoState() }

        do {
            let result = try service.moveFocusedWindow(toDisplayID: displayID)
            if result.didMove {
                lastMessage = result.message
            } else {
                lastError = WindowRecoveryError.geometryNotApplied.localizedDescription
            }
        } catch {
            lastError = error.localizedDescription
        }

        isWorking = false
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

    func undoLastFocusedWindowChange() {
        guard canUndoFocusedWindowChange,
              requireWindowManagementActionAccess()
        else { return }
        beginWork()
        defer { refreshUndoState() }

        do {
            let result = try service.undoLastFocusedWindowChange()
            lastMessage = result.message
        } catch {
            lastError = error.localizedDescription
        }

        isWorking = false
    }

}
