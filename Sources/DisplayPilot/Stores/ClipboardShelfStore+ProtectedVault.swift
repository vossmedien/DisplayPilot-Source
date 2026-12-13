import Foundation

@MainActor
extension ClipboardShelfStore {
    func lockProtectedVault() {
        pendingItemName = nil
        invalidateTrackedActions()
        cancelProtectedVaultRefresh()
        isProtectedVaultUnlocked = false
        openedProtectedVaultForMove = false
        protectedRecords.removeAll(keepingCapacity: false)
        protectedRecordsByCellID.removeAll(keepingCapacity: false)
        if scope == .protected {
            cells.removeAll(keepingCapacity: false)
            selectedItemID = nil
            previewedItemID = nil
            sequenceSelectionItemIDs = []
            loadState = .protectedLocked
        }
        let previousLock = protectedVaultLockTask
        protectedVaultLockTask = Task { [sensitiveVault] in
            await previousLock?.value
            await sensitiveVault.lock()
        }
    }

    func protectedVaultDidChange() {
        guard !isSessionSecuritySuspended else { return }
        cancelProtectedVaultRefresh()
        let generation = protectedVaultRefreshGeneration

        guard isPresented, scope == .protected, isProtectedVaultUnlocked else {
            protectedVaultRefreshTask = Task { [weak self] in
                guard let self else { return }
                let hasRecords = await self.sensitiveVault.hasStoredRecords()
                guard !Task.isCancelled,
                      generation == self.protectedVaultRefreshGeneration,
                      !self.isSessionSecuritySuspended else { return }
                self.hasProtectedVaultRecords = hasRecords
                self.protectedVaultRefreshTask = nil
            }
            return
        }

        let query = searchText
        protectedVaultRefreshTask = Task { [weak self] in
            guard let self else { return }
            do {
                let records = try await self.sensitiveVault.recordsIfUnlocked()
                guard !Task.isCancelled,
                      generation == self.protectedVaultRefreshGeneration,
                      !self.isSessionSecuritySuspended,
                      self.isPresented,
                      self.scope == .protected,
                      self.isProtectedVaultUnlocked else { return }
                guard let records else { self.lockProtectedVault(); return }
                self.protectedRecords = records
                self.hasProtectedVaultRecords = !records.isEmpty
                self.protectedVaultError = nil
                self.applyProtectedRecords(query: query)
                self.protectedVaultRefreshTask = nil
            } catch {
                guard !Task.isCancelled,
                      generation == self.protectedVaultRefreshGeneration,
                      !self.isSessionSecuritySuspended,
                      self.isPresented,
                      self.scope == .protected,
                      self.isProtectedVaultUnlocked else { return }
                self.protectedVaultError = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
                self.lockProtectedVault()
            }
        }
    }

    func cancelProtectedVaultRefresh() {
        protectedVaultRefreshGeneration &+= 1
        protectedVaultRefreshTask?.cancel()
        protectedVaultRefreshTask = nil
    }

    func loadProtectedVault(query: String) {
        guard isProtectedVaultUnlocked else {
            loadState = .protectedLocked
            cells = []
            selectedItemID = nil
            return
        }
        applyProtectedRecords(query: query)
    }

    func deleteProtectedRecord(_ record: SensitiveClipboardVaultRecord, preferredIndex: Int) {
        deleteProtectedRecords([record], preferredIndex: preferredIndex)
    }

    func deleteProtectedRecords(_ records: [SensitiveClipboardVaultRecord], preferredIndex: Int) {
        guard scope == .protected,
              isProtectedVaultUnlocked,
              !records.isEmpty,
              records.allSatisfy({ protectedRecordsByCellID[ClipboardShelfEntryIdentifier.protected($0.id)] == $0 }),
              let token = beginTrackedAction()
        else { return }
        let ids = Set(records.map(\.id))
        let cellIDs = Set(ids.map(ClipboardShelfEntryIdentifier.protected))
        cancelProtectedVaultRefresh()
        beginProtectedVaultAuthentication(token)
        let task = Task { [weak self] in
            guard let self else { return }
            defer {
                _ = self.finishProtectedVaultAuthentication(token, restoringPresentation: false)
                self.finishTrackedAction(token)
            }
            do {
                guard self.isTrackedActionCurrent(token), self.isProtectedVaultUnlocked else { return }
                try await self.sensitiveVault.deleteRecords(
                    ids: ids,
                    reason: L10n.string(
                        "clipboard.vault.auth.delete",
                        "Eintrag aus dem geschützten Tresor löschen"
                    )
                )
                guard self.isTrackedActionCurrent(token), self.isProtectedVaultUnlocked else { return }
                guard self.finishProtectedVaultAuthentication(token, restoringPresentation: true) else {
                    self.hide()
                    return
                }
                self.protectedRecords.removeAll { ids.contains($0.id) }
                self.sequenceSelectionItemIDs.removeAll { cellIDs.contains($0) }
                self.hasProtectedVaultRecords = !self.protectedRecords.isEmpty
                self.applyProtectedRecords(query: self.searchText, preferredIndex: preferredIndex)
                self.showNotice(.deleted)
                NotificationCenter.default.post(name: .displayPilotClipboardLibraryDidChange, object: nil)
            } catch {
                guard self.isTrackedActionCurrent(token) else { return }
                _ = self.finishProtectedVaultAuthentication(token, restoringPresentation: true)
                // A failed mutation invalidates the service's authenticated
                // snapshot too. Keep the panel open, but discard its plaintext.
                self.lockProtectedVault()
                self.protectedVaultError = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
                self.showNotice(.actionFailed)
            }
        }
        bindActionTask(task, to: token)
    }

    func protectedClipboardItem(from record: SensitiveClipboardVaultRecord) -> ClipboardItem {
        return ClipboardItem(
            id: ClipboardShelfEntryIdentifier.protected(record.id),
            kind: .text,
            representations: [
                ClipboardRepresentation(
                    representationIndex: 0,
                    typeIdentifier: "public.utf8-plain-text",
                    kind: .plainText,
                    data: Data(record.text.utf8)
                ),
                ClipboardRepresentation(
                    representationIndex: 1,
                    typeIdentifier: ClipboardPasteboardTypes.concealed,
                    kind: .custom,
                    data: Data("1".utf8)
                ),
                ClipboardRepresentation(
                    representationIndex: 2,
                    typeIdentifier: ClipboardPasteboardTypes.transient,
                    kind: .custom,
                    data: Data("1".utf8)
                )
            ],
            source: ClipboardSource(
                bundleIdentifier: record.sourceExtensionID,
                applicationName: record.title,
                deviceIdentifier: settingsStore.localDevice.identifier,
                deviceName: settingsStore.localDevice.name,
                confidence: .exact,
                webURL: record.sourceWebURL
            ),
            occurredAt: record.createdAt,
            observedAt: record.createdAt,
            sequence: 0,
            title: record.title,
            customName: record.customName,
            classifications: [.text]
        )
    }

    func applyProtectedRecords(query: String, preferredIndex: Int = 0) {
        let normalizedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let visible = protectedRecords.filter { record in
            normalizedQuery.isEmpty
                || record.title.localizedCaseInsensitiveContains(normalizedQuery)
                || record.customName?.value?.localizedCaseInsensitiveContains(normalizedQuery) == true
                || record.text.localizedCaseInsensitiveContains(normalizedQuery)
                || record.sourceWebURL?.localizedCaseInsensitiveContains(normalizedQuery) == true
        }
        protectedRecordsByCellID = Dictionary(uniqueKeysWithValues: protectedRecords.map {
            (ClipboardShelfEntryIdentifier.protected($0.id), $0)
        })
        cells = visible.map { ClipboardShelfCellModel(item: presentationBuilder.makeItem(from: $0)) }
        selectedItemID = cells.isEmpty ? nil : cells[min(preferredIndex, cells.count - 1)].id
        previewedItemID = nil
        loadState = cells.isEmpty ? .empty : .ready
    }
}
