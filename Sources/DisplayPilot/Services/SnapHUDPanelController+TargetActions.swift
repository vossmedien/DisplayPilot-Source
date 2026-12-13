import Foundation

@MainActor
extension SnapHUDPanelController {
    func moveFocusedWindow(to item: WindowDisplayTransferItem) {
        windowLayoutStore.moveFocusedWindow(toDisplayID: item.displayKey)
        hide()
    }

    func snapWindow(
        _ target: WindowActionTarget,
        action: WindowSnapAction,
        using service: WindowRecoveryService,
        undoFrame: CGRect? = nil
    ) {
        performTargetActionAfterDismissal(target, using: service) { currentTarget in
            let result = try await service.snapWindow(currentTarget, action: action, undoFrame: undoFrame)
            guard result.didMove else { throw WindowRecoveryError.geometryNotApplied }
            return result.message
        }
    }

    func moveWindow(
        _ target: WindowActionTarget,
        to item: WindowDisplayTransferItem,
        using service: WindowRecoveryService
    ) {
        performTargetActionAfterDismissal(target, using: service) { currentTarget in
            let result = try await service.moveWindow(currentTarget, toDisplayID: item.displayKey)
            guard result.didMove else { throw WindowRecoveryError.geometryNotApplied }
            return result.message
        }
    }

    func moveWindow(
        _ target: WindowActionTarget,
        to item: WindowSpaceTransferItem,
        using service: WindowRecoveryService
    ) {
        performTargetActionAfterDismissal(target, using: service) { currentTarget in
            try service.moveWindow(currentTarget, toSpace: item.reference).message
        }
    }

    func undoWindow(
        _ target: WindowActionTarget,
        using service: WindowRecoveryService
    ) {
        performTargetActionAfterDismissal(target, using: service) { currentTarget in
            try await service.undoLastWindowChange(for: currentTarget).message
        }
    }

    func applyPreset(
        _ preset: WindowSnapPreset,
        to target: WindowActionTarget,
        using service: WindowRecoveryService
    ) {
        performTargetActionAfterDismissal(target, using: service) { currentTarget in
            let result = try await service.applySnapPreset(preset, to: currentTarget)
            guard result.didApply else { throw WindowRecoveryError.geometryNotApplied }
            return result.message
        }
    }

    func capturePreset(
        for target: WindowActionTarget,
        using service: WindowRecoveryService
    ) {
        performTargetAction {
            let name = L10n.format(
                "windows.customSnap.defaultName",
                "Position %d",
                self.windowLayoutStore.customSnapPresets.count + 1
            )
            guard let preset = try service.captureSnapPreset(for: target, named: name) else {
                return L10n.string(
                    "windows.target.preset.none",
                    "Die Fensterposition konnte nicht gespeichert werden."
                )
            }
            var settings = self.windowLayoutStore.settingsStore.settings.windowManagement
            settings.customSnapPresets.append(preset)
            self.windowLayoutStore.settingsStore.setWindowManagementSettings(settings)
            self.windowLayoutStore.reloadFromSettings()
            return L10n.format(
                "windows.customSnap.captured",
                "Fensterposition gespeichert: %@.",
                preset.displayName
            )
        }
    }

    func applyTargetState(
        _ action: WindowTargetStateAction,
        to target: WindowActionTarget,
        using service: WindowRecoveryService
    ) {
        performTargetActionAfterDismissal(target, using: service) { currentTarget in
            let didApply: Bool
            if let minimized = action.desiredMinimizedState {
                didApply = try service.setWindow(currentTarget, minimized: minimized)
            } else if let fullscreen = action.desiredFullscreenState {
                didApply = try service.setWindow(currentTarget, fullscreen: fullscreen)
            } else {
                didApply = false
            }

            guard didApply else {
                throw WindowTargetStateActionError(
                    action: action,
                    targetTitle: currentTarget.displayTitle
                )
            }
            return action.successMessage(targetTitle: currentTarget.displayTitle)
        }
    }

    func performTargetActionAfterDismissal(
        _ target: WindowActionTarget,
        using service: WindowRecoveryService,
        action: @escaping (WindowActionTarget) async throws -> String
    ) {
        hide()
        let targetFingerprint = PrivacyRedactor.redactedStableIdentifier(String(target.windowID))
        DisplayPilotLog.windows.debug(
            "Deferred HUD action for window \(targetFingerprint, privacy: .public) after panel dismissal"
        )
        targetActionTask = Task { @MainActor [weak self] in
            // Leave the initiating SwiftUI/AppKit action before mutating another
            // application's native window. This also lets the nonactivating panel
            // finish ordering out before target revalidation and AX writes begin.
            await Task.yield()
            guard let self, !Task.isCancelled else { return }
            defer { targetActionTask = nil }

            guard let currentTarget = service.revalidatedStableTarget(target) else {
                DisplayPilotLog.windows.error(
                    "Deferred HUD target revalidation failed for window \(targetFingerprint, privacy: .public)"
                )
                presentSettledTargetFailure()
                return
            }
            let currentTargetFingerprint = PrivacyRedactor.redactedStableIdentifier(
                String(currentTarget.windowID)
            )
            DisplayPilotLog.windows.debug(
                "Executing deferred HUD action for window \(currentTargetFingerprint, privacy: .public)"
            )
            _ = await performDeferredTargetAction {
                try await action(currentTarget)
            }
        }
    }

    private func performDeferredTargetAction(
        _ action: () async throws -> String
    ) async -> Bool {
        windowLayoutStore.beginWork()
        defer {
            windowLayoutStore.isWorking = false
            windowLayoutStore.refreshUndoState()
        }
        do {
            windowLayoutStore.lastMessage = try await action()
            DisplayPilotLog.windows.debug("Window target action completed")
            return true
        } catch {
            windowLayoutStore.lastError = error.localizedDescription
            DisplayPilotLog.windows.error("Window target action failed")
            return false
        }
    }

    func performTargetAction(_ action: () throws -> String) {
        windowLayoutStore.beginWork()
        do {
            windowLayoutStore.lastMessage = try action()
            DisplayPilotLog.windows.debug("Window target action completed")
        } catch {
            windowLayoutStore.lastError = error.localizedDescription
            DisplayPilotLog.windows.error("Window target action failed")
        }
        windowLayoutStore.isWorking = false
        windowLayoutStore.refreshUndoState()
    }

    func openSettings() {
        hide()
        onOpenSettings()
    }
}

private struct WindowTargetStateActionError: LocalizedError {
    let action: WindowTargetStateAction
    let targetTitle: String

    var errorDescription: String? {
        L10n.format(
            "windows.target.state.failed",
            "%@ konnte für %@ nicht ausgeführt werden.",
            action.title,
            targetTitle
        )
    }
}
