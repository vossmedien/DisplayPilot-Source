import Foundation

extension WindowTabGroupStore {
    @discardableResult
    func select(groupID: String, memberID: String) -> Bool {
        clearStatus()
        guard selectionTask == nil,
              allowsRuntimeMutation,
              let groupIndex = groups.firstIndex(where: { $0.id == groupID }),
              let targetMember = groups[groupIndex].members.first(where: { $0.id == memberID })
        else { return failUnavailable() }
        let previousMember = groups[groupIndex].members.first(where: {
            $0.id == groups[groupIndex].selectedMemberID
        })
        if previousMember?.id == targetMember.id {
            activeGroupID = groupID
            refreshPresentation()
            return true
        }
        if groups[groupIndex].placement == nil,
           let current = previousMember {
            groups[groupIndex].placement = windowService.placement(for: current)
        }
        var updatedGroup = groups[groupIndex]
        updatedGroup.selectedMemberID = targetMember.id
        beginSelectionTransition()
        lastMessage = L10n.format(
            "windows.tabGroups.selecting",
            "%@ wird aktiviert …",
            targetMember.displayName
        )
        let operationGeneration = runtimeGeneration
        selectionTask = Task { @MainActor [weak self] in
            guard let self else { return false }
            return await performSelection(
                targetMember,
                from: previousMember,
                updatedGroup: updatedGroup,
                groupID: groupID,
                runtimeGeneration: operationGeneration
            )
        }
        return true
    }

    func performSelection(
        _ targetMember: WindowTabGroupMember,
        from previousMember: WindowTabGroupMember?,
        updatedGroup: WindowTabGroup,
        groupID: String,
        runtimeGeneration operationGeneration: UInt64
    ) async -> Bool {
        let performanceInterval = DisplayPilotPerformanceTracer.begin(
            "Window-Tab-Select",
            budgetMilliseconds: 100
        )
        defer { DisplayPilotPerformanceTracer.end(performanceInterval) }
        do {
            await awaitPendingSynchronization()
            guard allowsRuntimeMutation(generation: operationGeneration) else {
                failSelectionTransition()
                return false
            }
            let result = try await windowService.activateSelection(
                targetMember,
                from: previousMember,
                in: updatedGroup
            )
            guard allowsRuntimeMutation(generation: operationGeneration),
                  let groupIndex = groups.firstIndex(where: { $0.id == groupID })
            else {
                failSelectionTransition()
                return false
            }
            var committedGroup = updatedGroup
            recordActivation(result)
            committedGroup.placement = result.placement
            groups[groupIndex] = committedGroup
            activeGroupID = groupID
            trackSelectionFocus(
                groupID: groupID,
                memberID: targetMember.id,
                target: result.target
            )
            persistGroups(refreshesAvailability: false)
            lastMessage = L10n.format(
                "windows.tabGroups.selected",
                "%@ ist jetzt aktiv.",
                targetMember.displayName
            )
            finishSelectionTransition(frameOverride: result.appliedFrame)
            return true
        } catch {
            cancelSelectionTransition()
            lastError = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
            return false
        }
    }

    @discardableResult
    func selectRelative(groupID: String, offset: Int) -> Bool {
        guard allowsRuntimeMutation,
              let group = group(withID: groupID), !group.members.isEmpty else {
            return failUnavailable()
        }
        let selectedIndex = group.members.firstIndex(where: { $0.id == group.selectedMemberID }) ?? 0
        for distance in 1...group.members.count {
            let index = (selectedIndex + (offset >= 0 ? distance : -distance) + group.members.count * 2)
                % group.members.count
            let member = group.members[index]
            guard windowService.resolve(member) != nil else { continue }
            return select(groupID: groupID, memberID: member.id)
        }
        return failUnavailable()
    }
}
