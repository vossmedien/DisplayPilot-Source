import AppKit
import Foundation

extension WindowLayoutStore {
    /// Restores a layout for the automatic topology pass: no status errors for
    /// expected conditions and an honest result for the feedback message.
    func restoreLayoutForAutoRestore(
        snapshot: WindowLayoutSnapshot,
        onlyItemIDs: Set<String>?,
        isAutoRestore: Bool
    ) async -> WindowLayoutRestoreResult? {
        guard canPerformWindowLayoutActions else { return nil }
        layoutRestoreTask?.cancel()
        layoutRestoreTask = nil
        layoutRestoreGeneration &+= 1
        let generation = layoutRestoreGeneration
        beginWork()
        let startedAt = DisplayPerformanceTimer.now()

        do {
            let result = try service.restoreLayout(
                snapshotMappedToCurrentDisplays(snapshot),
                onlyItemIDs: onlyItemIDs
            )
            if snapshot.includesWindowTabGroups,
               let windowTabGroupLayoutManager,
               onlyItemIDs == nil {
                _ = await windowTabGroupLayoutManager.restoreGroupsFromWindowLayout(
                    snapshot.windowTabGroups,
                    includesWindowTabGroups: true
                )
                guard !Task.isCancelled,
                      layoutRestoreGeneration == generation,
                      canPerformWindowLayoutActions
                else {
                    isWorking = false
                    return result
                }
            }
            finishRestore(
                result: result,
                stackResult: nil,
                startedAt: startedAt
            )
            return result
        } catch {
            if isAutoRestore {
                lastError = nil
                isWorking = false
                DisplayPilotLog.windows.error(
                    "Auto-restore failed at the window service boundary"
                )
            } else {
                failRestore(error)
            }
            return nil
        }
    }
}
