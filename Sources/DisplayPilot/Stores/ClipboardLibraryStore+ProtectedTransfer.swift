import Foundation

@MainActor
extension ClipboardLibraryStore {
    /// The ids a context menu should act on: the clicked entry alone, or the
    /// whole multi-selection when the clicked entry is part of it.
    func selectionItemIDs(for itemID: String) -> [String] {
        selectedItemIDs.contains(itemID) ? Array(selectedItemIDs) : [itemID]
    }

    /// Moves ordinary history entries into the protected vault through the same
    /// validated, lossless transfer and history removal as the shelf.
    func moveToProtectedArea(itemIDs: [String]) async {
        guard !isSessionSecuritySuspended, !isPerformingAction else { return }
        let requested = Set(itemIDs)
        let ids = items.map(\.id).filter { requested.contains($0) && rawItemsByID[$0] != nil }
        let knownItems = ids.compactMap { rawItemsByID[$0] }
        guard !knownItems.isEmpty else { return }
        isPerformingAction = true
        errorMessage = nil
        defer { isPerformingAction = false }
        let transfer = ClipboardProtectedTransfer(
            vault: sensitiveVault,
            textExtractor: textExtractor,
            localDevice: settingsStore.localDevice
        )
        do {
            let plan = try await transfer.makePlan(
                items: knownItems,
                snippetCount: 0,
                reason: L10n.string(
                    "clipboard.vault.auth.move",
                    "Inhalt in den geschützten Bereich verschieben"
                )
            )
            // Once validated the move must finish even if the caller cancels.
            await Task { @MainActor in
                await self.finishLibraryMove(plan: plan, transfer: transfer)
            }.value
        } catch {
            guard !(error is CancellationError) else { return }
            errorMessage = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
            DisplayPilotLog.clipboard.error(
                "Clipboard library protected transfer failed without content disclosure"
            )
        }
    }

    private func finishLibraryMove(
        plan: ClipboardProtectedTransfer.Plan,
        transfer: ClipboardProtectedTransfer
    ) async {
        do {
            _ = try await transfer.write(plan, reason: "")
        } catch {
            errorMessage = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
            DisplayPilotLog.clipboard.error(
                "Clipboard library protected transfer failed without content disclosure"
            )
            return
        }
        do {
            let repository = try repositoryProvider.repository()
            try await repository.prepare()
            try await transfer.removeFromHistory(
                itemIDs: Set(plan.itemIDs),
                repository: repository
            )
        } catch {
            errorMessage = L10n.string(
                "clipboard.protected.error.historyRemovalFailed",
                "Der Inhalt liegt jetzt im geschützten Bereich, konnte aber nicht aus dem Verlauf entfernt werden."
            )
            NotificationCenter.default.post(
                name: .displayPilotClipboardLibraryDidChange,
                object: nil
            )
            reload()
            return
        }
        selectedItemIDs.subtract(plan.itemIDs)
        showNotice(plan.convertsFormattedText
            ? .movedToProtectedAreaAsPlainText
            : .movedToProtectedArea)
        NotificationCenter.default.post(name: .displayPilotClipboardLibraryDidChange, object: nil)
        reload()
    }
}
