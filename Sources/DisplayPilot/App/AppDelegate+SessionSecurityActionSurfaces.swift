import Foundation

extension AppDelegate {
    func suspendSessionActionSurfaces() {
        fullscreenCheck?.cancel()
        DiagnosticsEventStore.shared.clearActivities()
        ImageReferenceCoordinator.shared.closeAll()
        ImageActionsCoordinator.shared.cancel()
        ProjectAssetPanelCoordinator.shared.close()
        ProjectWorkflowCoordinator.shared.close()
        displayToggleHotKeyService?.unregister()
        brightnessResetHotKeyService?.unregister()
        displayArrangementHotKeyService?.unregister()
        snapHUDHotKeyService?.unregister()
        presentationModeHotKeyService?.unregister()
        commandPaletteHotKeyService?.unregister()
        quickPanelHotKeyService?.unregister()
        unregisterQuickActionHotKeys()
        quickActions.plainTextPaste.cancel()
        stopScreenshotShortcutOverride()
        automationHotKeyServices.forEach { $0.unregister() }
        automationHotKeyServices.removeAll()
        focusedMediaKeyService?.stop()
        windowDragSnapService?.stop()
        windowTabGroupCoordinator?.stop()
        container.systemHealthStore.setFeatureEnabled(false)
        activeFeatureRuntimeIDs.remove(.systemHealth)
        container.transientOverlayCoordinator.dismissActive()
        snapHUDPanelController?.hide()
        commandPalettePanelController?.hide()
        smartPastePanelController?.hide()
        clipboardURLCleanPanelController?.hide()
        quickPanelController?.hide()
    }

    func resumeSessionActionSurfaces() {
        refreshWindowExceptions()
        configureHotKeys()
        configureAutomationHotKeys()
        configureFocusedMediaKeys()
        configureWindowDragSnap()
        configureWindowTabGroups()
    }
}
