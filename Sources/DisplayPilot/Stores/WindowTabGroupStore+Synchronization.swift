import Combine
import CoreGraphics
import Foundation

@MainActor
extension WindowTabGroupStore {
    func persistGroups(refreshesAvailability: Bool = true) {
        var settings = settingsStore.settings.windowManagement
        settings.windowTabGroups = groups
        settingsStore.setWindowManagementSettings(settings)
        groups = settingsStore.settings.windowManagement.windowTabGroups
        refreshObservedBundleIdentifiers()
        pruneContainerFrames()
        if refreshesAvailability {
            refreshAvailability()
        }
        refreshPassivePresentations()
    }

    func scheduleSynchronization() {
        synchronizationTask?.cancel()
        guard allowsRuntimeMutation else {
            synchronizationTask = nil
            return
        }
        let operationGeneration = runtimeGeneration
        synchronizationTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await synchronizeGroups(runtimeGeneration: operationGeneration)
            guard allowsRuntimeMutation(generation: operationGeneration) else { return }
            if !isSwitching { refreshActiveWindow() }
            synchronizationTask = nil
        }
    }

    func awaitPendingSynchronization() async {
        await synchronizationTask?.value
    }

    func synchronizeGroups(runtimeGeneration operationGeneration: UInt64? = nil) async {
        let operationGeneration = operationGeneration ?? runtimeGeneration
        guard allowsRuntimeMutation(generation: operationGeneration) else { return }
        refreshAvailability()
        var didChange = false
        let groupIDs = groups.map(\.id)
        for groupID in groupIDs {
            guard allowsRuntimeMutation(generation: operationGeneration) else { return }
            guard let index = groups.firstIndex(where: { $0.id == groupID }) else { continue }
            let originalGroup = groups[index]
            var group = groups[index]
            captureMissingDetachedPlacements(in: &group)
            if !availableMemberIDs.contains(group.selectedMemberID ?? ""),
               let fallback = group.members.first(where: { availableMemberIDs.contains($0.id) }) {
                group.selectedMemberID = fallback.id
            }
            guard group.selectedMemberID != nil else { continue }
            do {
                let result = try await windowService.synchronize(group)
                guard allowsRuntimeMutation(generation: operationGeneration) else { return }
                group.placement = result.placement
                // Foreign-window synchronization suspends this MainActor.
                // A tab switch, detach, delete, or settings reload may mutate
                // the array in the meantime, so never reuse the old index and
                // never overwrite a newer group state with this stale result.
                guard let currentIndex = groups.firstIndex(where: { $0.id == groupID }),
                      groups[currentIndex] == originalGroup
                else { continue }
                recordContainerFrame(result.appliedFrame, for: group.id)
                if groups[currentIndex] != group {
                    groups[currentIndex] = group
                    didChange = true
                }
            } catch {
                lastError = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
            }
        }
        if didChange { persistGroups(refreshesAvailability: false) }
        refreshPresentation()
    }

    func applyGeometryUpdate(
        selected: WindowTabGroupMember,
        groupIndex: Int,
        mode: WindowTabGroupGeometryUpdateMode,
        persists: Bool
    ) {
        guard allowsRuntimeMutation else { return }
        isSynchronizingGeometry = true
        defer { isSynchronizingGeometry = false }
        guard let result = windowService.updateGeometry(
            of: selected,
            in: groups[groupIndex],
            mode: mode
        ) else { return }

        if persists {
            groups[groupIndex].placement = result.placement
            if !result.succeeded {
                lastError = WindowTabGroupWindowError.geometryRejected.localizedDescription
            }
            persistGroups(refreshesAvailability: false)
        }
        refreshPresentation(frameOverride: result.frame)
    }

    func recordContainerFrame(_ frame: CGRect, for groupID: String) {
        guard frame.origin.x.isFinite,
              frame.origin.y.isFinite,
              frame.width.isFinite,
              frame.height.isFinite,
              frame.width > 0,
              frame.height > 0
        else { return }
        containerFrameByGroupID[groupID] = frame
    }

    func pruneContainerFrames() {
        let validGroupIDs = Set(groups.map(\.id))
        containerFrameByGroupID = containerFrameByGroupID.filter {
            validGroupIDs.contains($0.key)
        }
    }

    func handleFocusOutcome(_ outcome: WindowTabGroupFocusOutcome) {
        guard let intent = selectionIntent,
              intent.identity == outcome.identity,
              group(withID: intent.groupID)?.selectedMemberID == intent.memberID
        else { return }
        selectionIntent = nil
        activeGroupID = intent.groupID
        if !outcome.succeeded {
            lastError = WindowTabGroupWindowError.activationFailed.localizedDescription
        }
        // Visibility and geometry have already committed. A late focus
        // readback must never switch back to the outgoing member.
        refreshPresentation()
    }

    func captureMissingDetachedPlacements(in group: inout WindowTabGroup) {
        for index in group.members.indices where group.members[index].detachedPlacement == nil {
            group.members[index].detachedPlacement = windowService.placement(
                for: group.members[index]
            )
        }
    }
}
