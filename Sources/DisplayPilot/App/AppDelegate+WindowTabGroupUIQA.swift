import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

extension AppDelegate {
    func performWindowTabSeedForUIQA(
        bundleIdentifier: String,
        mode: DisplayPilotUIQAMode
    ) async {
        for _ in 0..<100 where !allowsSessionSensitiveActions {
            try? await Task.sleep(for: .milliseconds(20))
        }
        configureWindowTabGroups()
        let targets = windowTabSeedTargets(bundleIdentifier: bundleIdentifier)
        let accepted = targets.count >= 2 && container.windowTabGroupStore.merge(
            dragged: targets[0],
            onto: targets[1]
        )
        let mergeCompleted: Bool
        if accepted {
            mergeCompleted = await container.windowTabGroupStore.awaitPendingSelectionResult() ?? false
        } else {
            mergeCompleted = false
        }
        let succeeded = accepted && mergeCompleted
        try? await Task.sleep(for: .milliseconds(500))
        container.settingsStore.setPersistentChangesAllowed(true)
        container.settingsStore.flushPendingPersistence()
        _ = container.settingsStore.defaults.synchronize()

        let normalizedBundleIdentifier = bundleIdentifier.lowercased()
        let group = container.windowTabGroupStore.groups.first {
            Set($0.members.map { $0.bundleIdentifier.lowercased() }) ==
                Set([normalizedBundleIdentifier])
        }
        let receipt = WindowTabGroupUIQASeedReceipt(
            schemaVersion: 1,
            bundleIdentifier: bundleIdentifier,
            succeeded: succeeded,
            message: PrivacyRedactor.redactSensitiveText(
                container.windowTabGroupStore.lastError
                    ?? container.windowTabGroupStore.lastMessage
                    ?? ""
            ),
            groupID: group?.id,
            memberIDs: group?.members.map(\.id) ?? [],
            targetWindowIDs: targets.prefix(2).map(\.windowID)
        )
        writeWindowTabUIQAReceipt(
            receipt,
            named: "window-tab-seed-v1.json",
            mode: mode
        )
    }
}
