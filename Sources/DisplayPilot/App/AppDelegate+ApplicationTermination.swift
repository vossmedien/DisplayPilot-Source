import AppKit

/// Waits for cleanup during quit, but never longer than `timeout`: a hung
/// window or audio server must not keep the app from terminating.
@MainActor
enum TerminationCleanup {
    static func run(timeout: Duration, _ operation: @escaping @MainActor () async -> Void) async {
        let finish = SingleResume()
        await withCheckedContinuation { continuation in
            finish.continuation = continuation
            Task { @MainActor in
                await operation()
                finish.resume()
            }
            Task { @MainActor in
                try? await Task.sleep(for: timeout)
                finish.resume()
            }
        }
    }

    private final class SingleResume {
        var continuation: CheckedContinuation<Void, Never>?

        func resume() {
            continuation?.resume()
            continuation = nil
        }
    }
}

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
                // Only now, when the quit can no longer be refused.
                await delegate.handBackForeignStateBeforeTermination()
                await delegate.container.extensionPlatformStore.stop()
            }
            self.isPending = false
            application?.reply(toApplicationShouldTerminate: canTerminate)
        }
        return .terminateLater
    }
}

extension AppDelegate {
    /// Parked windows and raised audio levels outlive the process. This runs
    /// before `applicationWillTerminate`, whose suspend barrier blocks both.
    func handBackForeignStateBeforeTermination() async {
        quickActions.plainTextPaste.cancel()
        quickActions.microphone.restoreForTermination()
        await TerminationCleanup.run(timeout: .seconds(3)) { [weak self] in
            guard let self, !container.windowTabGroupStore.groups.isEmpty else { return }
            windowTabGroupCoordinator?.stop(revealsWindows: true)
            await container.windowTabGroupStore.revealForTermination()
        }
        await TerminationCleanup.run(timeout: .seconds(3)) {
            await MultiOutputAudioStore.shared.prepareForTermination()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        guard !rejectedDuplicateLaunch else { return }
        sessionSecurityCoordinator?.handle(.applicationWillTerminate)
        container.settingsStore.flushPendingPersistence()
        container.adaptiveDisplayStore.stop()
        displayRefreshCoordinator.cancel()
        stopTransientOverlays()
        focusedMediaKeyService?.stop()
        dimmingStore?.restoreCursorVisibility()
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
        unregisterQuickActionHotKeys()
        quickActions.plainTextPaste.cancel()
        quickActions.microphone.restoreForTermination()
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
