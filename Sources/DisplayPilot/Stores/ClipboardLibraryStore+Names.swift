import Foundation

@MainActor
extension ClipboardLibraryStore {
    func beginRenaming(itemID: String) {
        guard !isSessionSecuritySuspended, !isPerformingAction,
              let item = rawItemsByID[itemID] else { return }
        var automatic = item
        automatic.customName = nil
        pendingItemName = ClipboardItemNameEditRequest(
            itemID: itemID, customName: item.customName?.value,
            automaticName: presentationBuilder.makeItem(from: automatic).title
        )
    }

    func saveName(_ request: ClipboardItemNameEditRequest, value: String?) async throws {
        guard pendingItemName?.id == request.id,
              let token = beginProductivityAction() else { throw CancellationError() }
        defer { finishProductivityAction(token) }
        let repository = try repositoryProvider.repository()
        try await repository.prepare()
        guard isCurrentProductivityAction(token) else { throw CancellationError() }
        let updated = try await repository.renameItem(
            itemID: request.itemID, name: value, deviceIdentifier: settingsStore.localDevice.identifier
        )
        guard isCurrentProductivityAction(token) else { throw CancellationError() }
        rawItemsByID[updated.id] = updated
        if let index = items.firstIndex(where: { $0.id == updated.id }) {
            items[index] = presentationBuilder.makeItem(from: updated)
        }
        pendingItemName = nil
        NotificationCenter.default.post(name: .displayPilotClipboardLibraryDidChange, object: nil)
        reloadItems()
    }
}
