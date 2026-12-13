import AppKit
import Foundation

extension WindowTabGroupStore {
    func canPreviewMerge(
        dragged sourceTarget: WindowActionTarget,
        onto destinationTarget: WindowActionTarget
    ) -> Bool {
        guard allowsRuntimeMutation,
              !WindowTargetResolver.stableIdentityMatches(
                  original: sourceTarget,
                  refreshed: destinationTarget
              )
        else { return false }

        let sourceMember = windowService.cachedMember(for: sourceTarget, in: groups)
        let destinationMember = windowService.cachedMember(for: destinationTarget, in: groups)
        let sourceGroup = sourceMember.flatMap { group(containing: $0) }
        let destinationGroup = destinationMember.flatMap { group(containing: $0) }
        if let sourceGroup, let destinationGroup, sourceGroup.id == destinationGroup.id {
            return false
        }
        if sourceGroup == nil,
           destinationGroup == nil,
           groups.count >= WindowManagementSettings.maximumWindowTabGroupCount {
            return false
        }

        let sourceCount = sourceGroup?.members.count ?? 1
        let destinationCount = destinationGroup?.members.count ?? 1
        return sourceCount + destinationCount <=
            WindowManagementSettings.maximumWindowTabGroupMemberCount
    }

    func canMerge(
        dragged sourceTarget: WindowActionTarget,
        onto destinationTarget: WindowActionTarget
    ) -> Bool {
        guard allowsRuntimeMutation,
              let sourceCandidate = resolvedMember(for: sourceTarget),
              let destinationCandidate = resolvedMember(for: destinationTarget),
              !isSameWindow(sourceCandidate, destinationCandidate)
        else { return false }

        let sourceGroup = group(containing: sourceCandidate)
        let destinationGroup = group(containing: destinationCandidate)
        if let sourceGroup, let destinationGroup, sourceGroup.id == destinationGroup.id {
            return false
        }
        if sourceGroup == nil,
           destinationGroup == nil,
           groups.count >= WindowManagementSettings.maximumWindowTabGroupCount {
            return false
        }

        let uniqueMembers = mergedMembers(
            sourceCandidate: sourceCandidate,
            destinationCandidate: destinationCandidate,
            sourceGroup: sourceGroup,
            destinationGroup: destinationGroup
        )
        return uniqueMembers.count <= WindowManagementSettings.maximumWindowTabGroupMemberCount
    }

    @discardableResult
    func merge(
        dragged sourceTarget: WindowActionTarget,
        onto destinationTarget: WindowActionTarget
    ) -> Bool {
        clearStatus()
        guard selectionTask == nil,
              canMerge(dragged: sourceTarget, onto: destinationTarget),
              let sourceCandidate = resolvedMember(for: sourceTarget),
              let destinationCandidate = resolvedMember(for: destinationTarget)
        else {
            DisplayPilotLog.windows.info(
                "Window tab group merge state=storeRejected busy=\(self.selectionTask != nil, privacy: .public)"
            )
            lastError = L10n.string(
                "windows.tabGroups.error.merge",
                "Diese Fenster können nicht zu einem Fensterstapel zusammengeführt werden."
            )
            return false
        }

        let sourceGroup = group(containing: sourceCandidate)
        let destinationGroup = group(containing: destinationCandidate)
        let sourceMember = sourceGroup?.members.first(where: { isSameWindow($0, sourceCandidate) })
            ?? sourceCandidate
        let destinationMember = destinationGroup?.members.first(where: { isSameWindow($0, destinationCandidate) })
            ?? destinationCandidate
        let members = mergedMembers(
            sourceCandidate: sourceMember,
            destinationCandidate: destinationMember,
            sourceGroup: sourceGroup,
            destinationGroup: destinationGroup
        )
        let name = destinationGroup?.name
            ?? sourceGroup?.name
            ?? L10n.format(
                "windows.tabGroups.defaultName",
                "%@ + %@",
                destinationMember.displayName,
                sourceMember.displayName
            )
        let mergedGroup = WindowTabGroup(
            id: destinationGroup?.id ?? sourceGroup?.id ?? UUID().uuidString,
            name: name,
            members: members,
            selectedMemberID: sourceMember.id,
            placement: destinationGroup?.placement ?? mergePlacement(for: destinationTarget)
        )

        let replacedIDs = Set([sourceGroup?.id, destinationGroup?.id].compactMap { $0 })
        beginSelectionTransition()
        lastMessage = L10n.string(
            "windows.tabGroups.merging",
            "Fenster werden zu einem Stapel zusammengeführt …"
        )
        let operationGeneration = runtimeGeneration
        selectionTask = Task { @MainActor [weak self] in
            guard let self else { return false }
            return await performMerge(
                sourceMember: sourceMember,
                destinationMember: destinationMember,
                mergedGroup: mergedGroup,
                replacedGroupIDs: replacedIDs,
                runtimeGeneration: operationGeneration
            )
        }
        return true
    }

    private func performMerge(
        sourceMember: WindowTabGroupMember,
        destinationMember: WindowTabGroupMember,
        mergedGroup: WindowTabGroup,
        replacedGroupIDs: Set<String>,
        runtimeGeneration operationGeneration: UInt64
    ) async -> Bool {
        do {
            await awaitPendingSynchronization()
            guard allowsRuntimeMutation(generation: operationGeneration) else {
                failSelectionTransition()
                return false
            }
            let result = try await windowService.activateSelection(
                sourceMember,
                from: destinationMember,
                in: mergedGroup
            )
            guard allowsRuntimeMutation(generation: operationGeneration) else {
                failSelectionTransition()
                return false
            }

            var committedGroup = mergedGroup
            committedGroup.placement = result.placement
            let insertionIndex = groups.firstIndex(where: {
                replacedGroupIDs.contains($0.id)
            }) ?? groups.count
            groups.removeAll(where: { replacedGroupIDs.contains($0.id) })
            groups.insert(committedGroup, at: min(insertionIndex, groups.count))
            activeGroupID = committedGroup.id
            pendingMember = nil
            recordActivation(result)
            trackSelectionFocus(
                groupID: committedGroup.id,
                memberID: sourceMember.id,
                target: result.target
            )
            markAvailable(committedGroup.members)
            persistGroups(refreshesAvailability: false)
            lastMessage = L10n.string(
                "windows.tabGroups.merged",
                "Fenster wurden zu einem Stapel zusammengeführt."
            )
            finishSelectionTransition(frameOverride: result.appliedFrame)
            return true
        } catch {
            DisplayPilotLog.windows.error(
                "Window tab group merge state=activationFailed"
            )
            cancelSelectionTransition()
            lastError = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
            return false
        }
    }

    private func mergePlacement(
        for destination: WindowActionTarget
    ) -> WindowTabGroupPlacement? {
        let frame = destination.frameFingerprint
        guard let screen = WindowRecoveryService.bestScreen(for: frame) else { return nil }
        return WindowTabGroupPlacement(
            normalizedFrame: WindowRecoveryService.normalizedFrame(
                frame,
                in: screen.visibleFrame
            ),
            displayID: screen.displayPersistentID,
            spaceReference: nil
        ).normalized()
    }

    private func mergedMembers(
        sourceCandidate: WindowTabGroupMember,
        destinationCandidate: WindowTabGroupMember,
        sourceGroup: WindowTabGroup?,
        destinationGroup: WindowTabGroup?
    ) -> [WindowTabGroupMember] {
        var result: [WindowTabGroupMember] = []
        let candidates = (destinationGroup?.members ?? [destinationCandidate])
            + (sourceGroup?.members ?? [sourceCandidate])
        for member in candidates where !result.contains(where: { isSameWindow($0, member) }) {
            result.append(member)
        }
        return result
    }
}
