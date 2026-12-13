import Foundation

extension WindowTabGroupStore {
    @discardableResult
    func add(_ target: WindowActionTarget, toGroup groupID: String) -> Bool {
        clearStatus()
        guard allowsRuntimeMutation,
              let member = resolvedMember(for: target),
              group(containing: member) == nil,
              let index = groups.firstIndex(where: { $0.id == groupID }),
              groups[index].members.count < WindowManagementSettings.maximumWindowTabGroupMemberCount
        else {
            lastError = L10n.string("windows.tabGroups.error.add", "Das Fenster konnte nicht hinzugefügt werden.")
            return false
        }
        var updatedGroup = groups[index]
        if updatedGroup.placement == nil,
           let selected = updatedGroup.members.first(where: { $0.id == updatedGroup.selectedMemberID }) {
            updatedGroup.placement = windowService.placement(for: selected)
        }
        updatedGroup.members.append(member)
        updatedGroup.selectedMemberID = member.id
        let previousMember = groups[index].members.first(where: {
            $0.id == groups[index].selectedMemberID
        })
        beginSelectionTransition()
        lastMessage = L10n.format(
            "windows.tabGroups.adding",
            "%@ wird zum Fensterstapel hinzugefügt …",
            member.displayName
        )
        let operationGeneration = runtimeGeneration
        selectionTask = Task { @MainActor [weak self] in
            guard let self else { return false }
            return await performAddition(
                member,
                previousMember: previousMember,
                updatedGroup: updatedGroup,
                groupID: groupID,
                runtimeGeneration: operationGeneration
            )
        }
        return true
    }

    func performAddition(
        _ member: WindowTabGroupMember,
        previousMember: WindowTabGroupMember?,
        updatedGroup: WindowTabGroup,
        groupID: String,
        runtimeGeneration operationGeneration: UInt64
    ) async -> Bool {
        var activatedFrame: CGRect?
        do {
            await awaitPendingSynchronization()
            guard allowsRuntimeMutation(generation: operationGeneration) else {
                failSelectionTransition()
                return false
            }
            let result = try await windowService.activateSelection(
                member,
                from: previousMember,
                in: updatedGroup,
            )
            guard allowsRuntimeMutation(generation: operationGeneration),
                  let index = groups.firstIndex(where: { $0.id == groupID })
            else {
                failSelectionTransition()
                return false
            }
            recordActivation(result)
            activatedFrame = result.appliedFrame
            var committedGroup = updatedGroup
            committedGroup.placement = result.placement
            groups[index] = committedGroup
            trackSelectionFocus(
                groupID: groupID,
                memberID: member.id,
                target: result.target
            )
        } catch {
            failSelectionTransition()
            lastError = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
            return false
        }
        activeGroupID = groupID
        markAvailable([member])
        persistGroups(refreshesAvailability: false)
        lastMessage = L10n.format(
            "windows.tabGroups.added",
            "%@ wurde zur Fenstergruppe hinzugefügt.",
            member.displayName
        )
        finishSelectionTransition(frameOverride: activatedFrame)
        return true
    }
}
