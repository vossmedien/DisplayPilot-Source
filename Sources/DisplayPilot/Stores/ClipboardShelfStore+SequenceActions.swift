import Foundation

@MainActor
extension ClipboardShelfStore {
    var hasSequenceSelection: Bool {
        !isSelectingForDeletion && !sequenceSelectionItemIDs.isEmpty
    }

    func sequenceSelectionNumber(for itemID: String) -> Int? {
        sequenceSelectionItemIDs.firstIndex(of: itemID).map { $0 + 1 }
    }

    func toggleSequenceSelection(itemID: String? = nil) {
        guard !isSessionSecuritySuspended,
              let itemID = itemID ?? selectedItemID,
              rawItemsByID[itemID] != nil
        else { return }
        if isSelectingForDeletion { clearSequenceSelection() }
        selectedItemID = itemID
        if let index = sequenceSelectionItemIDs.firstIndex(of: itemID) {
            sequenceSelectionItemIDs.remove(at: index)
        } else if sequenceSelectionItemIDs.count < 100 {
            sequenceSelectionItemIDs.append(itemID)
        }
    }

    func clearSequenceSelection() {
        isSelectingForDeletion = false
        sequenceSelectionItemIDs = []
    }

    func cancelSequenceSelectionOrHide() {
        if isSelectingForDeletion || hasSequenceSelection {
            clearSequenceSelection()
        } else {
            hide()
        }
    }

    func commitSequenceSelection() {
        let orderedIDs = sequenceSelectionItemIDs.filter { rawItemsByID[$0] != nil }
        guard !orderedIDs.isEmpty else {
            clearSequenceSelection()
            return
        }
        guard let token = beginTrackedAction() else { return }
        let stack = ClipboardStack(itemIDs: orderedIDs, direction: .firstInFirstOut)
        let task = Task { [weak self] in
            guard let self else { return }
            defer { self.finishTrackedAction(token) }
            do {
                guard self.isTrackedActionCurrent(token) else { return }
                let repository = try self.repositoryProvider.repository()
                try await repository.prepare()
                guard self.isTrackedActionCurrent(token) else { return }
                try await repository.saveStack(stack)
                guard self.isTrackedActionCurrent(token) else { return }
                self.activeStack = stack
                self.scope = .stack
                self.hasExplicitScopeSelection = false
                self.sequenceSelectionItemIDs = []
                self.selectedItemID = stack.nextItemID
                NotificationCenter.default.post(
                    name: .displayPilotClipboardStackDidChange,
                    object: nil
                )
                guard self.isTrackedActionCurrent(token) else { return }
                if self.onSequenceStackActivated?(stack) == true {
                    self.hide()
                } else {
                    self.showNotice(.actionFailed)
                }
            } catch {
                guard self.isTrackedActionCurrent(token) else { return }
                self.showNotice(.actionFailed)
                DisplayPilotLog.clipboard.error(
                    "Clipboard sequence creation failed without content disclosure"
                )
            }
        }
        bindActionTask(task, to: token)
    }
}
