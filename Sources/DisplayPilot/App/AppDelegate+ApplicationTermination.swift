import AppKit

@MainActor
private final class ApplicationTerminationDrain {
    static let shared = ApplicationTerminationDrain()

    private var isPending = false

    func begin(
        application: NSApplication,
        delegate: AppDelegate
    ) -> NSApplication.TerminateReply {
        guard !isPending else { return .terminateLater }
        isPending = true

        Task { @MainActor [weak application, weak delegate] in
            guard let delegate else {
                self.isPending = false
                application?.reply(toApplicationShouldTerminate: true)
                return
            }

            let canTerminate = await delegate.container.extensionPlatformStore
                .prepareForApplicationTermination()
            if canTerminate {
                await delegate.container.extensionPlatformStore.stop()
            }
            self.isPending = false
            application?.reply(toApplicationShouldTerminate: canTerminate)
        }
        return .terminateLater
    }
}

extension AppDelegate {
    func applicationWillTerminate(_ notification: Notification) {
        guard !rejectedDuplicateLaunch else { return }
        sessionSecurityCoordinator?.handle(.applicationWillTerminate)
        container.settingsStore.flushPendingPersistence()
        container.commercialStateStore.stopRuntimeMonitoring()
        container.adaptiveDisplayStore.stop()
        displayRefreshCoordinator.cancel()
        stopTransientOverlays()
        focusedMediaKeyService?.stop()
        windowSwitcherCoordinator?.stop()
        menuBarControlCoordinator?.stop()
        container.clipboardCaptureStore.stop()
        container.clipboardCaptureStore.onAutomationMetadata = nil
        container.clipboardCaptureStore.onRepositoryChanged = nil
        container.clipboardCaptureStore.onProtectedVaultChanged = nil
        container.clipboardSyncStore.stop()
        container.clipboardSyncStore.onRemoteChanges = nil
        clipboardShelfCoordinator?.stop()
        container.clipboardSequentialPasteCoordinator.stop()
        container.clipboardTextExpansionCoordinator.stop()
        container.smartPasteCoordinator.stop()
        container.clipboardAutoClearCoordinator.stop()
        cancelCommandEntityPreparation()
        container.clipboardLibraryStore.stop()
        Task { await container.extensionPlatformStore.stop() }
        windowDragSnapService?.stop()
        windowTabGroupCoordinator?.stop(revealsWindows: true)
        automationEventRouter?.stop()
        automationStore.suspendForRuntimeAccess()
        container.systemHealthStore.stop()
        snapHUDHotKeyService?.unregister()
        presentationModeHotKeyService?.unregister()
        commandPaletteHotKeyService?.unregister()
        quickPanelHotKeyService?.unregister()
        stopScreenshotShortcutOverride()
        automationHotKeyServices.forEach { $0.unregister() }
        alwaysAwakeStore.suspendForTermination()
        DisplayPilotActionRuntime.shared.uninstall()
        LocalHealthMetricsStore.shared.inputEvents.finishSession()
        applicationInstanceLock.release()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !rejectedDuplicateLaunch else { return .terminateNow }
        return ApplicationTerminationDrain.shared.begin(application: sender, delegate: self)
    }
}
