import Foundation

extension WindowTabGroupStore {
    @discardableResult
    func close(groupID: String, memberID: String) -> Bool {
        clearStatus()
        guard selectionTask == nil,
              isRuntimeActive,
              !isSessionSecuritySuspended,
              isEnabled,
              featureAccessProvider(.windowTabGroups),
              let group = group(withID: groupID),
              group.members.contains(where: { $0.id == memberID })
        else { return failUnavailable() }

        beginSelectionTransition()
        lastMessage = L10n.string(
            "windows.tabGroups.closing",
            "Fenster wird geschlossen …"
        )
        let operationGeneration = runtimeGeneration
        selectionTask = Task { @MainActor [weak self] in
            guard let self else { return false }
            return await performCloseRequest(
                groupID: groupID,
                memberID: memberID,
                runtimeGeneration: operationGeneration
            )
        }
        return true
    }

    func performCloseRequest(
        groupID: String,
        memberID: String,
        runtimeGeneration operationGeneration: UInt64
    ) async -> Bool {
        await awaitPendingSynchronization()
        guard isCloseReconciliationCurrent(operationGeneration),
              let groupIndex = groups.firstIndex(where: { $0.id == groupID }),
              let member = groups[groupIndex].members.first(where: { $0.id == memberID })
        else {
            failSelectionTransition()
            return false
        }

        var frameOverride: CGRect?
        do {
            let previous = groups[groupIndex].members.first(where: {
                $0.id == groups[groupIndex].selectedMemberID
            })
            if previous?.id != member.id {
                var updatedGroup = groups[groupIndex]
                updatedGroup.selectedMemberID = member.id
                let result = try await windowService.activateSelection(
                    member,
                    from: previous,
                    in: updatedGroup
                )
                guard isCloseReconciliationCurrent(operationGeneration) else {
                    failSelectionTransition()
                    return false
                }
                recordActivation(result)
                updatedGroup.placement = result.placement
                groups[groupIndex] = updatedGroup
                activeGroupID = groupID
                trackSelectionFocus(
                    groupID: groupID,
                    memberID: member.id,
                    target: result.target
                )
                persistGroups(refreshesAvailability: false)
                frameOverride = result.appliedFrame
            }

            guard isCloseReconciliationCurrent(operationGeneration) else {
                failSelectionTransition()
                return false
            }
            try await windowService.requestClose(member)
        } catch {
            failSelectionTransition()
            lastError = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
            return false
        }

        closeIntentsByMemberID[member.id] = WindowTabGroupCloseIntent(
            groupID: groupID,
            memberID: member.id,
            expiresAt: CFAbsoluteTimeGetCurrent() + 30
        )
        guard isCloseReconciliationCurrent(operationGeneration) else {
            Task { @MainActor [weak self] in
                self?.scheduleCloseReconciliation()
            }
            return true
        }
        lastMessage = L10n.string(
            "windows.tabGroups.closeRequested",
            "Schließen angefordert. Ein Speichern-Dialog der App bleibt vollständig bedienbar."
        )
        finishSelectionTransition(frameOverride: frameOverride)
        scheduleCloseReconciliation()
        return true
    }
}
