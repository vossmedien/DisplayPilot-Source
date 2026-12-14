import AppKit
import Foundation

extension WindowLayoutStore {
    func restore(snapshot: WindowLayoutSnapshot) -> Bool {
        guard requireWindowLayoutActionAccess() else {
            return false
        }
        do {
            let operation = try beginRestore(snapshot: snapshot)
            if snapshot.includesWindowTabGroups,
               let windowTabGroupLayoutManager {
                lastMessage = [
                    operation.result.message,
                    L10n.string(
                        "windows.layout.stacks.restoring",
                        "Fensterstapel werden wiederhergestellt …"
                    )
                ].joined(separator: " ")
                layoutRestoreTask = Task { @MainActor [weak self] in
                    guard let self else { return }
                    let stackResult = await windowTabGroupLayoutManager
                        .restoreGroupsFromWindowLayout(
                            snapshot.windowTabGroups,
                            includesWindowTabGroups: true
                        )
                    guard !Task.isCancelled,
                          layoutRestoreGeneration == operation.generation,
                          canPerformWindowLayoutActions
                    else {
                        if layoutRestoreGeneration == operation.generation {
                            rejectUnavailableFeatureAction()
                            isWorking = false
                            layoutRestoreTask = nil
                        }
                        return
                    }
                    finishRestore(
                        result: operation.result,
                        stackResult: stackResult,
                        startedAt: operation.startedAt
                    )
                    layoutRestoreTask = nil
                }
            } else {
                finishRestore(
                    result: operation.result,
                    stackResult: nil,
                    startedAt: operation.startedAt
                )
            }
            return true
        } catch {
            failRestore(error)
            return false
        }
    }

    func restoreAwaitingCompletion(snapshot: WindowLayoutSnapshot) async -> Bool {
        guard requireWindowLayoutActionAccess() else { return false }
        do {
            let operation = try beginRestore(snapshot: snapshot)
            var stackResult: WindowTabGroupLayoutRestoreResult?
            if snapshot.includesWindowTabGroups,
               let windowTabGroupLayoutManager {
                stackResult = await windowTabGroupLayoutManager.restoreGroupsFromWindowLayout(
                    snapshot.windowTabGroups,
                    includesWindowTabGroups: true
                )
                guard !Task.isCancelled,
                      layoutRestoreGeneration == operation.generation,
                      canPerformWindowLayoutActions
                else {
                    if layoutRestoreGeneration == operation.generation {
                        rejectUnavailableFeatureAction()
                        isWorking = false
                    }
                    return false
                }
            }
            finishRestore(
                result: operation.result,
                stackResult: stackResult,
                startedAt: operation.startedAt
            )
            return stackResult?.succeeded != false
        } catch {
            failRestore(error)
            return false
        }
    }

    private func beginRestore(
        snapshot: WindowLayoutSnapshot
    ) throws -> (
        result: WindowLayoutRestoreResult,
        startedAt: UInt64,
        generation: UInt64
    ) {
        layoutRestoreTask?.cancel()
        layoutRestoreTask = nil
        layoutRestoreGeneration &+= 1
        let generation = layoutRestoreGeneration
        let restoreInterval = DisplayPilotPerformanceTracer.begin(
            "Window-Restore",
            budgetMilliseconds: 100
        )
        defer { DisplayPilotPerformanceTracer.end(restoreInterval) }
        let startedAt = DisplayPerformanceTimer.now()
        DisplayPilotLog.performance.info(
            "Window-Restore start windows: \(snapshot.windows.count, privacy: .public)"
        )
        beginWork()
        return (try service.restoreLayout(snapshotMappedToCurrentDisplays(snapshot)), startedAt, generation)
    }

    /// Saved display UUIDs that macOS has since replaced are resolved to the
    /// same monitor; the stored layout itself stays unchanged.
    func snapshotMappedToCurrentDisplays(_ snapshot: WindowLayoutSnapshot) -> WindowLayoutSnapshot {
        let current = NSScreen.screens.compactMap { screen -> WindowLayoutDisplayRemapper.CurrentDisplay? in
            guard let persistentID = screen.displayPersistentID, let displayID = screen.displayDirectID else {
                return nil
            }
            return WindowLayoutDisplayRemapper.CurrentDisplay(
                persistentID: persistentID,
                hardwareIdentity: DisplayHardwareIdentity(
                    vendorID: CGDisplayVendorNumber(displayID),
                    productID: CGDisplayModelNumber(displayID),
                    serialNumber: CGDisplaySerialNumber(displayID) == 0 ? nil : CGDisplaySerialNumber(displayID),
                    isBuiltIn: CGDisplayIsBuiltin(displayID) != 0
                ),
                width: screen.frame.width,
                height: screen.frame.height
            )
        }
        let mapping = WindowLayoutDisplayRemapper.mapping(
            savedDisplayIDs: Set(snapshot.windows.compactMap(\.displayID)),
            current: current,
            remembered: Array(settingsStore.settings.displayLayoutsByTopology.values)
        )
        var mapped = snapshot
        for index in mapped.windows.indices {
            guard let savedID = mapped.windows[index].displayID, let currentID = mapping[savedID],
                  currentID != savedID else { continue }
            mapped.windows[index].displayID = currentID
        }
        let remappedCount = mapping.filter { $0.key != $0.value }.count
        if remappedCount > 0 {
            DisplayPilotLog.performance.info("Window-Restore mapped \(remappedCount, privacy: .public) replaced display IDs")
        }
        return mapped
    }

    func failRestore(_ error: Error) {
        lastError = error.localizedDescription
        DiagnosticsEventStore.shared.recordError(source: "WindowLayout", message: lastError)
        let redactedError = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
        DisplayPilotLog.performance.error(
            "Window-Restore failed: \(redactedError, privacy: .public)"
        )
        isWorking = false
    }

    func finishRestore(
        result: WindowLayoutRestoreResult,
        stackResult: WindowTabGroupLayoutRestoreResult?,
        startedAt: UInt64
    ) {
        lastMessage = [
            result.message,
            stackResult?.message
        ].compactMap { $0 }.joined(separator: " ")
        DiagnosticsEventStore.shared.recordInfo(
            source: "WindowLayout",
            message: lastMessage
        )
        DisplayPilotLog.windows.info(
            "Restored window layout with \(result.restoredWindows, privacy: .public) restored, \(result.movedBetweenSpaces, privacy: .public) moved between Spaces, \(result.missingWindows, privacy: .public) missing, \(result.skippedWindows, privacy: .public) skipped, \(result.unresolvedSpaces, privacy: .public) unresolved Spaces"
        )
        let elapsed = DisplayPerformanceTimer.formattedElapsedMilliseconds(
            since: startedAt
        )
        DisplayPilotLog.performance.info(
            "Window-Restore completed restored: \(result.restoredWindows, privacy: .public), Spaces moved: \(result.movedBetweenSpaces, privacy: .public), missing: \(result.missingWindows, privacy: .public), skipped: \(result.skippedWindows, privacy: .public), Spaces unresolved: \(result.unresolvedSpaces, privacy: .public), elapsed: \(elapsed, privacy: .public) ms"
        )
        if let stackResult, !stackResult.succeeded {
            lastError = L10n.string(
                "windows.layout.stacks.restoreFailed",
                "Das Fensterlayout wurde angewendet, aber mindestens ein Fensterstapel konnte nicht vollständig wiederhergestellt werden."
            )
            DiagnosticsEventStore.shared.recordError(
                source: "WindowLayout",
                message: lastError
            )
        }
        isWorking = false
    }

    func restoreSnapshotAwaitingCompletion(
        withID id: String,
        displaySnapshot: DisplaySnapshot? = nil
    ) async -> Bool {
        guard requireWindowLayoutActionAccess() else {
            return false
        }
        guard let snapshot = snapshot(withID: id) else {
            lastError = L10n.string("windows.layout.notFound", "Fensterlayout nicht gefunden.")
            return false
        }

        selectedSnapshotID = snapshot.id
        persist()
        if let displaySnapshot {
            bindSnapshot(snapshot.id, to: displaySnapshot)
        }
        return await restoreAwaitingCompletion(snapshot: snapshot)
    }
}
