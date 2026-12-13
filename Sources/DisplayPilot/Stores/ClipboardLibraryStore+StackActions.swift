import Foundation

@MainActor
extension ClipboardLibraryStore {
    func createStack(direction: ClipboardStackDirection) async {
        let orderedIDs = items.compactMap { selectedItemIDs.contains($0.id) ? $0.id : nil }
        guard !orderedIDs.isEmpty else { return }
        let stack = ClipboardStack(itemIDs: orderedIDs, direction: direction)
        guard let actionGeneration = beginProductivityAction() else { return }
        defer { finishProductivityAction(actionGeneration) }
        do {
            let repository = try repositoryProvider.repository()
            try await repository.prepare()
            guard isCurrentProductivityAction(actionGeneration) else { return }
            try await repository.saveStack(stack)
            guard isCurrentProductivityAction(actionGeneration) else { return }
            activeStack = stack
            notifyStackChanged()
            selectedItemIDs.removeAll()
            showNotice(.stackCreated(stack.remainingCount))
        } catch {
            if isCurrentProductivityAction(actionGeneration) { present(error) }
        }
    }

    func appendToStack(itemID: String) async {
        guard rawItemsByID[itemID] != nil else { return }
        var ids = activeStack?.remainingItemIDs ?? []
        if !ids.contains(itemID) { ids.append(itemID) }
        let stack = ClipboardStack(
            id: activeStack?.id ?? UUID().uuidString,
            itemIDs: ids,
            direction: activeStack?.direction ?? .firstInFirstOut
        )
        guard let actionGeneration = beginProductivityAction() else { return }
        defer { finishProductivityAction(actionGeneration) }
        do {
            let repository = try repositoryProvider.repository()
            try await repository.prepare()
            guard isCurrentProductivityAction(actionGeneration) else { return }
            try await repository.saveStack(stack)
            guard isCurrentProductivityAction(actionGeneration) else { return }
            activeStack = stack
            notifyStackChanged()
            showNotice(.stackCreated(stack.remainingCount))
        } catch {
            if isCurrentProductivityAction(actionGeneration) { present(error) }
        }
    }

    func clearStack() async {
        guard let stack = activeStack else { return }
        guard let actionGeneration = beginProductivityAction() else { return }
        defer { finishProductivityAction(actionGeneration) }
        do {
            let repository = try repositoryProvider.repository()
            try await repository.prepare()
            guard isCurrentProductivityAction(actionGeneration) else { return }
            try await repository.deleteStack(id: stack.id)
            guard isCurrentProductivityAction(actionGeneration) else { return }
            activeStack = nil
            notifyStackChanged()
            if selection == .stack { selection = .history }
            showNotice(.stackCleared)
            reloadItems()
        } catch {
            if isCurrentProductivityAction(actionGeneration) { present(error) }
        }
    }

    func copyNextStackItem() async {
        guard var stack = activeStack, let itemID = stack.nextItemID else { return }
        guard let actionGeneration = beginProductivityAction() else { return }
        defer { finishProductivityAction(actionGeneration) }
        guard let item = try? await preparedItem(id: itemID) else {
            if isCurrentProductivityAction(actionGeneration) {
                await removeUnavailableStackItems(actionGeneration: actionGeneration)
            }
            return
        }
        guard isCurrentProductivityAction(actionGeneration) else { return }
        do {
            try await pasteService.copyOnly(item, asPlainText: false)
            guard isCurrentProductivityAction(actionGeneration) else { return }
            stack.advance()
            let repository = try repositoryProvider.repository()
            if stack.isActive {
                try await repository.saveStack(stack)
                guard isCurrentProductivityAction(actionGeneration) else { return }
                activeStack = stack
            } else {
                try await repository.deleteStack(id: stack.id)
                guard isCurrentProductivityAction(actionGeneration) else { return }
                activeStack = nil
            }
            notifyStackChanged()
            showNotice(.copied)
            if selection == .stack { reloadItems() }
        } catch {
            if isCurrentProductivityAction(actionGeneration) { present(error) }
        }
    }
}
