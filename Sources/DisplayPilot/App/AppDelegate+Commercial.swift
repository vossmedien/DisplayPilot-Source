import Combine
import Foundation
import LicenseCore

extension AppDelegate {
    var commercialProductActionsAllowed: Bool {
        !container.commercialStateStore.configuration.enforcesCommerce
            || container.commercialStateStore.allowsProductActions
    }

    @discardableResult
    func requireCommercialProductAccess(
        _ capability: ProductCapability = .createRecording,
        presentLicense: Bool = true
    ) -> Bool {
        guard container.commercialStateStore.allows(capability) else {
            if presentLicense {
                container.settingsWindowController.show(section: .license)
            }
            return false
        }
        return true
    }

    func commercialCapability(for request: DisplayPilotActionRequest) -> ProductCapability {
        if case .runExtension(let extensionID, let commandID) = request {
            return ExtensionProductAccessPolicy.capability(
                extensionID: extensionID,
                commandID: commandID
            )
        }
        return .createRecording
    }

    var commercialAccessFailure: DisplayPilotActionResult {
        .failure(L10n.string(
            "commercial.error.accessRequired",
            "Für diese Aktion ist ein aktiver Trial oder eine Lizenz erforderlich."
        ))
    }

    func observeCommercialAccessChanges() {
        Publishers.CombineLatest(
            container.commercialStateStore.$snapshot,
            container.commercialStateStore.$isCommercialAccessRevalidationQuarantined
        )
            .sink { [weak self] _ in
                DispatchQueue.main.async { [weak self] in
                    self?.applyCommercialRuntimeState()
                }
            }
            .store(in: &cancellables)
    }

    func applyCommercialRuntimeState() {
        container.clipboardLibraryStore.featureAvailabilityDidChange()
        container.clipboardShelfStore.featureAvailabilityDidChange()
        AppVolumeStore.shared?.featureAvailabilityDidChange()
        if container.commercialStateStore.allowsApplicationRuntime {
            guard sessionSecurityCoordinator?.requireSensitiveAction() == true else {
                shouldApplyCommercialRuntimeAfterSessionResume = true
                return
            }
            shouldApplyCommercialRuntimeAfterSessionResume = false
            configureHotKeys()
            configureAutomationHotKeys()
            configureFocusedMediaKeys()
            configureWindowDragSnap()
            configureWindowTabGroups()
            if container.commercialStateStore.allowsProductActions {
                reconcileFeatureRuntime()
            } else {
                suspendProductActionRuntime()
            }
            Task { [weak self] in
                guard let self else { return }
                await container.extensionPlatformStore.start(reservedShortcuts: extensionReservedShortcuts())
            }
            return
        }

        shouldApplyCommercialRuntimeAfterSessionResume = false
        suspendProductActionRuntime()
        displayToggleHotKeyService?.unregister()
        brightnessResetHotKeyService?.unregister()
        displayArrangementHotKeyService?.unregister()
        snapHUDHotKeyService?.unregister()
        presentationModeHotKeyService?.unregister()
        commandPaletteHotKeyService?.unregister()
        quickPanelHotKeyService?.unregister()
        stopScreenshotShortcutOverride()
        automationHotKeyServices.forEach { $0.unregister() }
        automationHotKeyServices.removeAll()
        Task { await container.extensionPlatformStore.stop() }
    }

    private func suspendProductActionRuntime() {
        alwaysAwakeStore.suspendForTermination()
        container.workspaceAutopilotStore.cancel()
        container.windowLayoutStore.suspendForFeatureAccess()
        focusedMediaKeyService?.stop()
        windowDragSnapService?.stop()
        windowTabGroupCoordinator?.stop(revealsWindows: true)
        windowSwitcherCoordinator?.stop()
        container.windowSwitcherStore.cancel()
        menuBarControlCoordinator?.stop()
        container.clipboardCaptureStore.stop()
        container.clipboardSyncStore.stop()
        container.clipboardLibraryStore.suspendForRuntimeAccess()
        clipboardShelfCoordinator?.stop()
        container.clipboardShelfStore.hide()
        container.clipboardSequentialPasteCoordinator.stop()
        container.clipboardTextExpansionCoordinator.stop()
        container.smartPasteCoordinator.stop()
        container.clipboardAutoClearCoordinator.stop()
        container.adaptiveDisplayStore.stop()
        container.displayStore.suspendForFeatureAccess()
        container.hardwareStore.suspendForFeatureAccess()
        container.scalingStore.suspendForFeatureAccess()
        container.dimmingStore.suspendForFeatureAccess()
        container.inputSwitchStore.invalidateFeatureRuntimeOperations()
        inputSwitchRuntimeAccess = nil
        automationEventRouter?.stop()
        automationStore.suspendForRuntimeAccess()
        container.systemHealthStore.setFeatureEnabled(false)
        container.transientOverlayCoordinator.dismissActive()
        snapHUDPanelController?.hide()
        commandPalettePanelController?.hide()
        smartPastePanelController?.hide()
        clipboardURLCleanPanelController?.hide()
        quickPanelController?.hide()
        activeFeatureRuntimeIDs.removeAll()
    }
}
