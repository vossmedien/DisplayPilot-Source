import Foundation

@MainActor
extension ClipboardShelfStore {
    /// Moves the selected history entries into the protected vault. Everything
    /// is validated before the first write; once the vault accepted the records
    /// the completion (history removal, UI update, notice) always runs, even if
    /// the panel closed or the vault locked meanwhile.
    func moveToProtectedArea(itemIDs: [String]) {
        guard !isSessionSecuritySuspended, !isPerformingAction else { return }
        let snippets = itemIDs.filter { snippetsByCellID[$0] != nil }
        let ids = itemIDs.filter { rawItemsByID[$0] != nil }
        guard !ids.isEmpty || !snippets.isEmpty else { return }
        guard let token = beginTrackedAction() else { return }
        let items = ids.compactMap { rawItemsByID[$0] }
        let transfer = transferService
        let previousLock = protectedVaultLockTask
        protectedVaultError = nil
        let task = Task { [weak self] in
            guard let self else { return }
            defer {
                _ = self.finishProtectedVaultAuthentication(token, restoringPresentation: false)
                self.finishTrackedAction(token)
            }
            do {
                // A pending lock would revoke the context this move opens.
                await previousLock?.value
                let plan = try await transfer.makePlan(
                    items: items,
                    snippetCount: snippets.count,
                    reason: L10n.string(
                        "clipboard.vault.auth.move",
                        "Inhalt in den geschützten Bereich verschieben"
                    ),
                    willAuthenticate: {
                        guard self.isTrackedActionCurrent(token) else { throw CancellationError() }
                        self.openedProtectedVaultForMove = true
                        self.beginProtectedVaultAuthentication(token)
                    }
                )
                _ = self.finishProtectedVaultAuthentication(token, restoringPresentation: true)
                // From here on the move must finish: a closing panel cancels the
                // action task, but a half-applied move would strand content.
                await Self.runUncancelled {
                    do {
                        let records = try await transfer.write(plan, reason: "")
                        await self.completeMoveToProtectedArea(plan: plan, records: records)
                    } catch {
                        self.presentProtectedMoveFailure(error)
                    }
                }
            } catch {
                // Closing the panel revokes the prompt with a system error, not
                // a CancellationError; there is no one left to notify.
                guard !(error is CancellationError), self.isTrackedActionCurrent(token) else { return }
                _ = self.finishProtectedVaultAuthentication(token, restoringPresentation: true)
                self.presentProtectedMoveFailure(error)
            }
        }
        bindActionTask(task, to: token)
    }

    /// Runs work in an unstructured task so a cancelled action token cannot
    /// interrupt it. Used only after a move was validated and started.
    private nonisolated static func runUncancelled(
        _ operation: @escaping @MainActor () async -> Void
    ) async {
        await Task { @MainActor in await operation() }.value
    }

    /// Runs after the vault accepted the records. It is deliberately not bound
    /// to the action token: losing the panel must not strand content in both
    /// places without a message.
    private func completeMoveToProtectedArea(
        plan: ClipboardProtectedTransfer.Plan,
        records: [SensitiveClipboardVaultRecord]
    ) async {
        let movedIDs = Set(plan.itemIDs)
        var historyRemovalFailed = false
        do {
            let repository = try repositoryProvider.repository()
            try await repository.prepare()
            try await transferService.removeFromHistory(itemIDs: movedIDs, repository: repository)
        } catch {
            historyRemovalFailed = true
            DisplayPilotLog.clipboard.error(
                "Clipboard protected move could not remove the history entries"
            )
        }

        hasProtectedVaultRecords = true
        if isPresented {
            // Keep the cards visible when the history removal failed: the plain
            // text still sits in the history and must not disappear silently.
            if !historyRemovalFailed {
                for itemID in plan.itemIDs { removeVisibleItem(id: itemID) }
            }
            if scope == .protected, isProtectedVaultUnlocked {
                protectedVaultDidChange()
            }
        }
        NotificationCenter.default.post(name: .displayPilotClipboardLibraryDidChange, object: nil)

        if historyRemovalFailed {
            showNotice(.actionFailedWithReason(L10n.string(
                "clipboard.protected.error.historyRemovalFailed",
                "Der Inhalt liegt jetzt im geschützten Bereich, konnte aber nicht aus dem Verlauf entfernt werden."
            )))
            return
        }
        showNotice(plan.convertsFormattedText ? .movedToProtectedAreaAsPlainText : .movedToProtectedArea)
    }

    /// Restores protected records into the ordinary history. Accepts either the
    /// shelf cell identifiers or the plain vault record identifiers.
    func moveToHistory(recordIDs: [String]) {
        guard !isSessionSecuritySuspended,
              isProtectedVaultUnlocked,
              !isPerformingAction else { return }
        let records = recordIDs.compactMap { identifier in
            if let record = protectedRecordsByCellID[identifier] { return record }
            let recordID = ClipboardShelfEntryIdentifier.protectedRecordID(identifier) ?? identifier
            return protectedRecords.first { $0.id == recordID }
        }
        guard !records.isEmpty, let token = beginTrackedAction() else { return }
        let transfer = transferService
        protectedVaultError = nil
        // Removing the vault copy can prompt again. Without owning that prompt
        // the panel would close, lock the vault and leave the entry in both places.
        beginProtectedVaultAuthentication(token)
        let task = Task { [weak self] in
            guard let self else { return }
            defer {
                _ = self.finishProtectedVaultAuthentication(token, restoringPresentation: true)
                self.finishTrackedAction(token)
            }
            do {
                let items = try transfer.historyItems(from: records)
                // Once the history copy exists the vault removal must follow,
                // even if the panel closes or the vault locks meanwhile.
                await Self.runUncancelled {
                    await self.completeMoveToHistory(records: records, items: items)
                }
            } catch {
                if error is CancellationError { return }
                self.presentProtectedMoveFailure(error)
            }
        }
        bindActionTask(task, to: token)
    }

    private func completeMoveToHistory(
        records: [SensitiveClipboardVaultRecord],
        items: [ClipboardItem]
    ) async {
        let repository: any ClipboardRepositoryAccess
        do {
            repository = try repositoryProvider.repository()
            try await repository.prepare()
        } catch {
            presentProtectedMoveFailure(error)
            return
        }
        var restoreFailed = false
        for item in items {
            do {
                _ = try await repository.upsert(item)
            } catch {
                restoreFailed = true
                break
            }
        }
        guard !restoreFailed else {
            showNotice(.actionFailedWithReason(L10n.string(
                "clipboard.protected.error.restoreFailed",
                "Der Eintrag konnte nicht in den Verlauf geschrieben werden und bleibt geschützt."
            )))
            return
        }
        do {
            try await sensitiveVault.deleteRecords(
                ids: Set(records.map(\.id)),
                reason: L10n.string(
                    "clipboard.vault.auth.moveOut",
                    "Eintrag aus dem geschützten Bereich in den Verlauf verschieben"
                )
            )
        } catch {
            // The history copy exists now; the vault copy could not be removed.
            showNotice(.actionFailedWithReason(L10n.string(
                "clipboard.protected.error.vaultRemovalFailed",
                "Der Eintrag steht jetzt im Verlauf, liegt aber weiterhin im geschützten Bereich."
            )))
            NotificationCenter.default.post(name: .displayPilotClipboardLibraryDidChange, object: nil)
            return
        }
        let removed = Set(records.map(\.id))
        protectedRecords.removeAll { removed.contains($0.id) }
        hasProtectedVaultRecords = !protectedRecords.isEmpty
        if scope == .protected, isProtectedVaultUnlocked {
            applyProtectedRecords(query: searchText)
        }
        NotificationCenter.default.post(name: .displayPilotClipboardLibraryDidChange, object: nil)
        showNotice(.movedToHistory)
    }

    /// Single entry point for every menu and drop surface. Snippets are not a
    /// silent filter: the plan rejects them and the notice names the reason.
    func moveSelectionToProtectedArea(itemIDs: [String]) {
        guard !isSessionSecuritySuspended, !isPerformingAction else { return }
        moveToProtectedArea(itemIDs: itemIDs.filter { !ClipboardShelfEntryIdentifier.isProtected($0) })
    }

    /// A context menu belongs to the clicked entry, but acts on the whole
    /// multi-selection when the clicked entry is part of it.
    func contextItemIDs(for itemID: String) -> [String] {
        let selected = isSelectingForDeletion
            ? selectedDeletionItemIDs
            : sequenceSelectionItemIDs
        return selected.contains(itemID) ? selected : [itemID]
    }

    /// Reports the blocking reason at the place of the action and clears the
    /// stored vault error again, so it cannot linger in the locked view.
    func presentProtectedMoveFailure(_ error: Error) {
        protectedVaultError = nil
        showNotice(.actionFailedWithReason(PrivacyRedactor.redactSensitiveText(
            error.localizedDescription
        )))
        DisplayPilotLog.clipboard.error(
            "Clipboard protected transfer failed without content disclosure"
        )
    }

    var transferService: ClipboardProtectedTransfer {
        ClipboardProtectedTransfer(
            vault: sensitiveVault,
            textExtractor: textExtractor,
            localDevice: settingsStore.localDevice
        )
    }
}
