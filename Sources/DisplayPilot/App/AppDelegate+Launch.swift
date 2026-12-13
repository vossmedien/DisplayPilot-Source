import AppKit
import Combine
import SessionSecurity

@MainActor
extension AppDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        if ProcessInfo.processInfo.arguments.contains("--clipboard-mcp") {
            startClipboardMCPProcess()
            return
        }
        if ProcessInfo.processInfo.arguments.contains("--paste-mcp-qa"),
           InternalRuntimeAccessPolicy.allows() {
            startPasteMCPQAProcess()
            return
        }
        guard applicationInstanceLock.acquire() else {
            rejectedDuplicateLaunch = true
            if let bundleIdentifier = Bundle.main.bundleIdentifier {
                NSRunningApplication.runningApplications(
                    withBundleIdentifier: bundleIdentifier
                )
                .first(where: {
                    $0.processIdentifier != ProcessInfo.processInfo.processIdentifier &&
                        !$0.isTerminated
                })?
                .activate(options: [])
            }
            NSApp.terminate(nil)
            return
        }
        KeyboardLayoutCharacterTranslator.shared.startObservingLayoutChanges()
        let launchInterval = DisplayPilotPerformanceTracer.begin("App-Launch", budgetMilliseconds: 500)
        defer { DisplayPilotPerformanceTracer.end(launchInterval) }
        LocalHealthMetricsStore.shared.inputEvents.beginSession(
            build: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "unknown",
            sourceCommit: Bundle.main.object(forInfoDictionaryKey: "DisplayPilotSourceCommit") as? String ?? "unknown",
            directory: container.uiQAMode == nil ? InputEventDiagnosticsPersistence.defaultDirectory() : nil
        )
        NSApp.setActivationPolicy(
            container.uiQAMode != nil && DisplayPilotUIQAMode.requestsRegularApplicationActivation()
                ? .regular
                : .accessory
        )
        AppAppearanceController.apply(container.settingsStore.settings.appearance)
        Task { [weak commercialStateStore = container.commercialStateStore] in
            await commercialStateStore?.bootstrap()
        }

        let store = container.displayStore
        let dimmingStore = container.dimmingStore
        let scalingStore = container.scalingStore
        self.store = store
        self.dimmingStore = dimmingStore
        self.scalingStore = scalingStore
        if container.uiQAMode != nil {
            dimmingStore.suppressVisualOverlaysForUIQA()
        }
        store.onLayoutChanged = { [weak self] in
            self?.scheduleDisplayDependentRefresh(reason: "layoutChanged", invalidatesCaches: true)
        }
        let statusBarController = StatusBarController(
            store: store,
            dimmingStore: dimmingStore,
            scalingStore: scalingStore,
            hardwareStore: hardwareStore,
            hotKeyStore: hotKeyStore,
            displayNameStore: displayNameStore,
            inputSwitchStore: inputSwitchStore,
            alwaysAwakeStore: alwaysAwakeStore,
            workspaceProfileStore: workspaceProfileStore,
            windowRecoveryStore: container.windowRecoveryStore,
            windowLayoutStore: windowLayoutStore,
            windowSwitcherStore: container.windowSwitcherStore,
            automationStore: automationStore,
            settingsStore: container.settingsStore,
            privacyGuardStore: container.privacyGuardStore,
            extensionPlatformStore: container.extensionPlatformStore,
            commercialStateStore: container.commercialStateStore,
            settingsWindowController: container.settingsWindowController
        )
        self.statusBarController = statusBarController
        self.focusedMediaKeyService = FocusedMediaKeyService(
            dimmingStore: dimmingStore,
            inputSwitchStore: inputSwitchStore,
            hardwareStore: hardwareStore,
            brightnessFeatureAccessProvider: { [weak self] in
                self?.isCoreFeatureEnabled(.focusedBrightnessKeys) == true
            },
            volumeFeatureAccessProvider: { [weak self] in
                self?.isCoreFeatureEnabled(.focusedVolumeKeys) == true
            }
        )
        focusedMediaKeyService?.multiOutputAudioStore = MultiOutputAudioStore.shared
        // macOS has no volume for a multi-output device; the key tap provides it.
        MultiOutputAudioStore.shared.$isActive
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] _ in self?.configureFocusedMediaKeys() }
            .store(in: &cancellables)
        configureAudioRuntime()
        self.snapHUDPanelController = SnapHUDPanelController(
            windowLayoutStore: windowLayoutStore,
            windowTabGroupStore: container.windowTabGroupStore,
            hotKeyStore: hotKeyStore,
            onOpenSettings: { [weak self] in
                self?.container.settingsWindowController.show(section: .windows)
            }
        )
        self.windowTabGroupCoordinator = WindowTabGroupCoordinator(
            store: container.windowTabGroupStore,
            onOpenSettings: { [weak self] in
                self?.container.settingsWindowController.show(section: .windows)
            },
            onRuntimeDemandChanged: { [weak self] in
                self?.configureWindowDragSnap()
            }
        )
        self.commandPalettePanelController = CommandPalettePanelController(
            store: container.commandPaletteStore,
            hotKeyStore: hotKeyStore,
            onWillShow: { [weak self] in
                self?.container.extensionPlatformStore.screenshotSessionController
                    .prepareTargetApplication(NSWorkspace.shared.frontmostApplication)
                self?.windowLayoutStore.prepareFocusedApplication(NSWorkspace.shared.frontmostApplication)
                self?.container.smartPasteCoordinator.rememberCurrentDestination()
                self?.prepareCommandEntities()
            }
        )
        self.quickPanelController = QuickPanelController(
            store: container.commandPaletteStore,
            settingsStore: container.settingsStore,
            hotKeyStore: hotKeyStore,
            runtimeAccessProvider: { [weak self] in
                self?.isCoreFeatureEnabled(.quickPanel) == true
            },
            onWillShow: { [weak self] in
                self?.container.extensionPlatformStore.screenshotSessionController
                    .prepareTargetApplication(NSWorkspace.shared.frontmostApplication)
                self?.prepareCommandEntities()
            }
        )
        self.smartPastePanelController = SmartPastePanelController(
            coordinator: container.smartPasteCoordinator
        )
        self.clipboardURLCleanPanelController = ClipboardURLCleanPanelController(
            coordinator: container.clipboardURLCleanCoordinator
        )
        configureTransientOverlays()
        self.windowDragSnapService = WindowDragSnapService(
            windowLayoutStore: windowLayoutStore,
            windowTabGroupStore: container.windowTabGroupStore,
            windowTabGroupDragTracker: windowTabGroupCoordinator
        )
        let automationEventRouter = AutomationEventRouter(
            automationStore: automationStore,
            dimmingStore: dimmingStore,
            systemHealthStore: container.systemHealthStore
        ) { [weak self] event in
            self?.handleAutomation(event)
        }
        self.automationEventRouter = automationEventRouter
        container.clipboardCaptureStore.onAutomationMetadata = { [weak automationEventRouter] metadata in
            automationEventRouter?.handle(.clipboardCaptured(metadata))
        }
        container.clipboardCaptureStore.onRepositoryChanged = { [weak container] in
            container?.clipboardLibraryStore.repositoryDidChange()
            container?.clipboardShelfStore.repositoryDidChange()
            container?.clipboardSyncStore.repositoryDidChange()
        }
        container.clipboardCaptureStore.onProtectedVaultChanged = {
            NotificationCenter.default.post(name: .displayPilotClipboardLibraryDidChange, object: nil)
        }
        container.clipboardSyncStore.onRemoteChanges = { [weak container] in
            container?.clipboardLibraryStore.repositoryDidChange(reloadingMetadata: true)
            container?.clipboardShelfStore.repositoryDidChange()
        }
        let windowSwitcherCoordinator = WindowSwitcherCoordinator(
            settingsStore: container.settingsStore,
            store: container.windowSwitcherStore,
            secureInputChecker: container.windowSwitcherSecureInputChecker,
            runtimeAccessProvider: { [weak self] in
                self?.isCoreFeatureEnabled(.windowSwitcher) == true
            },
            onSelectionFocused: { [weak self] item in
                self?.automationEventRouter?.handle(.windowSwitcherSelection(bundleIdentifier: item.bundleIdentifier))
            }
        )
        self.windowSwitcherCoordinator = windowSwitcherCoordinator
        self.menuBarControlCoordinator = MenuBarControlCoordinator(
            statusBarController: statusBarController,
            store: container.menuBarControlStore
        )
        let clipboardShelfCoordinator = ClipboardShelfCoordinator(
            settingsStore: container.settingsStore,
            captureStore: container.clipboardCaptureStore,
            shelfStore: container.clipboardShelfStore,
            libraryStore: container.clipboardLibraryStore,
            keepsVisibleDuringUIQA: container.uiQAMode != nil
        ) { [weak self] in
            self?.container.settingsWindowController.show(section: .clipboard)
        }
        self.clipboardShelfCoordinator = clipboardShelfCoordinator
        workspaceProfileStore.onProfileApplied = { [weak self] profileID in
            self?.automationEventRouter?.handle(.workspaceProfileChanged(profileID: profileID))
            self?.container.adaptiveDisplayStore.handleWorkspaceChanged(profileID)
        }
        dimmingStore.onSystemBrightnessChanged = { [weak adaptiveDisplayStore = container.adaptiveDisplayStore] in
            adaptiveDisplayStore?.handleSystemBrightnessChanged()
        }

        configureSessionSecurity()
        NotificationCenter.default.publisher(for: .displayPilotExtensionClipboardChanged)
            .sink { @Sendable [weak container] _ in
                DispatchQueue.main.async { [weak container] in
                    container?.clipboardLibraryStore.repositoryDidChange()
                    container?.clipboardShelfStore.repositoryDidChange()
                    container?.clipboardSyncStore.repositoryDidChange()
                }
            }
            .store(in: &cancellables)
        observeHotKeyChanges()
        observeFeatureRuntimeChanges()
        observeAutomationChanges()
        observeSystemHealthSettings()
        observeFocusedMediaKeyChanges()
        observeWindowManagementChanges()
        observeWindowTabGroupInterlocks()
        observeAppearanceChanges()
        observePrivacyGuardChanges()
        observeDisplayNameChanges()
        observeWorkspaceEvents()
        configureActionRuntime()
        observeCommercialAccessChanges()
        handleLaunchArguments()
        configureFeatureSetup()
        store.refresh()
        scheduleAutomaticWindowLayoutRestore(trigger: .launch)  // explicit start event
    }
}
