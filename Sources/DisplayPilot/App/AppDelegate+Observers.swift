import AppKit
import Combine
import SessionSecurity

extension AppDelegate {
    func observePrivacyGuardChanges() {
        applyPresentationPrivacy(container.privacyGuardStore.settings)
        container.privacyGuardStore.$settings
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] settings in
                DispatchQueue.main.async { [weak self] in
                    self?.applyPresentationPrivacy(settings)
                }
            }
            .store(in: &cancellables)
    }

    func applyPresentationPrivacy(_ settings: PrivacyGuardSettings) {
        let presentation = settings.presentation
        let isActive = settings.isEnabled && presentation.isActive()
        if isActive && (presentation.suppressesCaptureOverlays || presentation.hidesClipboardContent) {
            ImageReferenceCoordinator.shared.closeAll()
            ImageActionsCoordinator.shared.cancel()
            ProjectAssetPanelCoordinator.shared.close()
        }
        container.transientOverlayCoordinator.setSensitiveOverlaysSuppressed(
            isActive && presentation.suppressesCaptureOverlays
        )
        configureWindowTabGroups()

        if isActive {
            if presentation.pausesClipboardCapture {
                container.clipboardCaptureStore.beginSessionSecuritySuspension()
                container.clipboardCaptureStore.suspendForPrivacy()
            }
            if presentation.hidesClipboardContent {
                container.clipboardShelfStore.hide()
                container.clipboardShelfStore.clearSensitiveCache()
                container.clipboardLibraryStore.beginSessionSecuritySuspension()
                container.clipboardLibraryStore.suspendForPrivacy()
            }
            if presentation.suppressesCaptureOverlays {
                container.clipboardTextExpansionCoordinator.suspendForPrivacy()
            }
            return
        }

        guard allowsSessionSensitiveActions else { return }
        container.clipboardCaptureStore.resumeAfterPrivacy(
            allowingRuntime: isCoreFeatureEnabled(.clipboardHistory)
        )
        container.clipboardLibraryStore.resumeAfterPrivacy(
            allowingRuntime: isCoreFeatureEnabled(.clipboardHistory)
        )
        container.clipboardTextExpansionCoordinator.resumeAfterPrivacy(
            allowingRuntime: isCoreFeatureEnabled(.clipboardTextExpansion)
        )
    }

    func observeAppearanceChanges() {
        container.settingsStore.$settings
            .map(\.appearance)
            .removeDuplicates()
            .dropFirst()
            .sink { appearance in
                DispatchQueue.main.async {
                    AppAppearanceController.apply(appearance)
                }
            }
            .store(in: &cancellables)
    }

    func observeAutomationChanges() {
        automationStore.$rules
            .dropFirst()
            .sink { [weak self] _ in
                DispatchQueue.main.async { [weak self] in
                    self?.configureAutomationHotKeys()
                    self?.automationEventRouter?.reconcilePolledAutomationDemand()
                    self?.automationEventRouter?.reconcileSystemPollingDemand()
                    self?.automationEventRouter?.reconcileSystemHealthDemand()
                }
            }
            .store(in: &cancellables)
    }

    func observeSystemHealthSettings() {
        container.settingsStore.$settings
            .map {
                $0.featureOverridesByID[DisplayPilotFeatureID.systemHealth.rawValue] ?? false
            }
            .removeDuplicates()
            .sink { [weak self] _ in
                DispatchQueue.main.async { [weak self] in
                    self?.reconcileFeatureRuntime()
                }
            }
            .store(in: &cancellables)
    }

    func observeWorkspaceEvents() {
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        observeSessionSecurity(
            center: workspaceCenter,
            name: NSWorkspace.willSleepNotification,
            event: .systemWillSleep
        )
        observeSessionSecurity(
            center: workspaceCenter,
            name: NSWorkspace.didWakeNotification,
            event: .systemDidWake
        )
        observeSessionSecurity(
            center: workspaceCenter,
            name: NSWorkspace.sessionDidResignActiveNotification,
            event: .sessionDidLock
        )
        observeSessionSecurity(
            center: workspaceCenter,
            name: NSWorkspace.sessionDidBecomeActiveNotification,
            event: .sessionDidUnlock
        )
        let distributedCenter = DistributedNotificationCenter.default()
        observeSessionSecurity(
            center: distributedCenter,
            name: Notification.Name("com.apple.screenIsLocked"),
            event: .sessionDidLock
        )
        observeSessionSecurity(
            center: distributedCenter,
            name: Notification.Name("com.apple.screenIsUnlocked"),
            event: .sessionDidUnlock
        )

        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { @Sendable [weak self] _ in
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.allowsSessionSensitiveActions else {
                        return
                    }
                    // Brightness and EDR headroom changes post this notification
                    // dozens of times per second without changing any screen.
                    let signature = Self.currentScreenConfigurationSignature()
                    guard signature != self.screenConfigurationSignature else {
                        self.scheduleBrightnessSourceRefresh()
                        return
                    }

                    self.screenConfigurationSignature = signature
                    self.store?.refresh()
                    self.scheduleDisplayDependentRefresh(reason: "screenParameters", invalidatesCaches: true)
                    self.configureWindowDragSnap()
                }
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: .NSSystemClockDidChange)
            .sink { @Sendable [weak self] _ in
                DispatchQueue.main.async { [weak self] in
                    self?.container.commercialStateStore.handleSystemClockChange()
                }
            }
            .store(in: &cancellables)

        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didActivateApplicationNotification)
            .sink { @Sendable [weak self] notification in
                let bundleIdentifier = (notification.userInfo?[NSWorkspace.applicationUserInfoKey]
                    as? NSRunningApplication)?.bundleIdentifier
                DispatchQueue.main.async { [weak self] in
                    guard self?.allowsSessionSensitiveActions == true else { return }
                    self?.refreshWindowExceptions()
                    self?.container.adaptiveDisplayStore.handleFrontmostApplication(bundleIdentifier)
                }
            }
            .store(in: &cancellables)
    }

    private func observeSessionSecurity(
        center: NotificationCenter,
        name: Notification.Name,
        event: SessionSecurityEvent
    ) {
        center.publisher(for: name)
            .sink { @Sendable [weak self] _ in
                DispatchQueue.main.async { [weak self] in
                    self?.handleSessionSecurityEvent(event)
                    if event == .systemDidWake {
                        self?.container.commercialStateStore.handleWake()
                    }
                }
            }
            .store(in: &cancellables)
    }

    func observeWindowManagementChanges() {
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.activeSpaceDidChangeNotification)
            .sink { [weak self] _ in
                DispatchQueue.main.async { self?.refreshWindowExceptions() }
            }
            .store(in: &cancellables)
        refreshWindowExceptions()
        container.settingsStore.$settings
            .map { settings in
                var configuration = settings.windowManagement
                // Stored tab membership/selection is runtime state. Publishing it
                // must not rebuild hotkeys, event taps and the stack coordinator on
                // every tab click or geometry commit.
                configuration.windowTabGroups = []
                return configuration
            }
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] _ in
                DispatchQueue.main.async { [weak self] in
                    self?.refreshWindowExceptions()
                    self?.configureHotKeys()
                    self?.configureWindowDragSnap()
                    self?.configureWindowTabGroups()
                }
            }
            .store(in: &cancellables)
    }

    func observeDisplayNameChanges() {
        displayNameStore.objectWillChange
            .sink { [weak self] _ in
                DispatchQueue.main.async { [weak self] in
                    self?.scheduleDisplayDependentRefresh(reason: "displayNameChanged")
                }
            }
            .store(in: &cancellables)
    }
}
