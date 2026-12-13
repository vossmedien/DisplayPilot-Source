import Foundation

@MainActor
extension ClipboardShelfStore {
    func beginRenaming(itemID: String) {
        guard isPresented, !isSessionSecuritySuspended, !isPerformingAction,
              runtimeAccessProvider(.clipboardShelf) else { return }
        if let item = rawItemsByID[itemID] {
            var automatic = item
            automatic.customName = nil
            pendingItemName = ClipboardItemNameEditRequest(
                itemID: itemID, customName: item.customName?.value,
                automaticName: presentationBuilder.makeItem(from: automatic).title
            )
        } else if isProtectedVaultUnlocked, let record = protectedRecordsByCellID[itemID] {
            pendingItemName = ClipboardItemNameEditRequest(
                itemID: itemID, customName: record.customName?.value, automaticName: record.title
            )
        }
    }

    func saveName(_ request: ClipboardItemNameEditRequest, value: String?) async throws {
        guard pendingItemName?.id == request.id,
              let token = beginTrackedAction() else { throw CancellationError() }
        defer { finishTrackedAction(token) }
        if let record = protectedRecordsByCellID[request.itemID] {
            guard isProtectedVaultUnlocked else { throw CancellationError() }
            let updated = try await sensitiveVault.rename(id: record.id, name: value)
            guard isTrackedActionCurrent(token), isProtectedVaultUnlocked else { throw CancellationError() }
            if let index = protectedRecords.firstIndex(where: { $0.id == record.id }) {
                protectedRecords[index] = updated
            }
            let selection = cells.firstIndex { $0.id == request.itemID } ?? 0
            applyProtectedRecords(query: searchText, preferredIndex: selection)
        } else {
            let repository = try repositoryProvider.repository()
            try await repository.prepare()
            guard isTrackedActionCurrent(token) else { throw CancellationError() }
            let updated = try await repository.renameItem(
                itemID: request.itemID, name: value, deviceIdentifier: settingsStore.localDevice.identifier
            )
            guard isTrackedActionCurrent(token) else { throw CancellationError() }
            rawItemsByID[updated.id] = updated
            let presentation = presentationBuilder.makeItem(from: updated)
            presentationItemsByID[updated.id] = presentation
            if let index = cells.firstIndex(where: { $0.id == updated.id }) {
                cells[index] = ClipboardShelfCellModel(item: presentation)
            }
            baseRevision = -1
        }
        pendingItemName = nil
        NotificationCenter.default.post(name: .displayPilotClipboardLibraryDidChange, object: nil)
    }
}
