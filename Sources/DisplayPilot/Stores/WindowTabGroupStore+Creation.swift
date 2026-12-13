import Foundation

extension WindowTabGroupStore {
    @discardableResult
    func beginGroup(with target: WindowActionTarget) -> Bool {
        clearStatus()
        guard allowsRuntimeMutation else { return failDisabled() }
        guard let member = resolvedMember(for: target), group(containing: member) == nil else {
            lastError = L10n.string(
                "windows.tabGroups.error.alreadyGrouped",
                "Dieses Fenster gehört bereits zu einer Fenstergruppe."
            )
            return false
        }
        pendingMember = member
        lastMessage = L10n.format(
            "windows.tabGroups.pending",
            "%@ vorgemerkt. Öffne das Fenster-HUD eines zweiten Fensters.",
            member.displayName
        )
        return true
    }

    @discardableResult
    func completePendingGroup(with target: WindowActionTarget) -> Bool {
        clearStatus()
        guard allowsRuntimeMutation else { return failDisabled() }
        guard let first = pendingMember,
              let second = resolvedMember(for: target),
              !isSameWindow(first, second),
              group(containing: first) == nil,
              group(containing: second) == nil,
              groups.count < WindowManagementSettings.maximumWindowTabGroupCount
        else {
            lastError = L10n.string(
                "windows.tabGroups.error.create",
                "Die Fenstergruppe konnte mit diesen beiden Fenstern nicht erstellt werden."
            )
            return false
        }
        let name = L10n.format(
            "windows.tabGroups.defaultName",
            "%@ + %@",
            first.displayName,
            second.displayName
        )
        let placement = windowService.placement(for: second)
        let group = WindowTabGroup(
            name: name,
            members: [first, second],
            selectedMemberID: second.id,
            placement: placement
        )
        beginSelectionTransition()
        lastMessage = L10n.string(
            "windows.tabGroups.creating",
            "Fensterstapel wird erstellt …"
        )
        let operationGeneration = runtimeGeneration
        selectionTask = Task { @MainActor [weak self] in
            guard let self else { return false }
            return await performGroupCreation(
                group: group,
                selected: second,
                runtimeGeneration: operationGeneration
            )
        }
        return true
    }

    func performGroupCreation(
        group originalGroup: WindowTabGroup,
        selected: WindowTabGroupMember,
        runtimeGeneration operationGeneration: UInt64
    ) async -> Bool {
        var group = originalGroup
        var activatedTarget: WindowActionTarget?
        var activatedFrame: CGRect?
        do {
            await awaitPendingSynchronization()
            guard allowsRuntimeMutation(generation: operationGeneration) else {
                failSelectionTransition()
                return false
            }
            let result = try await windowService.activate(
                selected,
                in: group,
                placement: group.placement
            )
            guard allowsRuntimeMutation(generation: operationGeneration) else {
                failSelectionTransition()
                return false
            }
            recordActivation(result)
            group.placement = result.placement
            activatedTarget = result.target
            activatedFrame = result.appliedFrame
        } catch {
            failSelectionTransition()
            lastError = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
            return false
        }
        groups.append(group)
        pendingMember = nil
        activeGroupID = group.id
        if let activatedTarget {
            trackSelectionFocus(
                groupID: group.id,
                memberID: selected.id,
                target: activatedTarget
            )
        }
        markAvailable(group.members)
        persistGroups(refreshesAvailability: false)
        lastMessage = L10n.string("windows.tabGroups.created", "Fenstergruppe erstellt.")
        finishSelectionTransition(frameOverride: activatedFrame)
        return true
    }

    func cancelPendingGroup() {
        pendingMember = nil
        clearStatus()
    }
}
