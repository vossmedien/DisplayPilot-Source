import Foundation
import SwiftUI

extension DisplayPopoverView {
    var hasInactiveExternalDisplays: Bool {
        if !store.snapshot.displays.isEmpty {
            return store.snapshot.displays.contains { !$0.isBuiltIn && !$0.isWorkspaceActive }
        }

        guard let activeExternalDisplays = store.snapshot.state.activeExternalDisplays else {
            return false
        }

        return activeExternalDisplays != Set(ManagedExternalDisplay.allCases)
    }

    func refreshAfterScaling() {
        store.refresh()
        dimmingStore.refreshDisplays()
        scalingStore.refresh(displays: dimmingStore.displays)
    }

    func recoverWindowsOrRequestPermission() {
        if windowRecoveryStore.hasAccessibilityPermission {
            if windowRecoveryStore.restorableWindowCount > 0 {
                windowRecoveryStore.restoreWindows()
            } else {
                windowRecoveryStore.recoverWindows(targetDisplayID: targetDisplayID())
            }
        } else {
            windowRecoveryStore.requestAccessibilityPermission()
        }
    }

    func applyBuiltInDisplayOnly() {
        let initialBuiltInDisplayID = builtInDisplayID()
        DisplayPopoverActionSequencer.perform(dismiss: onDismiss) {
            store.applyBuiltInDisplayOnly()
        }
        recoverWindowsOnBuiltInDisplayAfterDisplayApply(initialBuiltInDisplayID: initialBuiltInDisplayID)
    }

    func applyDisplayPreset(_ preset: DisplayPreset) {
        DisplayPopoverActionSequencer.perform(dismiss: onDismiss) {
            store.apply(preset)
        }
    }

    func recoverWindowsOnBuiltInDisplayAfterDisplayApply(initialBuiltInDisplayID: UInt32?) {
        Task { @MainActor in
            for _ in 0..<Self.displayApplyWindowRecoveryPollLimit where store.isWorking {
                try? await Task.sleep(nanoseconds: Self.displayApplyWindowRecoveryPollDelayNanoseconds)
            }

            try? await Task.sleep(nanoseconds: Self.displayApplyWindowRecoverySettleDelayNanoseconds)
            let targetID = builtInDisplayID() ?? initialBuiltInDisplayID
            guard targetID != nil else {
                return
            }

            guard windowRecoveryStore.refreshAccessibilityPermission(prompt: false) else {
                windowRecoveryStore.requestAccessibilityPermission()
                return
            }

            windowRecoveryStore.recoverWindows(targetDisplayID: targetID)
        }
    }

    func builtInDisplayID() -> UInt32? {
        store.snapshot.displays.first(where: \.isBuiltIn)?.displayID
    }

    func preparePopoverState() {
        windowRecoveryStore.refreshAccessibilityPermission()
        windowLayoutStore.refreshUndoState()

        guard dimmingStore.displays.isEmpty else {
            return
        }

        Task { @MainActor in
            try? await Task.sleep(nanoseconds: Self.popoverInitialDisplayFallbackDelayNanoseconds)
            guard dimmingStore.displays.isEmpty else {
                return
            }

            dimmingStore.refreshDisplays()
        }
    }

    static let popoverInitialDisplayFallbackDelayNanoseconds: UInt64 = 120_000_000
    static let displayApplyWindowRecoveryPollLimit = 40
    static let displayApplyWindowRecoveryPollDelayNanoseconds: UInt64 = 100_000_000
    static let displayApplyWindowRecoverySettleDelayNanoseconds: UInt64 = 250_000_000
}
