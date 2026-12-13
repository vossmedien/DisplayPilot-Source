import Foundation

extension WindowTabGroupStore {
    func reconcileRequestedClosures() {
        let operationGeneration = runtimeGeneration
        guard isCloseReconciliationCurrent(operationGeneration),
              selectionTask == nil,
              !closeIntentsByMemberID.isEmpty
        else { return }
        let now = CFAbsoluteTimeGetCurrent()
        closeIntentsByMemberID = closeIntentsByMemberID.filter { _, intent in
            intent.expiresAt > now && group(withID: intent.groupID)?
                .members.contains(where: { $0.id == intent.memberID }) == true
        }
        guard !closeIntentsByMemberID.isEmpty else { return }

        refreshAvailability()
        guard isCloseReconciliationCurrent(operationGeneration),
              let intent = closeIntentsByMemberID.values.first(where: {
                  !availableMemberIDs.contains($0.memberID)
              })
        else { return }

        beginSelectionTransition()
        selectionTask = Task { @MainActor [weak self] in
            guard let self else { return false }
            return await performClosedMemberRemoval(
                intent,
                runtimeGeneration: operationGeneration
            )
        }
    }

    func scheduleCloseReconciliation() {
        let scheduledGeneration = runtimeGeneration
        guard isCloseReconciliationCurrent(scheduledGeneration),
              !closeIntentsByMemberID.isEmpty
        else { return }
        closeReconciliationTask?.cancel()
        closeReconciliationTask = Task { @MainActor [weak self] in
            let delays: [Duration] = [
                .milliseconds(150), .milliseconds(350), .milliseconds(750),
                .milliseconds(1_750), .seconds(4), .seconds(8), .seconds(15)
            ]
            for delay in delays {
                do { try await Task.sleep(for: delay) } catch { return }
                guard let self,
                      isCloseReconciliationCurrent(scheduledGeneration)
                else { return }
                reconcileRequestedClosures()
                if closeIntentsByMemberID.isEmpty { break }
            }
            guard let self,
                  isCloseReconciliationCurrent(scheduledGeneration)
            else { return }
            closeIntentsByMemberID = closeIntentsByMemberID.filter { _, intent in
                intent.expiresAt > CFAbsoluteTimeGetCurrent()
            }
            closeReconciliationTask = nil
        }
    }

    func resumeDeferredCloseReconciliation() {
        guard !closeIntentsByMemberID.isEmpty else { return }
        let nextExpiry = CFAbsoluteTimeGetCurrent() + 30
        closeIntentsByMemberID = closeIntentsByMemberID.mapValues { intent in
            WindowTabGroupCloseIntent(
                groupID: intent.groupID,
                memberID: intent.memberID,
                expiresAt: nextExpiry
            )
        }
        scheduleCloseReconciliation()
    }

    func performClosedMemberRemoval(
        _ intent: WindowTabGroupCloseIntent,
        runtimeGeneration operationGeneration: UInt64
    ) async -> Bool {
        guard isCloseReconciliationCurrent(operationGeneration),
              let groupIndex = groups.firstIndex(where: { $0.id == intent.groupID }),
              let closedIndex = groups[groupIndex].members.firstIndex(where: {
                  $0.id == intent.memberID
              })
        else { return false }

        let originalGroup = groups[groupIndex]
        var updatedGroup = originalGroup
        updatedGroup.members.remove(at: closedIndex)
        let fallbackIndex = min(closedIndex, max(0, updatedGroup.members.count - 1))
        let fallback = updatedGroup.members.isEmpty ? nil : updatedGroup.members[fallbackIndex]
        updatedGroup.selectedMemberID = fallback?.id

        do {
            if updatedGroup.members.count >= 2, let fallback {
                let result = try await windowService.activateSelection(
                    fallback,
                    from: nil,
                    in: updatedGroup
                )
                guard isCloseReconciliationCurrent(operationGeneration) else { return false }
                finishClosedMemberRemoval(
                    intent,
                    groupIndex: groupIndex,
                    updatedGroup: updatedGroup,
                    fallback: fallback,
                    result: result
                )
                return true
            }
            if let fallback {
                _ = try await windowService.activate(
                    fallback,
                    in: updatedGroup,
                    placement: originalGroup.placement
                )
                guard isCloseReconciliationCurrent(operationGeneration) else { return false }
            }
        } catch {
            guard isCloseReconciliationCurrent(operationGeneration) else { return false }
            let reveal = await windowService.reveal(updatedGroup.members)
            guard isCloseReconciliationCurrent(operationGeneration) else { return false }
            if !reveal.succeeded {
                lastError = WindowTabGroupWindowError.visibilityRejected.localizedDescription
            }
        }

        guard isCloseReconciliationCurrent(operationGeneration) else { return false }
        dissolveClosedMemberGroup(intent, originalGroup: originalGroup)
        return true
    }

    private func finishClosedMemberRemoval(
        _ intent: WindowTabGroupCloseIntent,
        groupIndex: Int,
        updatedGroup: WindowTabGroup,
        fallback: WindowTabGroupMember,
        result: WindowTabGroupActivationResult
    ) {
        recordActivation(result)
        var committedGroup = updatedGroup
        committedGroup.placement = result.placement
        groups[groupIndex] = committedGroup
        activeGroupID = committedGroup.id
        trackSelectionFocus(groupID: committedGroup.id, memberID: fallback.id, target: result.target)
        persistGroups(refreshesAvailability: false)
        closeIntentsByMemberID.removeValue(forKey: intent.memberID)
        markUnavailable(memberID: intent.memberID)
        lastMessage = L10n.string(
            "windows.tabGroups.closed",
            "Fenster geschlossen. Der Stapel wurde aktualisiert."
        )
        finishSelectionTransition(frameOverride: result.appliedFrame)
    }

    private func dissolveClosedMemberGroup(
        _ intent: WindowTabGroupCloseIntent,
        originalGroup: WindowTabGroup
    ) {
        groups.removeAll(where: { $0.id == originalGroup.id })
        if activeGroupID == originalGroup.id { activeGroupID = nil }
        presentation = nil
        closeIntentsByMemberID.removeValue(forKey: intent.memberID)
        markUnavailable(memberID: intent.memberID)
        persistGroups(refreshesAvailability: false)
        lastMessage = L10n.string(
            "windows.tabGroups.closedDissolved",
            "Fenster geschlossen. Der verbleibende Stapel wurde aufgelöst."
        )
        finishSelectionTransition()
    }
}
