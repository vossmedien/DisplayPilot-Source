import AppKit
import ApplicationServices
import Foundation

/// Lab journey for the automatic, topology-bound window restore.
///
/// It uses only invented test documents in TextEdit, never reads titles or
/// window contents of the real user environment, and never changes the display
/// arrangement. The topology itself is the real one; the trigger is a synthetic
/// wake event so the same production path (settle, restore, feedback) runs.
@MainActor
extension AppDelegate {
    func performWindowLayoutRestoreForUIQA(mode: DisplayPilotUIQAMode) async {
        for _ in 0..<150 where !allowsSessionSensitiveActions {
            try? await Task.sleep(for: .milliseconds(20))
        }

        var receipt = WindowLayoutAutoRestoreUIQAReceipt()
        receipt.permissionAvailable = windowLayoutStore.hasAccessibilityPermission
        guard receipt.permissionAvailable else {
            receipt.message = "Accessibility permission missing"
            finishWindowLayoutRestoreUIQA(receipt, mode: mode, exitCode: 2)
            return
        }
        guard let screen = builtInScreen(),
              let displayID = screen.displayPersistentID
        else {
            receipt.message = "No built-in display available"
            finishWindowLayoutRestoreUIQA(receipt, mode: mode, exitCode: 2)
            return
        }
        let visibleFrame = screen.visibleFrame

        let textEditWasRunning = !NSRunningApplication
            .runningApplications(withBundleIdentifier: Self.windowLayoutUIQATextEditBundleID)
            .isEmpty
        guard let urls = writeWindowLayoutUIQATestDocuments(in: mode.rootDirectory),
              openWindowLayoutUIQATestDocuments(urls)
        else {
            receipt.message = "Test documents could not be opened"
            finishWindowLayoutRestoreUIQA(receipt, mode: mode, exitCode: 1)
            return
        }

        let titleHashes = urls.map { WindowRecoveryService.stableTitleHash($0.lastPathComponent) }
        let targetFrames = layoutUIQATargetFrames(in: visibleFrame)
        guard let windows = await awaitWindowLayoutUIQATestWindows(
            titleHashes: titleHashes,
            expectedCount: 2
        ) else {
            receipt.message = "Test windows did not appear"
            cleanupWindowLayoutUIQA(textEditWasRunning: textEditWasRunning)
            finishWindowLayoutRestoreUIQA(receipt, mode: mode, exitCode: 1)
            return
        }

        let snapshot: WindowLayoutSnapshot
        if let persisted = windowLayoutStore.snapshots.first(where: {
            $0.name == "QA Layout" && $0.windows.count == windows.count
        }) {
            // A second launch proves the binding survived the process restart.
            snapshot = persisted
            receipt.reusedPersistedLayout = true
        } else {
            snapshot = WindowLayoutSnapshot(
                name: "QA Layout",
                windows: windows.enumerated().map { index, window in
                    WindowLayoutItem(
                        appBundleIdentifier: Self.windowLayoutUIQATextEditBundleID,
                        appName: "TextEdit",
                        titleHash: window.titleHash,
                        appWindowSlotIndex: index,
                        normalizedFrame: WindowRecoveryService.normalizedFrame(
                            targetFrames[index],
                            in: visibleFrame
                        ),
                        displayID: displayID,
                        restorationPolicy: .restoreClosestDisplay
                    )
                }
            )
            windowLayoutStore.snapshots.append(snapshot)
        }
        receipt.targetWindowCount = snapshot.windows.count
        windowLayoutStore.bindSnapshot(snapshot.id, to: currentDisplaySnapshot())
        receipt.topologyBound = windowLayoutStore.boundSnapshotID(for: currentDisplaySnapshot())
            == snapshot.id
        // The binding must survive a relaunch; flush it before the journey ends.
        container.settingsStore.setPersistentChangesAllowed(true)
        container.settingsStore.flushPendingPersistence()

        // Move the test windows away so the restore has a visible effect.
        for window in windows {
            moveWindowLayoutUIQATestWindow(
                window,
                to: layoutUIQAOffsetFrame(targetFrames[0], offset: 40)
            )
        }
        try? await Task.sleep(for: .milliseconds(200))

        windowLayoutStore.beginAutoRestore(
            trigger: .wake,
            configurationSignature: Self.currentScreenConfigurationSignature(),
            displaySnapshot: { [weak self] in self?.store?.snapshot }
        )

        for _ in 0..<400 where windowLayoutStore.lastAutoRestoreOutcome == nil {
            try? await Task.sleep(for: .milliseconds(25))
        }
        guard let outcome = windowLayoutStore.lastAutoRestoreOutcome else {
            receipt.message = "No auto-restore outcome"
            cleanupWindowLayoutUIQA(textEditWasRunning: textEditWasRunning)
            finishWindowLayoutRestoreUIQA(receipt, mode: mode, exitCode: 1)
            return
        }

        let observedFrames = windows.compactMap { windowFrame($0.element) }
        let framesMatched = framesMatch(observedFrames, targetFrames)

        receipt.restoredWindows = outcome.restoredWindows
        receipt.missingWindows = outcome.missingWindows
        receipt.minimizedWindows = outcome.minimizedWindows
        receipt.outcomeStatus = String(describing: outcome.status)
        receipt.matchedWindowCount = observedFrames.count
        receipt.framesMatched = framesMatched
        receipt.observedFrames = observedFrames.map(CodableRect.init)
        receipt.targetFrames = targetFrames.map(CodableRect.init)
        receipt.succeeded = outcome.status == .restored
            && outcome.restoredWindows == windows.count
            && framesMatched
        receipt.message = outcome.diagnosticsSummary

        cleanupWindowLayoutUIQA(textEditWasRunning: textEditWasRunning)
        finishWindowLayoutRestoreUIQA(
            receipt,
            mode: mode,
            exitCode: receipt.succeeded ? 0 : 1
        )
    }
}
