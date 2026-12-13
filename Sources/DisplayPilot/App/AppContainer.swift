import Foundation
@MainActor
final class AppContainer {
    let uiQAMode: DisplayPilotUIQAMode?
    let settingsStore: DisplayPilotSettingsStore
    let hotKeyStore: HotKeyStore
    let displayNameStore: DisplayNameStore
    let inputSwitchStore: InputSwitchStore
    let alwaysAwakeStore: AlwaysAwakeStore
    let workspaceProfileStore: WorkspaceProfileStore
    let displayStore: DisplayStore
    let dimmingStore: DimmingStore
    let adaptiveDisplayStore: AdaptiveDisplayStore
    let scalingStore: DisplayScalingStore
    let hardwareStore: DisplayHardwareStore
    let windowRecoveryService: WindowRecoveryService
    let windowRecoveryStore: WindowRecoveryStore
    let windowLayoutStore: WindowLayoutStore
    let windowTabGroupStore: WindowTabGroupStore
    let windowSwitcherStore: WindowSwitcherStore
    let windowSwitcherSecureInputChecker: any WindowSwitcherSecureInputChecking
    let automationStore: AutomationStore
    let menuBarControlStore: MenuBarControlStore
    let permissionStore: PermissionStore
    let privacyGuardStore: PrivacyGuardStore
    let launchAtLoginStore: LaunchAtLoginStore
    let transientOverlayCoordinator: TransientOverlayCoordinator
    let commandPaletteStore: CommandPaletteStore
    let systemHealthStore: SystemHealthStore
    lazy var workspaceAutopilotStore = makeWorkspaceAutopilotStore()
    let clipboardRepositoryProvider: ClipboardRepositoryProvider
    let clipboardCaptureStore: ClipboardCaptureStore
    let clipboardShelfStore: ClipboardShelfStore
    let clipboardLibraryStore: ClipboardLibraryStore
    let clipboardSyncStore: ClipboardSyncStore
    let clipboardSequentialPasteCoordinator: ClipboardSequentialPasteCoordinator
    let clipboardTextExpansionCoordinator: ClipboardTextExpansionCoordinator
    let smartPasteCoordinator: SmartPasteCoordinator
    let clipboardAutoClearCoordinator: ClipboardAutoClearCoordinator
    let clipboardURLCleanCoordinator: ClipboardURLCleanCoordinator
    let extensionPlatformStore: ExtensionPlatformStore
    let commercialStateStore: CommercialStateStore
    let updateProvider: any UpdateProviding
    lazy var settingsWindowController = SettingsWindowController(container: self)
    lazy var featureSetupWindowController = FeatureSetupWindowController(container: self)
    init(
        settingsStore providedSettingsStore: DisplayPilotSettingsStore? = nil,
        ddcService: any DDCControlling = DDCInputSwitchingService(),
        webOSService: any WebOSInputSwitching = WebOSInputSwitchingService(),
        permissionChecker: any PermissionChecking = SystemPermissionChecker(),
        distributionProfile: DistributionProfile = .current
    ) {
        let uiQAMode = providedSettingsStore == nil ? DisplayPilotUIQAMode.resolve(profile: distributionProfile) : nil
        let settingsStore = providedSettingsStore ?? uiQAMode?.makeSettingsStore(
            profile: distributionProfile
        ) ?? .shared
        self.uiQAMode = uiQAMode
        self.settingsStore = settingsStore
        let commercialRuntime = Self.makeCommercialRuntime(settingsStore: settingsStore, distributionProfile: distributionProfile)
        let commercialConfiguration = commercialRuntime.configuration
        let commercialStateStore = commercialRuntime.stateStore
        self.commercialStateStore = commercialStateStore
        self.updateProvider = commercialRuntime.updateProvider
        let accessProviders = Self.makeFeatureAccessProviders(settingsStore: settingsStore, commercialStateStore: commercialStateStore)
        let coreFeatureAccessProvider = accessProviders.runtime
        let featureRecoveryAccessProvider = accessProviders.recovery
        let featureMutationAccessProvider = accessProviders.mutation
        let clipboardFeatureRuntimeAccessProvider = Self.makeClipboardFeatureRuntimeAccessProvider(settingsStore: settingsStore, commercialStateStore: commercialStateStore)
        let rateLimiter = HardwareCommandRateLimiter()
        let hardwareStore = DisplayHardwareStore(
            ddcService: ddcService,
            rateLimiter: rateLimiter,
            featureAccessProvider: coreFeatureAccessProvider,
            recoveryAccessProvider: featureRecoveryAccessProvider
        )
        let displayNameStore = DisplayNameStore(settingsStore: settingsStore)
        let inputSwitchStore = Self.makeInputSwitchStore(
            settingsStore: settingsStore,
            webOSService: webOSService,
            ddcService: ddcService, rateLimiter: rateLimiter,
            commercialStateStore: commercialStateStore
        )
        let workspaceProfileStore = WorkspaceProfileStore(settingsStore: settingsStore, localDevice: settingsStore.localDevice)
        let windowRecoveryService = WindowRecoveryService(settingsStore: settingsStore)
        let windowLayoutStore = WindowLayoutStore(
            settingsStore: settingsStore,
            service: windowRecoveryService,
            featureAccessProvider: coreFeatureAccessProvider,
            recoveryAccessProvider: featureRecoveryAccessProvider
        )
        let windowTabGroupStore = Self.makeWindowTabGroupStore(
            settingsStore,
            windowRecoveryService,
            permissionChecker,
            featureAccessProvider: coreFeatureAccessProvider,
            recoveryAccessProvider: featureRecoveryAccessProvider
        )
        windowLayoutStore.setWindowTabGroupLayoutManager(windowTabGroupStore)
        self.hotKeyStore = HotKeyStore(settingsStore: settingsStore)
        self.displayNameStore = displayNameStore
        self.inputSwitchStore = inputSwitchStore
        self.alwaysAwakeStore = AlwaysAwakeStore(
            settingsStore: settingsStore, sessionAccessProvider: { coreFeatureAccessProvider(.alwaysAwake) },
            configurationAccessProvider: { featureMutationAccessProvider(.alwaysAwake) }
        )
        self.workspaceProfileStore = workspaceProfileStore
        self.displayStore = DisplayStore(
            settingsStore: settingsStore,
            featureAccessProvider: coreFeatureAccessProvider,
            recoveryAccessProvider: featureRecoveryAccessProvider
        )
        let scalingStore = DisplayScalingStore(
            featureAccessProvider: coreFeatureAccessProvider,
            recoveryAccessProvider: featureRecoveryAccessProvider
        )
        self.scalingStore = scalingStore
        self.hardwareStore = hardwareStore
        let dimmingStore = DimmingStore(
            displayNameStore: displayNameStore,
            settingsStore: settingsStore,
            hardwareStore: hardwareStore,
            featureAccessProvider: coreFeatureAccessProvider,
            recoveryAccessProvider: featureRecoveryAccessProvider
        )
        self.dimmingStore = dimmingStore
        self.adaptiveDisplayStore = AdaptiveDisplayStore(
            settingsStore: settingsStore,
            dimmingStore: dimmingStore,
            hardwareStore: hardwareStore
        )
        self.windowRecoveryService = windowRecoveryService
        self.windowRecoveryStore = WindowRecoveryStore(service: windowRecoveryService)
        self.windowLayoutStore = windowLayoutStore
        self.windowTabGroupStore = windowTabGroupStore
        let windowSwitcherSecureInputChecker: any WindowSwitcherSecureInputChecking = if uiQAMode?.simulatesSecureInput == true {
            FixedWindowSwitcherSecureInputChecker(isEnabled: true)
        } else {
            SystemWindowSwitcherSecureInputChecker()
        }
        self.windowSwitcherSecureInputChecker = windowSwitcherSecureInputChecker
        self.windowSwitcherStore = WindowSwitcherStore(
            settingsStore: settingsStore,
            secureInputChecker: windowSwitcherSecureInputChecker,
            windowLayoutStore: windowLayoutStore,
            workspaceProfileStore: workspaceProfileStore,
            runtimeAccessProvider: { coreFeatureAccessProvider(.windowSwitcher) }, windowManagementAccessProvider: { coreFeatureAccessProvider(.windowManagement) }
        )
        self.automationStore = AutomationStore(settingsStore: settingsStore)
        self.menuBarControlStore = MenuBarControlStore(settingsStore: settingsStore, runtimeAccessProvider: { coreFeatureAccessProvider(.menuBarControl) })
        self.permissionStore = PermissionStore(checker: permissionChecker, inputSwitchStore: inputSwitchStore)
        self.privacyGuardStore = PrivacyGuardStore(settingsStore: settingsStore)
        self.launchAtLoginStore = LaunchAtLoginStore()
        self.transientOverlayCoordinator = TransientOverlayCoordinator()
        self.commandPaletteStore = CommandPaletteStore(settingsStore: settingsStore)
        let systemHealthProvider: any SystemHealthProviding = uiQAMode?.makeSystemHealthProvider() ?? NativeSystemHealthProvider()
        self.systemHealthStore = SystemHealthStore(provider: systemHealthProvider, isFeatureEnabled: false)
        let clipboardRepositoryProvider = uiQAMode?.makeRepositoryProvider() ?? ClipboardRepositoryProvider()
        let sensitiveClipboardVault: any SensitiveClipboardVaultStoring = uiQAMode?.makeSensitiveVault() ?? SensitiveClipboardVaultService.shared
        self.clipboardRepositoryProvider = clipboardRepositoryProvider
        let captureSessionFactory = Self.makeClipboardCaptureSessionFactory(isUIQA: uiQAMode != nil)
        let clipboardCaptureStore = ClipboardCaptureStore(
            settingsStore: settingsStore,
            repositoryProvider: clipboardRepositoryProvider,
            sensitiveVault: sensitiveClipboardVault,
            featureRuntimeAccessProvider: clipboardFeatureRuntimeAccessProvider,
            sessionFactory: captureSessionFactory
        )
        let clipboardPasteService: any ClipboardPasting = if uiQAMode != nil {
            DisplayPilotUIQANoopClipboardPasteService(repositoryProvider: clipboardRepositoryProvider)
        } else {
            NativeClipboardPasteService(
                settingsStore: settingsStore,
                repositoryProvider: clipboardRepositoryProvider,
                sensitiveVault: sensitiveClipboardVault,
                featureRuntimeAccessProvider: clipboardFeatureRuntimeAccessProvider
            )
        }
        ClipboardCopyCenter.shared.configure(
            pasteService: clipboardPasteService, localDevice: settingsStore.localDevice
        )
        let clipboardHygienePasteboard = uiQAMode?.makeClipboardHygienePasteboard()
        let clipboardURLCleanCoordinator = ClipboardURLCleanCoordinator(
            settingsStore: settingsStore, pasteboard: clipboardHygienePasteboard ?? .general
        )
        self.clipboardURLCleanCoordinator = clipboardURLCleanCoordinator
        self.clipboardCaptureStore = clipboardCaptureStore
        let clipboardShelfStore = ClipboardShelfStore(
            settingsStore: settingsStore,
            repositoryProvider: clipboardRepositoryProvider,
            pasteService: clipboardPasteService,
            presentationBuilder: ClipboardShelfPresentationBuilder(localDevice: settingsStore.localDevice),
            customScriptService: ClipboardCustomScriptService(featureRuntimeAccessProvider: clipboardFeatureRuntimeAccessProvider),
            sensitiveVault: sensitiveClipboardVault,
            urlCleanCoordinator: clipboardURLCleanCoordinator,
            runtimeAccessProvider: coreFeatureAccessProvider
        )
        self.clipboardShelfStore = clipboardShelfStore
        self.clipboardLibraryStore = ClipboardLibraryStore(
            settingsStore: settingsStore,
            repositoryProvider: clipboardRepositoryProvider,
            pasteService: clipboardPasteService,
            customScriptService: ClipboardCustomScriptService(featureRuntimeAccessProvider: clipboardFeatureRuntimeAccessProvider),
            sensitiveVault: sensitiveClipboardVault,
            runtimeAccessProvider: coreFeatureAccessProvider
        )
        let deviceSyncManager = Self.makeDeviceSyncManager(
            uiQAMode: uiQAMode,
            distributionProfile: distributionProfile,
            commercialConfiguration: commercialConfiguration,
            commercialStateStore: commercialStateStore
        )
        self.clipboardSyncStore = ClipboardSyncStore(
            settingsStore: settingsStore,
            repositoryProvider: clipboardRepositoryProvider,
            cloudContainerIdentifier: distributionProfile.cloudKitContainerIdentifier,
            deviceSyncManager: deviceSyncManager,
            sensitiveVault: sensitiveClipboardVault as? SensitiveClipboardVaultService,
            featureAvailabilityProvider: {
                (settingsStore.settings.featureOverridesByID[DisplayPilotFeatureID.clipboardSync.rawValue] ?? true) && featureMutationAccessProvider(.clipboardSync)
            }
        )
        let clipboardSequentialPasteCoordinator = ClipboardSequentialPasteCoordinator(
            settingsStore: settingsStore,
            repositoryProvider: clipboardRepositoryProvider,
            pasteService: clipboardPasteService,
            permissionChecker: permissionChecker,
            secureInputChecker: windowSwitcherSecureInputChecker,
            allowsKeyboardInterception: uiQAMode == nil
        )
        self.clipboardSequentialPasteCoordinator = clipboardSequentialPasteCoordinator
        self.clipboardShelfStore.onSequenceStackActivated = { [weak clipboardSequentialPasteCoordinator] stack in
            clipboardSequentialPasteCoordinator?.activate(stack) == true
        }
        self.clipboardTextExpansionCoordinator = ClipboardTextExpansionCoordinator(
            settingsStore: settingsStore,
            captureStore: clipboardCaptureStore,
            repositoryProvider: clipboardRepositoryProvider,
            permissionChecker: permissionChecker
        )
        let smartPasteCoordinator = SmartPasteCoordinator(
            settingsStore: settingsStore,
            privacyGuardStore: privacyGuardStore, permissionChecker: permissionChecker,
            featureRuntimeAccessProvider: clipboardFeatureRuntimeAccessProvider
        )
        self.smartPasteCoordinator = smartPasteCoordinator
        self.clipboardAutoClearCoordinator = ClipboardAutoClearCoordinator(
            settingsStore: settingsStore,
            pasteboard: NativeClipboardHygienePasteboardAccess(
                pasteboard: clipboardHygienePasteboard ?? .general
            ),
            isClipboardOperationActive: {
                clipboardShelfStore.isPasting
                    || clipboardSequentialPasteCoordinator.isPerformingPaste
                    || smartPasteCoordinator.isPresented
                    || smartPasteCoordinator.isProcessing
            }, featureRuntimeAccessProvider: clipboardFeatureRuntimeAccessProvider
        )
        self.extensionPlatformStore = Self.makeExtensionPlatformStore(
            settingsStore: settingsStore,
            repositoryProvider: clipboardRepositoryProvider,
            permissionChecker: permissionChecker,
            overlayCoordinator: transientOverlayCoordinator,
            recorderProjectLibrary: uiQAMode?.makeRecorderProjectLibrary() ?? RecorderProjectLibrary(),
            commercialStateStore: commercialStateStore
        )
    }
}
