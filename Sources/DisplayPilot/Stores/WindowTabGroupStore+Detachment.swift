import Foundation

extension WindowTabGroupStore {
    @discardableResult
    func detach(_ target: WindowActionTarget) -> Bool {
        clearStatus()
        guard allowsRuntimeMutation,
              let member = resolvedMember(for: target),
              let groupIndex = groups.firstIndex(where: {
                  $0.members.contains(where: { isSameWindow($0, member) })
              }) else {
            lastError = L10n.string("windows.tabGroups.error.notGrouped", "Dieses Fenster ist nicht gruppiert.")
            return false
        }
        let originalGroup = groups[groupIndex]
        guard let detachedMember = originalGroup.members.first(where: { isSameWindow($0, member) }) else {
            return failUnavailable()
        }
        return detachMember(
            detachedMember,
            fromGroupAt: groupIndex,
            dropLocation: nil
        )
    }

    @discardableResult
    func detach(
        groupID: String,
        memberID: String,
        dropLocation: CGPoint? = nil
    ) -> Bool {
        clearStatus()
        guard allowsRuntimeMutation,
              let groupIndex = groups.firstIndex(where: { $0.id == groupID }),
              let member = groups[groupIndex].members.first(where: { $0.id == memberID })
        else { return failUnavailable() }
        return detachMember(
            member,
            fromGroupAt: groupIndex,
            dropLocation: dropLocation
        )
    }

    func detachMember(
        _ detachedMember: WindowTabGroupMember,
        fromGroupAt groupIndex: Int,
        dropLocation: CGPoint?
    ) -> Bool {
        guard selectionTask == nil, allowsRuntimeMutation else { return failUnavailable() }
        let originalGroup = groups[groupIndex]
        beginSelectionTransition()
        lastMessage = L10n.string(
            "windows.tabGroups.detaching",
            "Fenster wird aus dem Stapel gelöst …"
        )
        let operationGeneration = runtimeGeneration
        selectionTask = Task { @MainActor [weak self] in
            guard let self else { return false }
            return await performDetachment(
                detachedMember,
                from: originalGroup,
                dropLocation: dropLocation,
                runtimeGeneration: operationGeneration
            )
        }
        return true
    }

    func performDetachment(
        _ detachedMember: WindowTabGroupMember,
        from originalGroup: WindowTabGroup,
        dropLocation: CGPoint?,
        runtimeGeneration operationGeneration: UInt64
    ) async -> Bool {
        await awaitPendingSynchronization()
        guard allowsRuntimeMutation(generation: operationGeneration),
              let groupIndex = groups.firstIndex(where: { $0.id == originalGroup.id })
        else {
            failSelectionTransition()
            return false
        }

        var updatedGroup = groups[groupIndex]
        updatedGroup.members.removeAll(where: { $0.id == detachedMember.id })
        // Surviving members keep the stack's slot, even when the stack
        // dissolves: the last one stays visible where the stack was instead of
        // jumping back to its pre-stack frame. A torn-off member goes straight
        // to its drop location without first flashing at its old position.
        let membersToReveal = dropLocation == nil ? [detachedMember] : []
        var activatedNextMember: WindowTabGroupMember?
        var didRevealMembers = false

        do {
            if updatedGroup.selectedMemberID == detachedMember.id,
               let next = updatedGroup.members.first {
                updatedGroup.selectedMemberID = next.id
                let result = try await windowService.activateSelection(
                    next,
                    from: detachedMember,
                    in: updatedGroup
                )
                guard allowsRuntimeMutation(generation: operationGeneration) else {
                    throw CancellationError()
                }
                recordActivation(result)
                updatedGroup.placement = result.placement
                activatedNextMember = next
            }

            if !membersToReveal.isEmpty {
                let revealResult = await windowService.reveal(membersToReveal)
                guard allowsRuntimeMutation(generation: operationGeneration) else {
                    throw CancellationError()
                }
                guard revealResult.succeeded else {
                    throw WindowTabGroupWindowError.visibilityRejected
                }
                didRevealMembers = true
            }
            guard !Task.isCancelled else { throw CancellationError() }

            if let dropLocation {
                // Positioning is itself a visibility change; a failure restores
                // the complete original stack.
                didRevealMembers = true
                guard await windowService.positionDetached(
                    detachedMember,
                    near: dropLocation
                ) else { throw WindowTabGroupWindowError.geometryRejected }
                guard allowsRuntimeMutation(generation: operationGeneration) else {
                    throw CancellationError()
                }
            }
        } catch {
            if didRevealMembers, permitsDetachmentCancellationRollback {
                _ = await restoreOriginalGroupAfterFailedDetachment(originalGroup)
            } else if let activatedNextMember, permitsDetachmentCancellationRollback {
                _ = try? await windowService.activateSelection(
                    detachedMember,
                    from: activatedNextMember,
                    in: originalGroup
                )
            }
            failSelectionTransition()
            lastError = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
            return false
        }

        if updatedGroup.members.count < 2 {
            groups.remove(at: groupIndex)
        } else {
            groups[groupIndex] = updatedGroup
        }
        activeGroupID = nil
        presentation = nil
        persistGroups(refreshesAvailability: false)
        lastMessage = L10n.string("windows.tabGroups.detached", "Fenster aus der Gruppe gelöst.")
        finishSelectionTransition()
        return true
    }

    private func restoreOriginalGroupAfterFailedDetachment(
        _ originalGroup: WindowTabGroup
    ) async -> Bool {
        let service = windowService
        let rollback = Task { @MainActor in
            try? await service.synchronize(originalGroup)
        }
        guard let result = await rollback.value else { return false }
        recordActivation(result)
        return true
    }
}
