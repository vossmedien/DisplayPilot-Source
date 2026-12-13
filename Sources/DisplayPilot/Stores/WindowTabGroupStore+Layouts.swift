import CoreGraphics
import Foundation

extension WindowTabGroupStore: WindowTabGroupLayoutManaging {
    func captureGroupsForWindowLayout() -> [WindowTabGroup] {
        var captured = groups
        for index in captured.indices {
            guard let selected = captured[index].members.first(where: {
                $0.id == captured[index].selectedMemberID
            }) else { continue }
            if let placement = windowService.placement(for: selected) {
                captured[index].placement = placement
            }
        }
        return WindowManagementSettings(windowTabGroups: captured)
            .normalized()
            .windowTabGroups
    }

    func restoreGroupsFromWindowLayout(
        _ snapshotGroups: [WindowTabGroup],
        includesWindowTabGroups: Bool
    ) async -> WindowTabGroupLayoutRestoreResult {
        var result = WindowTabGroupLayoutRestoreResult(
            didApplySnapshot: includesWindowTabGroups
        )
        guard includesWindowTabGroups else { return result }
        guard allowsWindowLayoutGroupRestore else {
            return deniedWindowLayoutGroupRestore(snapshotGroups, result: result)
        }
        // A layout restore is authoritative. Let an already accepted tab
        // transition finish before replacing the group model so its delayed
        // completion cannot delete or overwrite the restored snapshot.
        _ = await awaitPendingSelectionResult()
        guard allowsWindowLayoutGroupRestore else {
            return deniedWindowLayoutGroupRestore(snapshotGroups, result: result)
        }
        await awaitPendingSynchronization()
        guard allowsWindowLayoutGroupRestore else {
            return deniedWindowLayoutGroupRestore(snapshotGroups, result: result)
        }
        let wasSwitching = isSwitching
        isSwitching = true
        defer {
            isSwitching = wasSwitching
            if !wasSwitching {
                refreshPresentation()
            }
        }
        let normalizedGroups = WindowManagementSettings(windowTabGroups: snapshotGroups)
            .normalized()
            .windowTabGroups
        let retainedMembers = normalizedGroups.flatMap(\.members)
        let removedMembers = groups.flatMap(\.members).filter { current in
            !retainedMembers.contains(where: { $0.matches(current) })
        }
        let revealResult = await windowService.reveal(removedMembers)
        guard allowsWindowLayoutGroupRestore else {
            return deniedWindowLayoutGroupRestore(snapshotGroups, result: result)
        }
        result.revealedWindows = revealResult.affectedMemberIDs.count
        result.unavailableWindows = revealResult.unavailableMemberIDs.count
        guard revealResult.succeeded else {
            result.failedGroups = max(1, normalizedGroups.count)
            lastError = WindowTabGroupWindowError.visibilityRejected.localizedDescription
            return result
        }

        groups = normalizedGroups
        // Commit the authoritative snapshot before the first suspension point.
        // Settings propagation may re-enter this MainActor while a foreign
        // window is being synchronized; without this write, a late settings
        // reload can replace the restored groups with the pre-restore value.
        persistGroups(refreshesAvailability: false)
        refreshAvailability()
        let groupIDs = groups.map(\.id)
        for groupID in groupIDs {
            guard allowsWindowLayoutGroupRestore else {
                return deniedWindowLayoutGroupRestore(snapshotGroups, result: result)
            }
            guard let index = groups.firstIndex(where: { $0.id == groupID }) else {
                result.missingGroups += 1
                continue
            }
            var group = groups[index]
            captureMissingDetachedPlacements(in: &group)
            groups[index] = group
            if !availableMemberIDs.contains(groups[index].selectedMemberID ?? ""),
               let fallback = groups[index].members.first(where: { availableMemberIDs.contains($0.id) }) {
                groups[index].selectedMemberID = fallback.id
            }
            guard groups[index].selectedMemberID != nil,
                  groups[index].members.contains(where: { availableMemberIDs.contains($0.id) })
            else {
                result.missingGroups += 1
                continue
            }
            do {
                let submittedGroup = groups[index]
                let transition = try await windowService.synchronize(submittedGroup)
                guard allowsWindowLayoutGroupRestore else {
                    return deniedWindowLayoutGroupRestore(snapshotGroups, result: result)
                }
                // `await` permits MainActor reentrancy. Resolve the stable ID
                // again instead of writing through the now-stale array index.
                guard let currentIndex = groups.firstIndex(where: { $0.id == groupID }) else {
                    result.missingGroups += 1
                    continue
                }
                guard groups[currentIndex] == submittedGroup else {
                    result.failedGroups += 1
                    continue
                }
                groups[currentIndex].placement = transition.placement
                result.restoredGroups += 1
                result.movedBetweenSpaces += transition.visibility.movedBetweenSpaces
                result.unresolvedSpaces += transition.visibility.unresolvedSpaces
                result.unavailableWindows += transition.visibility.unavailableMemberIDs.count
            } catch {
                result.failedGroups += 1
                lastError = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
            }
        }

        activeGroupID = nil
        presentation = nil
        pendingMember = nil
        persistGroups(refreshesAvailability: false)
        activeGroupID = frontmostRestoredGroupID()
        refreshPresentation()
        return result
    }

    private func deniedWindowLayoutGroupRestore(
        _ snapshotGroups: [WindowTabGroup],
        result: WindowTabGroupLayoutRestoreResult
    ) -> WindowTabGroupLayoutRestoreResult {
        windowService.cancelPendingAXTransactions()
        var denied = result
        denied.failedGroups = max(denied.failedGroups, snapshotGroups.count)
        lastError = L10n.string(
            "windows.layout.stacks.disabled",
            "Das Layout enthält Fensterstapel, aber die Funktion ist deaktiviert."
        )
        return denied
    }

    /// Chooses the restored stack whose selected surface is highest in the
    /// current WindowServer order. This makes layout restoration deterministic
    /// even when the settings window or an automation temporarily owns AX
    /// focus; relative panel ordering still keeps the strip behind unrelated
    /// applications.
    private func frontmostRestoredGroupID() -> String? {
        var groupIDBySelectedWindowID: [CGWindowID: String] = [:]
        for group in groups {
            guard let selected = group.members.first(where: {
                $0.id == group.selectedMemberID
            }), let windowID = windowService.resolve(selected)?.target.windowID
            else { continue }
            groupIDBySelectedWindowID[windowID] = group.id
        }
        guard !groupIDBySelectedWindowID.isEmpty,
              let rawWindows = CGWindowListCopyWindowInfo(
                  [.optionOnScreenOnly, .excludeDesktopElements],
                  kCGNullWindowID
              ) as? [[String: Any]]
        else { return nil }

        return rawWindows.lazy.compactMap { rawWindow -> String? in
            guard let windowID = (rawWindow[kCGWindowNumber as String] as? NSNumber)?
                .uint32Value
            else { return nil }
            return groupIDBySelectedWindowID[windowID]
        }.first
    }
}
