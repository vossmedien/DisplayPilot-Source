import Foundation

extension WindowTabGroupStore {
    func rename(groupID: String, name: String) {
        guard let index = groups.firstIndex(where: { $0.id == groupID }) else { return }
        groups[index].name = String(name.prefix(WindowTabGroup.maximumNameLength))
        persistGroups()
        refreshPresentation()
    }

    @discardableResult
    func delete(groupID: String) -> Bool {
        guard selectionTask == nil,
              allowsRuntimeMutation,
              let group = group(withID: groupID)
        else { return false }
        beginSelectionTransition()
        lastMessage = L10n.string(
            "windows.tabGroups.deleting",
            "Fensterstapel wird aufgelöst …"
        )
        let operationGeneration = runtimeGeneration
        selectionTask = Task { @MainActor [weak self] in
            guard let self else { return false }
            return await performDeletion(group, runtimeGeneration: operationGeneration)
        }
        return true
    }

    func performDeletion(
        _ group: WindowTabGroup,
        runtimeGeneration operationGeneration: UInt64
    ) async -> Bool {
        await awaitPendingSynchronization()
        guard allowsRuntimeMutation(generation: operationGeneration) else {
            failSelectionTransition()
            return false
        }
        let revealResult = await windowService.reveal(group.members)
        guard allowsRuntimeMutation(generation: operationGeneration), revealResult.succeeded else {
            failSelectionTransition()
            lastError = WindowTabGroupWindowError.visibilityRejected.localizedDescription
            return false
        }
        groups.removeAll(where: { $0.id == group.id })
        if activeGroupID == group.id { activeGroupID = nil }
        persistGroups(refreshesAvailability: false)
        lastMessage = L10n.string(
            "windows.tabGroups.deleted",
            "Fenstergruppe gelöscht. Alle verfügbaren Fenster sind wieder einzeln sichtbar."
        )
        finishSelectionTransition()
        return true
    }

    func group(containing member: WindowTabGroupMember) -> WindowTabGroup? {
        groups.first {
            $0.members.contains(where: { $0.id == member.id }) ||
                $0.members.contains(where: { isSameWindow($0, member) })
        }
    }

    /// Two members bound to live windows are the same only when their ids
    /// agree. The slot/title heuristic of `matches` exists to recover persisted
    /// members whose window is not resolved yet; applied to two live windows of
    /// the same application it confuses a new window with an existing member
    /// (every further Finder window shares a slot index with a stacked one).
    func isSameWindow(_ lhs: WindowTabGroupMember, _ rhs: WindowTabGroupMember) -> Bool {
        if lhs.id == rhs.id { return true }
        if windowService.hasRuntimeIdentity(lhs), windowService.hasRuntimeIdentity(rhs) {
            return false
        }
        return lhs.matches(rhs)
    }

    @discardableResult
    func failDisabled() -> Bool {
        lastError = L10n.string("windows.tabGroups.error.disabled", "Fenstergruppen sind deaktiviert.")
        return false
    }

    @discardableResult
    func failUnavailable() -> Bool {
        lastError = WindowTabGroupWindowError.windowUnavailable.localizedDescription
        return false
    }
}
