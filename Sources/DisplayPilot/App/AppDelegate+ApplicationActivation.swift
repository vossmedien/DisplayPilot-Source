import AppKit

extension AppDelegate {
    func applicationShouldHandleReopen(
        _ sender: NSApplication,
        hasVisibleWindows flag: Bool
    ) -> Bool {
        if !flag, statusBarController?.isPopoverShown != true {
            container.settingsWindowController.show()
        }
        return true
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        container.permissionStore.refresh(inputSwitchStore: container.inputSwitchStore)
        synchronizeSessionSecurityAfterApplicationActivation()
        guard sessionSecurityCoordinator?.requireSensitiveAction() == true else { return }
        guard container.commercialStateStore.allowsApplicationRuntime else { return }
        configureFocusedMediaKeys()
        configureWindowDragSnap()
        configureWindowTabGroups()
        configureScreenshotShortcutOverride()
        Task { await container.extensionPlatformStore.reconcile() }
    }
}
